#!/bin/bash
# NS TUNNELING VIP - pasang banner SSH Royal Imperial.
# Pemakaian: bash install-banner.sh [html|plain|color]   (bawaan: html)
# - html  : banner HTML emas (dirender berwarna oleh log aplikasi).
# - plain : teks polos untuk klien yang tidak merender HTML.
# - color : kode warna ANSI emas untuk terminal.
# Banner ditulis lokal dari heredoc (tidak mengunduh dari internet),
# banner lama dibackup ke /root/issue.net.bak-<tanggal>.
set -u
MODE="${1:-html}"
case "$MODE" in
    html|plain|color) ;;
    *) echo "Pemakaian: bash install-banner.sh [html|plain|color]"; exit 1 ;;
esac
# NS_BANNER_ROOT hanya untuk uji sandbox; di VPS kosong = path asli.
ROOT="${NS_BANNER_ROOT:-}"
ISSUE="$ROOT/etc/issue.net"
if [[ -z "$ROOT" && "$(id -u)" != "0" ]]; then
    echo "Jalankan sebagai root (banner menulis /etc/issue.net)." >&2
    exit 1
fi
mkdir -p "$ROOT/root" "$(dirname "$ISSUE")" || { echo "Gagal membuat folder banner." >&2; exit 1; }
# Backup banner lama WAJIB dan unik anti-timpa: bila backup gagal,
# banner lama tidak ditimpa sama sekali.
if [[ -f "$ISSUE" ]]; then
    BACKUP=""
    for _try in 1 2 3 4 5 6 7 8 9 10; do
        _cand="$ROOT/root/issue.net.bak-$(date +%Y%m%d-%H%M%S)-$$-$RANDOM"
        if cp -a "$ISSUE" "$_cand" 2>/dev/null; then BACKUP="$_cand"; break; fi
    done
    [[ -n "$BACKUP" ]] || { echo "Gagal membackup banner lama; banner tidak diubah." >&2; exit 1; }
    echo "Banner lama dibackup ke $BACKUP"
fi
# File sementara di folder tujuan yang sama agar mv atomik (satu filesystem).
TMP="$(mktemp "$(dirname "$ISSUE")/.issue.net.tmp.XXXXXX")" || { echo "Gagal membuat file sementara"; exit 1; }
trap 'rm -f "$TMP"' EXIT
case "$MODE" in
html)
cat > "$TMP" <<'BANNER_HTML'
<center><p align="center"><b><font color="#D4AF37">♛ NS TUNNELING VIP ♛</font></b><br>
<b><font color="#D4AF37">✦ LAYANAN PREMIUM ✦</font></b><br>
<font color="#D4AF37">◇────────────────────────◇</font><br>
&nbsp;<br>
<font color="#F5DC8C">♛ Kecepatan Tinggi, Ping Rendah</font><br>
<font color="#F5DC8C">♛ SSH / WS / SSL / Dropbear</font><br>
<font color="#F5DC8C">♛ SlowDNS &amp; Xray Premium</font><br>
<font color="#F5DC8C">♛ Maksimal 2 Device / IP</font><br>
&nbsp;<br>
<b><font color="#D4AF37">— ATURAN SERVER —</font></b><br>
<font color="#FF4444">✦ Dilarang Torrent &amp; P2P</font><br>
<font color="#FF4444">✦ Dilarang DDoS &amp; Hacking</font><br>
<font color="#FF4444">✦ Dilarang Spam &amp; Phishing</font><br>
<font color="#FF4444">✦ Dilarang Multi-Login Berlebihan</font><br>
&nbsp;<br>
<b><font color="#FF4444">⚠ MELANGGAR = BANNED PERMANEN!</font></b><br>
&nbsp;<br>
<font color="#D4AF37">────────────────────────────</font><br>
Kualitas adalah kehormatan kami.<br>
Terima kasih atas kepercayaan Anda memilih<br>
<b><font color="#D4AF37">NS TUNNELING VIP</font></b></p></center>
BANNER_HTML
    SRC="HTML Royal Imperial (berwarna, tengah)" ;;
plain)
cat > "$TMP" <<'BANNER_PLAIN'
        ♛ NS TUNNELING VIP ♛
        ✦ LAYANAN PREMIUM ✦
◇────────────────────────◇

♛ Kecepatan Tinggi, Ping Rendah
♛ SSH / WS / SSL / Dropbear
♛ SlowDNS & Xray Premium
♛ Maksimal 2 Device / IP

— ATURAN SERVER —
✦ Dilarang Torrent & P2P
✦ Dilarang DDoS & Hacking
✦ Dilarang Spam & Phishing
✦ Dilarang Multi-Login Berlebihan

⚠ MELANGGAR = BANNED PERMANEN!

────────────────────────────
Kualitas adalah kehormatan kami.
Terima kasih atas kepercayaan Anda memilih
NS TUNNELING VIP
BANNER_PLAIN
    SRC="polos Royal Imperial (tanpa warna)" ;;
color)
    # Varian ANSI dibuat dari teks polos + kode warna emas/merah.
    {
        printf '\033[1;33m        ♛ NS TUNNELING VIP ♛\n        ✦ LAYANAN PREMIUM ✦\n◇────────────────────────◇\033[0m\n\n'
        printf '\033[33m♛ Kecepatan Tinggi, Ping Rendah\n♛ SSH / WS / SSL / Dropbear\n♛ SlowDNS & Xray Premium\n♛ Maksimal 2 Device / IP\033[0m\n\n'
        printf '\033[1;33m— ATURAN SERVER —\033[0m\n'
        printf '\033[31m✦ Dilarang Torrent & P2P\n✦ Dilarang DDoS & Hacking\n✦ Dilarang Spam & Phishing\n✦ Dilarang Multi-Login Berlebihan\033[0m\n\n'
        printf '\033[1;31m⚠ MELANGGAR = BANNED PERMANEN!\033[0m\n\n'
        printf '\033[33m────────────────────────────\033[0m\nKualitas adalah kehormatan kami.\nTerima kasih atas kepercayaan Anda memilih\n\033[1;33mNS TUNNELING VIP\033[0m\n'
    } > "$TMP"
    SRC="ANSI Royal Imperial (terminal saja)" ;;
esac
chmod 0644 "$TMP" || { echo "Gagal mengatur izin banner sementara." >&2; exit 1; }
mv -f "$TMP" "$ISSUE" || { echo "Gagal menulis $ISSUE (jalankan sebagai root)." >&2; exit 1; }
trap - EXIT
echo "Banner $SRC terpasang."
if [[ -n "$ROOT" ]]; then
    echo "Mode uji: restart service dilewati."
    exit 0
fi
# Restart gagal = exit non-zero (banner sudah terpasang, tapi service
# yang tidak restart berarti banner baru belum tentu tampil).
if ! command -v systemctl >/dev/null 2>&1; then
    echo "systemctl tidak tersedia; restart dropbear/ssh manual agar banner tampil." >&2
    exit 1
fi
RESTART_FAILED=""
for svc in dropbear ssh; do
    # Lewati unit yang memang tidak terpasang; unit ada tapi restart
    # gagal/tidak aktif sesudahnya adalah kegagalan nyata.
    systemctl cat "$svc" >/dev/null 2>&1 || continue
    if ! systemctl restart "$svc" >/dev/null 2>&1; then
        RESTART_FAILED="$RESTART_FAILED $svc(restart-gagal)"
    elif ! systemctl is-active --quiet "$svc" 2>/dev/null; then
        RESTART_FAILED="$RESTART_FAILED $svc(tidak-aktif)"
    fi
done
echo "Dropbear: $(systemctl is-active dropbear 2>/dev/null || echo unknown) | SSH: $(systemctl is-active ssh 2>/dev/null || echo unknown)"
if [[ -n "$RESTART_FAILED" ]]; then
    echo "Banner terpasang, tetapi service gagal restart:$RESTART_FAILED" >&2
    exit 1
fi
echo "Putuskan lalu sambungkan lagi untuk melihat banner baru di aplikasi."
