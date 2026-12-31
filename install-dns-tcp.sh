#!/bin/bash
# NS TUNNELING VIP - jawab DNS-over-TCP aplikasi tunnel secara lokal.
# Latar: DarkTunnel menerjemahkan DNS lewat kanal TCP ke 1.1.1.1:53 / 1.0.0.1:53
# di dalam tunnel (terbukti dari rekaman SYN di interface luar), tetapi koneksi
# TCP port 53 keluar dari VPS tidak pernah dijawab upstream -> "Unknown Host".
# Perbaikan: aturan OUTPUT mengalihkan TCP/53 ke ns-dnsfwd lokal (127.0.0.1:53)
# yang meneruskan lewat UDP (jalur yang sehat). Aturan lain tidak diubah.
set -u
echo "=== 1) Perbarui & jalankan ns-dns53-apply ==="
cat > /usr/local/sbin/ns-dns53-apply <<'APPLYEOF'
#!/bin/bash
# NS TUNNELING VIP - aturan DNS port 53:
# Masuk (PREROUTING): query bernama SlowDNS (mengandung "ns-free" / "nsidik99")
#   -> dnstt 127.0.0.1:5300; query DNS biasa -> ns-dnsfwd 127.0.0.1:5353.
# Keluar (OUTPUT): koneksi TCP port 53 dari server sendiri (mis. kanal direct-tcpip
#   Dropbear untuk DNS-over-TCP aplikasi tunnel ke 1.1.1.1/8.8.8.8) dialihkan ke
#   ns-dnsfwd 127.0.0.1:53, karena egress TCP/53 VPS tidak dijawab upstream.
# Idempotent: aturan lama milik skrip ini dihapus dulu, lalu dipasang berurutan.
R1=(-p udp --dport 53 -m string --string "ns-free" --algo bm -j DNAT --to-destination 127.0.0.1:5300)
R2=(-p udp --dport 53 -m string --string "nsidik99" --algo bm -j DNAT --to-destination 127.0.0.1:5300)
R3=(-p udp --dport 53 -j DNAT --to-destination 127.0.0.1:5353)
iptables -t nat -D PREROUTING "${R1[@]}" 2>/dev/null
iptables -t nat -D PREROUTING "${R2[@]}" 2>/dev/null
iptables -t nat -D PREROUTING "${R3[@]}" 2>/dev/null
iptables -t nat -I PREROUTING 1 "${R3[@]}"
iptables -t nat -I PREROUTING 1 "${R2[@]}"
iptables -t nat -I PREROUTING 1 "${R1[@]}"
R4=(-p tcp --dport 53 ! -d 127.0.0.1 -j REDIRECT --to-ports 53)
iptables -t nat -D OUTPUT "${R4[@]}" 2>/dev/null
iptables -t nat -A OUTPUT "${R4[@]}"
echo "Aturan DNS port 53 terpasang:"
iptables -t nat -S PREROUTING | grep -E 'dport 53' | head -6
iptables -t nat -S OUTPUT | grep -E 'dport 53'
APPLYEOF
chmod 755 /usr/local/sbin/ns-dns53-apply
systemctl is-active ns-dnsfwd >/dev/null 2>&1 || systemctl start ns-dnsfwd
bash /usr/local/sbin/ns-dns53-apply
echo
echo "=== 2) Uji: DNS-over-TCP ke 1.1.1.1:53 dari VPS (kini dijawab lokal) ==="
python3 - <<'PYEOF'
import socket, struct
def build(name):
    q = b"\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00"
    for part in name.split("."):
        q += bytes([len(part)]) + part.encode()
    return q + b"\x00\x00\x01\x00\x01"
for ip in ("1.1.1.1", "1.0.0.1"):
    try:
        s = socket.create_connection((ip, 53), timeout=5)
        msg = build("help.line.me")
        s.sendall(struct.pack(">H", len(msg)) + msg)
        hdr = s.recv(2)
        (n,) = struct.unpack(">H", hdr)
        data = b""
        while len(data) < n:
            chunk = s.recv(n - len(data))
            if not chunk:
                break
            data += chunk
        s.close()
        an = struct.unpack(">H", data[6:8])[0] if len(data) >= 8 else 0
        print(f"TCP DNS ke {ip}:53 -> {'OK' if data[:2] == b'\x12\x34' and an > 0 else 'respons kosong/lain'} ({n} byte, {an} jawaban untuk help.line.me)")
    except Exception as e:
        print(f"TCP DNS ke {ip}:53 -> GAGAL ({e})")
PYEOF
echo
echo "Selesai. Sambungkan lagi DarkTunnel: HTTP Ping seharusnya kini berisi angka ms"
echo "dan YouTube/browser bisa dibuka. Aturan ini ikut dipasang ulang tiap boot"
echo "oleh service ns-dns53-split yang sudah ada."
