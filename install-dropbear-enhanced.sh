#!/usr/bin/env bash
# NS TUNNELING VIP - Pasang Dropbear Enhanced v2019.78 di VPS yang sudah berjalan.
# Mengganti Dropbear paket distro dengan build v2019.78 (support Enhanced &
# Legacy KEX, pola yang sama seperti script V16). Jalankan sebagai root:
#   bash install-dropbear-enhanced.sh
# Bila unduhan/build gagal, script berhenti tanpa mengubah layanan yang aktif
# kecuali paket sudah terlanjur dilepas; dalam kasus itu Dropbear distro
# dipasang kembali otomatis.
set -u
[[ "${EUID}" -eq 0 ]] || { echo "Jalankan sebagai root."; exit 1; }
APT_ARGS=(-y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confnew")

echo "==> Menghentikan Dropbear lama"
systemctl stop dropbear >/dev/null 2>&1 || true
/etc/init.d/dropbear stop >/dev/null 2>&1 || true
apt-get remove "${APT_ARGS[@]}" dropbear dropbear-bin dropbear-run >/dev/null 2>&1 || true

if ! command -v gcc >/dev/null 2>&1 || ! command -v make >/dev/null 2>&1; then
    echo "==> Memasang build-essential"
    apt-get install "${APT_ARGS[@]}" build-essential bzip2 >/dev/null 2>&1 || true
fi

echo "==> Mengunduh & compile Dropbear v2019.78"
ENHANCED=0
tmp_db="$(mktemp -d /tmp/dropbear_build.XXXXXX)"
if curl -fsSL "https://matt.ucc.asn.au/dropbear/releases/dropbear-2019.78.tar.bz2" -o "$tmp_db/dropbear.tar.bz2" \
   || wget -qO "$tmp_db/dropbear.tar.bz2" "https://matt.ucc.asn.au/dropbear/releases/dropbear-2019.78.tar.bz2"; then
    if tar -xjf "$tmp_db/dropbear.tar.bz2" -C "$tmp_db" >/dev/null 2>&1 \
       && (cd "$tmp_db/dropbear-2019.78" \
           && ./configure --prefix=/usr --sysconfdir=/etc/dropbear --disable-zlib >/dev/null 2>&1 \
           && make PROGRAMS="dropbear dbclient dropbearkey dropbearconvert scp" -j"$(nproc 2>/dev/null || echo 1)" >/dev/null 2>&1 \
           && make PROGRAMS="dropbear dbclient dropbearkey dropbearconvert scp" install >/dev/null 2>&1); then
        ENHANCED=1
    fi
fi
rm -rf "$tmp_db"

if [[ "$ENHANCED" != "1" ]]; then
    echo "!! Build gagal, memasang kembali Dropbear paket distro."
    apt-get install "${APT_ARGS[@]}" dropbear >/dev/null 2>&1
    /etc/init.d/dropbear restart || systemctl restart dropbear || true
    echo "Selesai (mode distro, Enhanced tidak aktif)."
    exit 0
fi

echo "==> Menyiapkan host key, unit systemd, dan wrapper init.d"
mkdir -p /etc/dropbear
[[ -f /etc/dropbear/dropbear_rsa_host_key ]] || dropbearkey -t rsa -f /etc/dropbear/dropbear_rsa_host_key >/dev/null 2>&1 || true
[[ -f /etc/dropbear/dropbear_ecdsa_host_key ]] || dropbearkey -t ecdsa -f /etc/dropbear/dropbear_ecdsa_host_key >/dev/null 2>&1 || true

cat > /etc/systemd/system/dropbear.service <<'DBSVCEOF'
[Unit]
Description=Dropbear Lightweight SSH Server (Enhanced Support v2019.78)
After=network.target

[Service]
Type=simple
ExecStart=/usr/sbin/dropbear -F -E -p 143 -p 109 -W 65536 -b /etc/issue.net
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
DBSVCEOF

cat > /etc/init.d/dropbear <<'DBINITEOF'
#!/bin/sh
### BEGIN INIT INFO
# Provides:          dropbear
# Required-Start:    $network $syslog
# Required-Stop:     $network $syslog
# Default-Start:     2 3 4 5
# Default-Stop:      0 1 6
# Short-Description: Dropbear SSH server (Enhanced, systemd wrapper)
### END INIT INFO
case "$1" in
  start)   systemctl start dropbear ;;
  stop)    systemctl stop dropbear ;;
  restart) systemctl restart dropbear ;;
  status)  systemctl status dropbear --no-pager ;;
  *) echo "Usage: $0 {start|stop|restart|status}"; exit 1 ;;
esac
DBINITEOF
chmod +x /etc/init.d/dropbear

systemctl daemon-reload
systemctl enable dropbear >/dev/null 2>&1 || true
systemctl restart dropbear

if systemctl is-active --quiet dropbear; then
    echo "==> SELESAI: Dropbear Enhanced (v2019.78) aktif di port 143 & 109."
    dropbear -V 2>&1 | head -n1 || true
else
    echo "!! Dropbear tidak aktif setelah restart, cek: systemctl status dropbear"
    exit 1
fi
