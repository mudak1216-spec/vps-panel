#!/bin/bash
# NS TUNNELING VIP - pasang DNS forwarder lokal (ns-dnsfwd) di port 53.
# Latar: port 53 UDP VPS dibelokkan ke SlowDNS (dnstt) dan tidak ada resolver
# lokal, sehingga DNS yang diarahkan aplikasi ke server sendiri selalu mati
# (gejala DarkTunnel: "HTTP Ping Unknown Host"). Forwarder ini menjawab
# HANYA di 127.0.0.1:53 (loopback) -- sengaja TIDAK mengikat IP publik
# VPS: ns-dnsfwd memakai SO_REUSEADDR, dan bila ia restart setelah
# dispatcher SlowDNS, ia merebut PUBIP:53 sehingga query terowongan masuk
# ke forwarder DNS, bukan ke dnstt (terowongan SlowDNS mati mendadak).
# Loopback sudah cukup: redirect OUTPUT menarget 127.0.0.1:53.
set -u
echo "=== 1) Pasang /usr/local/bin/ns-dnsfwd ==="
cat > /usr/local/bin/ns-dnsfwd <<'PYEOF'
#!/usr/bin/env python3
"""NS TUNNELING VIP - DNS forwarder lokal (UDP+TCP port 53).
Menjawab DNS yang diarahkan aplikasi tunnel ke server itu sendiri
(127.0.0.1 / IP publik VPS), yang sebelumnya mati karena port 53 UDP
di VPS dibelokkan ke SlowDNS (dnstt) dan tidak ada resolver lokal.
Pemakaian: ns-dnsfwd <ip-bind-1> [ip-bind-2 ...]  (port dari env NS_DNSFWD_PORT, default 53)
"""
import os
import socket
import struct
import sys
import threading

PORT = int(os.environ.get("NS_DNSFWD_PORT", "53"))
UPSTREAMS = [("8.8.8.8", 53), ("1.1.1.1", 53)]


def query_upstream(query):
    """Kirim query mentah ke upstream via UDP, kembalikan respons mentah."""
    for up in UPSTREAMS:
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.settimeout(3)
            s.connect(up)
            s.send(query)
            data = s.recv(65535)
            s.close()
            if data:
                return data
        except OSError:
            try:
                s.close()
            except OSError:
                pass
            continue
    return None


def serve_udp(ip):
    srv = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((ip, PORT))
    print(f"ns-dnsfwd UDP listening on {ip}:{PORT}", flush=True)
    while True:
        try:
            data, addr = srv.recvfrom(65535)
        except OSError:
            continue
        threading.Thread(target=answer_udp, args=(srv, data, addr), daemon=True).start()


def answer_udp(srv, query, addr):
    resp = query_upstream(query)
    if resp:
        try:
            srv.sendto(resp, addr)
        except OSError:
            pass


def read_exact(conn, n):
    buf = b""
    while len(buf) < n:
        chunk = conn.recv(n - len(buf))
        if not chunk:
            return None
        buf += chunk
    return buf


def serve_tcp(ip):
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((ip, PORT))
    srv.listen(64)
    print(f"ns-dnsfwd TCP listening on {ip}:{PORT}", flush=True)
    while True:
        try:
            conn, addr = srv.accept()
        except OSError:
            continue
        threading.Thread(target=handle_tcp, args=(conn,), daemon=True).start()


def handle_tcp(conn):
    try:
        while True:
            hdr = read_exact(conn, 2)
            if hdr is None:
                break
            (n,) = struct.unpack(">H", hdr)
            query = read_exact(conn, n)
            if query is None:
                break
            resp = query_upstream(query)
            if resp is None:
                break
            conn.sendall(struct.pack(">H", len(resp)) + resp)
    except OSError:
        pass
    finally:
        try:
            conn.close()
        except OSError:
            pass


def main():
    ips = sys.argv[1:] or ["127.0.0.1"]
    bound = 0
    for ip in ips:
        for serve in (serve_udp, serve_tcp):
            try:
                threading.Thread(target=serve, args=(ip,), daemon=True).start()
                bound += 1
            except OSError as e:
                print(f"ns-dnsfwd: gagal bind {ip}: {e}", flush=True)
    if not bound:
        print("ns-dnsfwd: tidak ada bind yang berhasil", flush=True)
        sys.exit(1)
    threading.Event().wait()


if __name__ == "__main__":
    main()
PYEOF
chmod 755 /usr/local/bin/ns-dnsfwd
python3 -m py_compile /usr/local/bin/ns-dnsfwd && echo "ns-dnsfwd terpasang & valid"
echo
echo "=== 2) Buat service ns-dnsfwd ==="
PUBIP=$(hostname -I 2>/dev/null | awk '{print $1}')
echo "IP publik VPS: ${PUBIP:-tidak terdeteksi}"
cat > /etc/systemd/system/ns-dnsfwd.service <<UNIT
[Unit]
Description=NS TUNNELING VIP DNS Forwarder (port 53 lokal)
After=network-online.target
[Service]
ExecStart=/usr/bin/python3 /usr/local/bin/ns-dnsfwd 127.0.0.1
Restart=on-failure
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now ns-dnsfwd 2>&1 | tail -1
sleep 2
echo "ns-dnsfwd: $(systemctl is-active ns-dnsfwd)"
ss -unlp 2>/dev/null | grep -E ':53([[:space:]]|$)' || true
echo
echo "=== 3) Uji jawab DNS (loopback saja -- PUBIP sengaja tidak di-bind) ==="
python3 - <<'PROBE'
import socket, sys
q = bytes.fromhex("12340100000100000000000006676f6f676c6503636f6d0000010001")
targets = ["127.0.0.1"] + ([sys.argv[1]] if len(sys.argv) > 1 and sys.argv[1] else [])
for t in targets:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(4)
        s.connect((t, 53)); s.send(q); data = s.recv(4096); s.close()
        ok = data[:2] == b"\x12\x34"
        print(f"DNS ke {t}:53 -> {'OK (%d byte, %d jawaban)' % (len(data), int.from_bytes(data[6:8], 'big')) if ok else 'respons lain'}")
    except Exception as e:
        print(f"DNS ke {t}:53 -> GAGAL ({e})")
PROBE
echo
echo "=== 4) SlowDNS harus tetap utuh ==="
ss -unlp 2>/dev/null | grep -E ':5300([[:space:]]|$)' && echo "dnstt:5300 tetap listen - SlowDNS aman" || echo "PERINGATAN: dnstt tidak terlihat di 5300"
echo
echo "Selesai. Putuskan & sambungkan lagi DarkTunnel-nya, lalu perhatikan baris HTTP Ping."
