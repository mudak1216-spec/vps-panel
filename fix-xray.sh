#!/bin/bash
# ============================================================
#  fix-xray.sh — Diagnosa & perbaikan service Xray
#  NS TUNNELING VIP
#
#  Jalankan di VPS sebagai root:
#      bash fix-xray.sh
#
#  Yang dilakukan script ini, berurutan:
#   1. Cek binary xray (install ulang bila hilang)
#   2. Cek config /etc/xray/config.json (pulihkan dari paket
#      bila hilang, lalu uji dengan mode test xray)
#   3. Cek unit systemd xray.service (tulis ulang bila hilang)
#   4. Cek bentrok port 10000-10008
#   5. daemon-reload + enable + restart xray
#   6. Verifikasi: service aktif + port listen
#
#  Semua langkah dicetak ke layar. Bila masih gagal, kirim
#  seluruh output script ini untuk diagnosa lanjut.
# ============================================================

G="\e[92;1m"; R="\e[1;31m"; Y="\e[33m"; C="\e[36m"; NC="\e[0m"
ok()   { echo -e " ${G}[OK]${NC} $1"; }
bad()  { echo -e " ${R}[GAGAL]${NC} $1"; }
info() { echo -e " ${C}.....${NC} $1"; }
warn() { echo -e " ${Y}[INFO]${NC} $1"; }

if [[ $EUID -ne 0 ]]; then
    echo "Harus dijalankan sebagai root."
    exit 1
fi

XRAY=/usr/local/bin/xray
CFG=/etc/xray/config.json
UNIT=/etc/systemd/system/xray.service

echo ""
echo "========== 1. BINARY XRAY =========="
if [[ -x "$XRAY" ]]; then
    ok "Binary ada: $XRAY"
    "$XRAY" version 2>&1 | head -2
else
    bad "Binary tidak ada / tidak bisa dieksekusi: $XRAY"
    info "Mengunduh installer resmi Xray..."
    rm -f /tmp/xray-install-release.sh
    if ! curl -fsSL --retry 3 --connect-timeout 15 --max-time 180 \
        "https://github.com/XTLS/Xray-install/raw/main/install-release.sh" \
        -o /tmp/xray-install-release.sh; then
        bad "Gagal mengunduh installer Xray. Periksa koneksi internet VPS."
        exit 1
    fi
    if ! bash /tmp/xray-install-release.sh install --without-geodata; then
        bad "Installer resmi Xray gagal."
        exit 1
    fi
    rm -f /tmp/xray-install-release.sh
    if [[ -x "$XRAY" ]] && "$XRAY" version >/dev/null 2>&1; then
        ok "Binary Xray berhasil dipasang ulang."
    else
        bad "Binary tetap tidak valid setelah install ulang."
        exit 1
    fi
fi

echo ""
echo "========== 2. CONFIG =========="
if [[ -s "$CFG" ]]; then
    ok "Config ada: $CFG ($(wc -c <"$CFG") byte)"
else
    bad "Config tidak ada / kosong: $CFG"
    FOUND=""
    for cand in /root/vip/vip/media/config.json /root/vip/media/config.json \
               ./media/config.json /root/*/vip/media/config.json; do
        if [[ -s "$cand" ]]; then FOUND="$cand"; break; fi
    done
    if [[ -n "$FOUND" ]]; then
        cp -f "$FOUND" "$CFG"
        ok "Config dipulihkan dari: $FOUND"
    else
        bad "Config tidak ditemukan di paket. Perbaiki paket dulu, lalu jalankan lagi script ini."
        exit 1
    fi
fi
# Uji sebagai www-data — persis seperti service xray berjalan.
# (Tes sebagai root bisa lolos padahal www-data tidak bisa membaca file.)
if ! runuser -u www-data -- test -r "$CFG" 2>/dev/null; then
    bad "Config TIDAK BISA DIBACA oleh www-data (service xray jalan sebagai www-data)."
    info "Memperbaiki permission: chmod 640 $CFG ..."
    chown root:www-data "$CFG" 2>/dev/null; chmod 0640 "$CFG"
    chmod 0755 /etc/xray 2>/dev/null || true
fi
info "Menguji config dengan xray (mode test, sebagai www-data)..."
if runuser -u www-data -- "$XRAY" run -test -config "$CFG" >/tmp/xray-test.log 2>&1; then
    ok "Config VALID menurut xray."
else
    bad "Config DITOLAK xray. Ini penyebab service mati. Isi error:"
    echo "--------------------------------------------------"
    cat /tmp/xray-test.log
    echo "--------------------------------------------------"
    exit 1
fi

echo ""
echo "========== 3. UNIT SYSTEMD =========="
if [[ -s "$UNIT" ]]; then
    ok "Unit ada: $UNIT"
else
    warn "Unit tidak ada — menulis unit baru..."
    cat > "$UNIT" <<'EOF'
[Unit]
Description=Xray Service
After=network.target nss-lookup.target

[Service]
User=www-data
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ExecStart=/usr/local/bin/xray run -config /etc/xray/config.json
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000

[Install]
WantedBy=multi-user.target
EOF
    ok "Unit baru ditulis."
fi

echo ""
echo "========== 4. PORT 10000-10008 =========="
if ss -tlnp 2>/dev/null | grep -E ':1000[0-9][[:space:]]' ; then
    warn "Ada proses lain yang memakai port 10000-10008 (lihat di atas)."
else
    info "Belum ada yang listen di 10000-10008 (normal bila xray sedang mati)."
fi

echo ""
echo "========== 5. START SERVICE =========="
systemctl daemon-reload
systemctl enable xray >/dev/null 2>&1
systemctl restart xray
sleep 3
if systemctl is-active --quiet xray; then
    ok "Xray AKTIF: $(systemctl is-active xray)"
else
    bad "Xray masih TIDAK AKTIF setelah restart. Log terakhir:"
    echo "--------------------------------------------------"
    journalctl -u xray -n 40 --no-pager 2>/dev/null
    echo "--------------------------------------------------"
    systemctl status xray --no-pager -l 2>/dev/null | head -25
    exit 1
fi

echo ""
echo "========== 6. VERIFIKASI =========="
ss -tlnp 2>/dev/null | grep -E ':1000[0-9][[:space:]]' || warn "Port 10000-10008 belum listen — periksa log di atas."
echo ""
ok "Selesai. Buka menu lagi (ketik: menu) dan cek baris XRAY sudah ON."
echo ""
