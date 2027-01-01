#!/usr/bin/env bash
# update-v84.sh -- ganti binary slowdns-1ft saja.
# App-lock :5301 kini menerima Noise_KK Dark VPN + 1FTunnel.
# Kunci/pubkey, MTU 1232, routing suffix, DNAT demux tidak berubah.
# HC :5300 dan NSDNS :15354 tidak disentuh. Butuh baseline v83.
set -Eeuo pipefail

[[ "${EUID}" -eq 0 ]] || { echo "Jalankan sebagai root." >&2; exit 1; }
BASE="${NS_PANEL_BASE:-https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB=/usr/local/lib/ns-tunneling/slowdns-merged

# Guard baseline v83: tanpa service/routing v83, v84 tidak kumulatif.
if [[ ! -f /etc/systemd/system/slowdns-1ft.service || ! -d "$LIB" \
      || ! -s /etc/slowdns/nsdomain || ! -s /etc/slowdns/hc-domain \
      || ! -s /etc/slowdns/xray-domain ]]; then
    echo "Baseline v83 belum terpasang. Jalankan update-v83.sh dulu." >&2
    exit 1
fi

case "$(uname -m)" in
    x86_64|amd64) ARCH=amd64 ;;
    aarch64|arm64) ARCH=arm64 ;;
    *) echo "Arsitektur tidak didukung: $(uname -m)" >&2; exit 1 ;;
esac

STAGE="$(mktemp -d /tmp/ns-update-v84.XXXXXX)"
trap 'rm -rf -- "$STAGE"' EXIT
mkdir -p "$STAGE/slowdns-merged"

fetch() { # $1=path repo
    if [[ -s "$SCRIPT_DIR/$1" ]]; then
        cp -a "$SCRIPT_DIR/$1" "$STAGE/$1"
    else
        curl -fsSL --retry 3 --connect-timeout 15 "${BASE}$1" -o "$STAGE/$1"
    fi
    [[ -s "$STAGE/$1" ]] || { echo "Payload kosong: $1" >&2; exit 1; }
}

mkdir -p "$STAGE/media"
for f in \
  slowdns-merged/slowdns-1ft-linux-amd64 \
  slowdns-merged/slowdns-1ft-linux-arm64 \
  slowdns-merged/SHA256SUMS \
  slowdns-merged/BINARIES-README.txt \
  media/ns-udpgw \
  media/udp-mini-1.service \
  media/udp-mini-2.service \
  media/udp-mini-3.service; do
    fetch "$f"
done
python3 -m py_compile "$STAGE/media/ns-udpgw" || { echo "ns-udpgw tidak valid." >&2; exit 1; }

# Verifikasi di staging sebelum menyentuh instalasi: dua baris
# hash slowdns-1ft wajib OK (binary lain tidak ikut diunduh).
CHECK="$(cd "$STAGE/slowdns-merged" && sha256sum -c --ignore-missing SHA256SUMS)"
echo "$CHECK"
grep -q '^slowdns-1ft-linux-amd64: OK$' <<<"$CHECK" || { echo "Hash amd64 gagal." >&2; exit 1; }
grep -q '^slowdns-1ft-linux-arm64: OK$' <<<"$CHECK" || { echo "Hash arm64 gagal." >&2; exit 1; }

# Smoke test binary arsitektur lokal di staging.
chmod 0755 "$STAGE/slowdns-merged/slowdns-1ft-linux-$ARCH"
"$STAGE/slowdns-merged/slowdns-1ft-linux-$ARCH" -gen-key \
    -privkey-file "$STAGE/smoke.key" -pubkey-file "$STAGE/smoke.pub" >/dev/null
[[ -s "$STAGE/smoke.pub" ]] || { echo "Smoke test -gen-key gagal." >&2; exit 1; }
rm -f "$STAGE/smoke.key" "$STAGE/smoke.pub"

BACKUP="/root/ns-update-v84-backup-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP"
for f in /usr/local/bin/slowdns-1ft /usr/local/bin/ns-udpgw \
         "$LIB/slowdns-1ft-linux-amd64" \
         "$LIB/slowdns-1ft-linux-arm64" \
         "$LIB/SHA256SUMS" "$LIB/BINARIES-README.txt" \
         /etc/systemd/system/udp-mini-1.service \
         /etc/systemd/system/udp-mini-2.service \
         /etc/systemd/system/udp-mini-3.service; do
    [[ -e "$f" ]] && cp -a "$f" "$BACKUP/" || true
done
echo "Backup: $BACKUP"

rollback() {
    echo "Rollback binary slowdns-1ft dari $BACKUP" >&2
    [[ -e "$BACKUP/slowdns-1ft" ]] && \
        install -o root -g root -m 0755 "$BACKUP/slowdns-1ft" /usr/local/bin/slowdns-1ft
    for f in slowdns-1ft-linux-amd64 slowdns-1ft-linux-arm64; do
        [[ -e "$BACKUP/$f" ]] && \
            install -o root -g root -m 0755 "$BACKUP/$f" "$LIB/$f"
    done
    [[ -e "$BACKUP/SHA256SUMS" ]] && \
        install -o root -g root -m 0644 "$BACKUP/SHA256SUMS" "$LIB/SHA256SUMS"
    [[ -e "$BACKUP/BINARIES-README.txt" ]] && \
        install -o root -g root -m 0644 "$BACKUP/BINARIES-README.txt" "$LIB/BINARIES-README.txt"
    systemctl restart slowdns-1ft || true
}

install -o root -g root -m 0755 "$STAGE/slowdns-merged/slowdns-1ft-linux-amd64" "$LIB/slowdns-1ft-linux-amd64"
install -o root -g root -m 0755 "$STAGE/slowdns-merged/slowdns-1ft-linux-arm64" "$LIB/slowdns-1ft-linux-arm64"
install -o root -g root -m 0644 "$STAGE/slowdns-merged/SHA256SUMS" "$LIB/SHA256SUMS"
install -o root -g root -m 0644 "$STAGE/slowdns-merged/BINARIES-README.txt" "$LIB/BINARIES-README.txt"
install -o root -g root -m 0755 "$STAGE/slowdns-merged/slowdns-1ft-linux-$ARCH" /usr/local/bin/slowdns-1ft

systemctl restart slowdns-1ft
LISTEN=0
for _ in $(seq 1 25); do
    if ss -H -uln | grep -qE ':5301[[:space:]]'; then LISTEN=1; break; fi
    sleep 0.2
done
if [[ "$LISTEN" -ne 1 ]] || ! systemctl is-active --quiet slowdns-1ft; then
    echo "slowdns-1ft tidak listen :5301 sesudah update." >&2
    rollback
    exit 1
fi

# UDPGW: log Dark VPN 2027-01-01 menunjukkan 7300/7200/7100 tidak
# tersedia. Panel mengatur ns-udpgw lewat udp-mini-1/2/3, tetapi
# update lama hanya me-restart bila sudah aktif, jadi service yang
# mati/hilang tidak pernah hidup lagi. Pastikan terpasang+aktif di
# sini; kegagalan UDPGW dilaporkan jelas tanpa menggagalkan v84.
UDPGW_OK=1
install -o root -g root -m 0755 "$STAGE/media/ns-udpgw" /usr/local/bin/ns-udpgw || UDPGW_OK=0
for n in 1 2 3; do
    case $n in 1) uport=7100;; 2) uport=7200;; 3) uport=7300;; esac
    install -o root -g root -m 0644 "$STAGE/media/udp-mini-$n.service" \
        "/etc/systemd/system/udp-mini-$n.service" || UDPGW_OK=0
    sed -i "s|^ExecStart=.*|ExecStart=/usr/bin/python3 /usr/local/bin/ns-udpgw ${uport}|" \
        "/etc/systemd/system/udp-mini-$n.service" || UDPGW_OK=0
done
systemctl daemon-reload || UDPGW_OK=0
for n in 1 2 3; do
    systemctl enable "udp-mini-$n" >/dev/null 2>&1 || UDPGW_OK=0
    systemctl restart "udp-mini-$n" || UDPGW_OK=0
done
for uport in 7100 7200 7300; do
    ULISTEN=0
    for _ in $(seq 1 25); do
        if ss -H -tln | grep -qE "127\.0\.0\.1:${uport}[[:space:]]"; then ULISTEN=1; break; fi
        sleep 0.2
    done
    [[ "$ULISTEN" -eq 1 ]] || UDPGW_OK=0
done
if [[ "$UDPGW_OK" -eq 1 ]]; then
    echo "UDPGW_OK=1 (ns-udpgw listen 127.0.0.1:7100/7200/7300)"
else
    echo "PERINGATAN: UDPGW belum terverifikasi; cek journalctl -u udp-mini-1 -u udp-mini-2 -u udp-mini-3" >&2
fi

if [[ -x /usr/local/sbin/ns-slowdns-probe ]]; then
    /usr/local/sbin/ns-slowdns-probe || \
        echo "PERINGATAN: probe gagal (resolver publik?); service tetap jalan, cek manual." >&2
fi
echo "SLOWDNS_V84_BINARY_SHA256=$(sha256sum /usr/local/bin/slowdns-1ft | awk '{print $1}')"
echo "[SUKSES] Update v84 selesai: app-lock :5301 menerima Dark VPN + 1FTunnel."
