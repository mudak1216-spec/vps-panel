#!/bin/bash
# NS TUNNELING VIP - pasang pemisah DNS port 53 versi panel v81.
#
# Versi lama skrip ini (v48) memasang DNAT string-match hardcode
# "ns-free"/"nsidik99" + tangkap-semua ke ns-dnsfwd:5353 dan unit
# ns-dnsfwd bind 127.0.0.1:5353. Itu sudah tidak sesuai arsitektur
# merged: PREROUTING UDP 53 kini chain SLOWDNS_MERGED (DNAT
# nsinject- -> 127.0.0.1:15354, umum -> 127.0.0.1:5300) milik
# ns-slowdns-rules-apply, OUTPUT UDP redirect dihapus, OUTPUT TCP
# 53 ke ns-dnsfwd 127.0.0.1:53 dipertahankan. Skrip ini sekarang
# hanya memasang file media/ versi v81 dari pohon panel yang sama,
# supaya tidak ada dua definisi aturan yang bertabrakan.
# v81: demux UDP53 (ns-dns-demux :5353) dipasang+enable TANPA SYARAT
# di sini juga, terpisah dari NSDNS/material (akar blackhole p9kp
# v80: demux tidak pernah terpasang di VPS fresh, DNAT ke :5353
# kosong). rules-apply v81 menolak DNAT bila demux tidak listen.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for f in media/ns-dnsfwd media/ns-dns53-apply media/ns-slowdns-probe \
         media/ns-dns-demux-linux-amd64 media/ns-dns-demux-linux-arm64 \
         media/ns-dns-demux.service slowdns-merged/ns-slowdns-rules-apply; do
    if [[ ! -s "$SCRIPT_DIR/$f" ]]; then
        echo "[ERROR] $SCRIPT_DIR/$f tidak ditemukan. Jalankan skrip ini dari folder vip/ panel v81 yang utuh." >&2
        exit 1
    fi
done
[[ "$(id -u)" == "0" ]] || { echo "[ERROR] Jalankan sebagai root." >&2; exit 1; }

echo "=== 1) Pasang ns-dnsfwd (loopback saja) + unit ==="
install -o root -g root -m 0755 "$SCRIPT_DIR/media/ns-dnsfwd" /usr/local/bin/ns-dnsfwd
python3 -m py_compile /usr/local/bin/ns-dnsfwd && echo "ns-dnsfwd valid"
cat > /etc/systemd/system/ns-dnsfwd.service <<'UNIT'
[Unit]
Description=NS TUNNELING VIP DNS Forwarder (port 53 lokal)
After=network-online.target
[Service]
ExecStart=/usr/bin/python3 /usr/local/bin/ns-dnsfwd 127.0.0.1
Restart=on-failure
[Install]
WantedBy=multi-user.target
UNIT

echo "=== 2) Pasang demux UDP53 tanpa syarat + ns-dns53-apply + probe v81 + unit split ==="
case "$(uname -m)" in
    x86_64|amd64) _demux_arch=amd64 ;;
    aarch64|arm64) _demux_arch=arm64 ;;
    *) echo "[ERROR] Arsitektur $(uname -m) tidak punya binary ns-dns-demux." >&2; exit 1 ;;
esac
install -o root -g root -m 0755 "$SCRIPT_DIR/media/ns-dns-demux-linux-$_demux_arch" /usr/local/sbin/ns-dns-demux
install -o root -g root -m 0644 "$SCRIPT_DIR/media/ns-dns-demux.service" /etc/systemd/system/ns-dns-demux.service
install -o root -g root -m 0755 "$SCRIPT_DIR/slowdns-merged/ns-slowdns-rules-apply" /usr/local/sbin/ns-slowdns-rules-apply
install -o root -g root -m 0755 "$SCRIPT_DIR/media/ns-dns53-apply" /usr/local/sbin/ns-dns53-apply
install -o root -g root -m 0755 "$SCRIPT_DIR/media/ns-slowdns-probe" /usr/local/sbin/ns-slowdns-probe
systemctl daemon-reload >/dev/null 2>&1 || true
systemctl enable ns-dns-demux >/dev/null 2>&1 || true
systemctl restart ns-dns-demux >/dev/null 2>&1 || systemctl start ns-dns-demux >/dev/null 2>&1 || true
systemctl disable --now ns-dns-apex >/dev/null 2>&1 || true
_demux_ok=0
for _i in 1 2 3 4 5; do
    if python3 -c 'import sys; port="%04X"%5353; sys.exit(0 if any(len(f)>3 and f[1].rsplit(":",1)[-1]==port and f[3]=="07" for path in ("/proc/net/udp","/proc/net/udp6") for f in [l.split() for l in open(path).read().splitlines()[1:]]) else 1)' 2>/dev/null; then
        _demux_ok=1; break
    fi
    sleep 1
done
if [[ "$_demux_ok" != "1" ]]; then
    echo "[GAGAL] ns-dns-demux tidak listen UDP :5353 (SLOWDNS_DEMUX_OK=0); DNAT UDP53 dibatalkan supaya tidak blackhole. Cek: journalctl -u ns-dns-demux -n 50" >&2
    exit 1
fi
echo "SLOWDNS_DEMUX_OK=1 (ns-dns-demux listen UDP :5353)"
cat > /etc/systemd/system/ns-dns53-split.service <<'UNIT'
[Unit]
Description=NS TUNNELING VIP aturan DNS port 53 (v81: satu DNAT demux dipertahankan)
After=network-online.target ns-dns-demux.service slowdns.service slowdns-rules.service nsdns.service
Wants=network-online.target ns-dns-demux.service
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ns-dns53-apply
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable ns-dnsfwd ns-dns53-split >/dev/null 2>&1 || true
systemctl restart ns-dnsfwd
sleep 1
echo "ns-dnsfwd: $(systemctl is-active ns-dnsfwd 2>/dev/null || echo tidak-aktif)"
iptables -t nat -S PREROUTING > "/root/iptables-nat-backup-$(date +%Y%m%d-%H%M%S).txt" 2>/dev/null || true
/usr/local/sbin/ns-dns53-apply

echo "=== 3) Probe nyata SlowDNS/NSDNS ==="
if [[ -s /etc/slowdns/nsdomain || -s /etc/nsdns/nsdomain ]]; then
    /usr/local/sbin/ns-slowdns-probe
    probe_rc=$?
    if [[ "$probe_rc" != "0" ]]; then
        echo "[GAGAL] Probe SlowDNS/NSDNS gagal (exit $probe_rc). Lihat baris PROBE_OK di atas." >&2
        exit "$probe_rc"
    fi
else
    echo "SlowDNS/NSDNS belum terkonfigurasi; probe dilewati."
fi
echo "Selesai. Aturan v81 terpasang (demux :5353 listen, satu DNAT chain SLOWDNS_MERGED, OUTPUT UDP 53 bersih)."
