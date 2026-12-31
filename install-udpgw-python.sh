#!/bin/bash
# NS TUNNELING VIP - ganti gateway UDP (udp-mini) ke ns-udpgw (Python, protokol BadVPN)
# Alasan: binary udp-mini bawaan terbukti menerima koneksi tetapi tidak pernah
# meneruskan paket UDP (13 varian uji gagal, echo lokal pun tidak menerima apa pun).
set -u
echo "=== 1) Pasang /usr/local/bin/ns-udpgw ==="
cat > /usr/local/bin/ns-udpgw <<'PYEOF'
#!/usr/bin/env python3
"""NS TUNNELING VIP - UDP gateway (protokol BadVPN udpgw) untuk aplikasi tunnel.
Pengganti binary udp-mini bawaan yang terbukti tidak meneruskan paket.
Frame TCP per paket: [len 2B BE][flags 1B][addr 4B/16B][port 2B BE][data]
Balasan memakai format yang sama dengan alamat sumber paket UDP.
Pemakaian: ns-udpgw <port>   (listen di 127.0.0.1 saja)

v7 -- intersepsi DNS: tujuan port 53 ditulis ulang ke 8.8.8.8:53 (IPv4)
sementara alamat tujuan asli tetap dipakai untuk atribusi balasan.
Alasan: DNS operator IPv6/DNS64 dari HP tidak bisa keluar dari VPS ini
(tanpa egress IPv6). Hanya port 53 yang ditulis ulang. Best-effort.

v9 -- guard connect(): satu paket UDP ke destinasi tanpa rute (mis. QUIC
Chrome ke IPv6) membuat connect() melempar OSError, yang dulu menutup
SELURUH sesi UDPGW secara diam-diam (handle_client menangkapnya lalu
finally menutup semua link + koneksi TCP klien). Sekarang link yang
gagal connect ditandai mati saja -- sesi tetap hidup, paket berikutnya
(DNS dsb.) tetap dilayani.
"""
import socket
import struct
import sys
import threading
import time


def read_exact(conn, n):
    buf = b""
    while len(buf) < n:
        chunk = conn.recv(n - len(buf))
        if not chunk:
            return None
        buf += chunk
    return buf


# DNS publik yang dipakai untuk query DNS (port 53) dari terowongan (v7).
# Latar: HP (XL/NAT64) sering memakai DNS operator IPv6/DNS64 yang tidak
# bisa keluar dari VPS (tanpa egress IPv6), sehingga query DNS lewat UDPGW
# hilang tanpa jawaban dan browser tidak bisa dibuka. Karena itu SEMUA
# tujuan port 53 ditulis ulang ke DNS publik IPv4 8.8.8.8:53, sementara
# alamat tujuan ASLI tetap disimpan untuk atribusi balasan (klien tetap
# melihat balasan datang dari DNS yang ia tanya). Hanya port 53 yang
# ditulis ulang; lalu lintas UDP lain tidak disentuh. BEST-EFFORT (v7):
# ini menutup celah IPv6/DNS64 yang tidak dicakup redirect v6, tapi belum
# terbukti memperbaiki browsing -- tes dari HP tetap penentu.
DNS_REWRITE_TARGET = ("8.8.8.8", 53)


class UdpLink:
    """Satu hubungan UDP ke satu tujuan, untuk satu koneksi TCP klien.

    dest = tujuan asli (untuk atribusi balasan); socket UDP benar-benar
    terhubung ke real_dest (sama dengan dest, kecuali port 53 yang
    ditulis ulang ke DNS_REWRITE_TARGET).
    """

    def __init__(self, client_conn, dest, send_lock):
        self.dest = dest
        self.client = client_conn
        self.send_lock = send_lock
        if dest[1] == 53:
            self.real_dest = DNS_REWRITE_TARGET
        else:
            self.real_dest = dest
        family = socket.AF_INET6 if ":" in self.real_dest[0] else socket.AF_INET
        self.sock = socket.socket(family, socket.SOCK_DGRAM)
        try:
            self.sock.connect(self.real_dest)
        except OSError:
            # v9 -- destinasi tanpa rute (mis. QUIC ke IPv6): link ini
            # mati, tapi sesi TIDAK boleh ikut mati. Dulu exception ini
            # lolos ke handle_client dan menutup seluruh sesi diam-diam.
            print("ns-udpgw dead %s:%d (no route)" % (dest[0], dest[1]), flush=True)
            try:
                self.sock.close()
            except OSError:
                pass
            self.sock = None
            self.last = time.time()
            self.alive = False
            return
        if dest[1] == 53:
            print("ns-udpgw DNS %s:%d -> 8.8.8.8:53" % (dest[0], dest[1]), flush=True)
        self.last = time.time()
        self.alive = True
        threading.Thread(target=self.pump, daemon=True).start()

    def pump(self):
        while self.alive:
            try:
                self.sock.settimeout(30)
                data = self.sock.recv(65535)
            except socket.timeout:
                if time.time() - self.last > 120:
                    break
                continue
            except OSError:
                break
            if not data:
                continue
            self.last = time.time()
            src_ip, src_port = self.dest
            if ":" in src_ip:
                flags, addr = 0x01, socket.inet_pton(socket.AF_INET6, src_ip)
            else:
                flags, addr = 0x00, socket.inet_aton(src_ip)
            body = bytes([flags]) + addr + struct.pack(">H", src_port) + data
            try:
                with self.send_lock:
                    self.client.sendall(struct.pack(">H", len(body)) + body)
            except OSError:
                break
        self.alive = False
        try:
            self.sock.close()
        except OSError:
            pass

    def send(self, data):
        if not self.alive or self.sock is None:
            return  # v9 -- link mati (connect gagal): paket dibuang, sesi hidup.
        self.last = time.time()
        try:
            self.sock.send(data)
        except OSError:
            self.alive = False

    def close(self):
        self.alive = False
        if self.sock is not None:
            try:
                self.sock.close()
            except OSError:
                pass


def handle_client(conn):
    links = {}
    send_lock = threading.Lock()
    try:
        while True:
            hdr = read_exact(conn, 2)
            if hdr is None:
                break
            (n,) = struct.unpack(">H", hdr)
            if n < 7:
                break
            body = read_exact(conn, n)
            if body is None:
                break
            if body[0] & 0x01:  # IPv6
                if n < 19:
                    break
                ip = socket.inet_ntop(socket.AF_INET6, body[1:17])
                port = struct.unpack(">H", body[17:19])[0]
                data = body[19:]
            else:  # IPv4
                ip = socket.inet_ntoa(body[1:5])
                port = struct.unpack(">H", body[5:7])[0]
                data = body[7:]
            key = (ip, port)
            link = links.get(key)
            if link is None or not link.alive:
                try:
                    link = UdpLink(conn, key, send_lock)
                except OSError:
                    # v9 -- sabuk pengaman: pembuatan link gagal apa pun
                    # alasannya, lewati paket ini dan LANJUTKAN loop.
                    # Jangan break / jangan tutup sesi.
                    continue
                links[key] = link
            if data:
                link.send(data)
    except OSError:
        pass
    finally:
        for link in links.values():
            link.close()
        try:
            conn.close()
        except OSError:
            pass


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 7300
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", port))
    srv.listen(128)
    print(f"ns-udpgw listening on 127.0.0.1:{port}", flush=True)
    while True:
        conn, _addr = srv.accept()
        threading.Thread(target=handle_client, args=(conn,), daemon=True).start()


if __name__ == "__main__":
    main()
PYEOF
chmod 755 /usr/local/bin/ns-udpgw
python3 -m py_compile /usr/local/bin/ns-udpgw && echo "ns-udpgw terpasang & valid"
echo
echo "=== 2) Cadangkan unit lama, arahkan ExecStart ke ns-udpgw ==="
BK=/root/udp-mini-units-backup-$(date +%Y%m%d-%H%M%S)
mkdir -p "$BK"
for n in 1 2 3; do
  uf=/etc/systemd/system/udp-mini-$n.service
  case $n in 1) uport=7100;; 2) uport=7200;; 3) uport=7300;; esac
  cp "$uf" "$BK/"
  sed -i "s|^ExecStart=.*|ExecStart=/usr/bin/python3 /usr/local/bin/ns-udpgw ${uport}|" "$uf"
  echo "$uf -> ns-udpgw port ${uport}"
done
systemctl daemon-reload
systemctl restart udp-mini-1 udp-mini-2 udp-mini-3
sleep 2
for s in udp-mini-1 udp-mini-2 udp-mini-3; do echo "$s: $(systemctl is-active $s)"; done
echo
echo "=== 3) Uji DNS lewat ketiga port ==="
OK=1
for p in 7100 7200 7300; do
python3 - "$p" <<'PROBE' || OK=0
import socket, struct, sys
port = int(sys.argv[1])
dns = bytes.fromhex("12340100000100000000000006676f6f676c6503636f6d0000010001")
pkt = struct.pack(">H", 1 + 4 + 2 + len(dns)) + b"\x00" + socket.inet_aton("8.8.8.8") + struct.pack(">H", 53) + dns
try:
    s = socket.create_connection(("127.0.0.1", port), timeout=5); s.settimeout(6)
    s.sendall(pkt); data = s.recv(4096); s.close()
    if b"\x12\x34" in data:
        print(f"PORT {port}: OK - jawaban DNS diterima"); sys.exit(0)
    print(f"PORT {port}: respons lain ({len(data)} byte)"); sys.exit(1)
except Exception as e:
    print(f"PORT {port}: GAGAL ({e})"); sys.exit(1)
PROBE
done
echo
if [ "$OK" = "1" ]; then
  echo "BERHASIL: ketiga port UDP gateway kini melayani dengan ns-udpgw."
  echo "Cadangan unit lama tersimpan di $BK (tidak dipakai lagi)."
  echo "Sekarang putuskan & sambungkan lagi DarkTunnel-nya:"
  echo "- 'Checking udp connection' seharusnya lolos"
  echo "- 'HTTP Ping Unknown Host' seharusnya berhenti"
else
  echo "Uji gagal - mengembalikan unit lama dari $BK ..."
  cp "$BK"/udp-mini-*.service /etc/systemd/system/
  systemctl daemon-reload
  systemctl restart udp-mini-1 udp-mini-2 udp-mini-3
  echo "Rollback selesai. Kirim hasil ini untuk diagnosis lanjut."
fi
