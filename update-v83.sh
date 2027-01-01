#!/usr/bin/env bash
# update-v83.sh -- SlowDNS 1FTunnel backend terpisah.
# NS 1FTunnel + NS Xray -> slowdns-1ft :5301 (app-lock aktif).
# NS HC -> dnstt merged :5300 -> relay HC :15353 (tetap).
# NS NSDNS -> :15354 (tetap). Kunci/pubkey /etc/slowdns tidak berubah.
set -Eeuo pipefail

[[ "${EUID}" -eq 0 ]] || { echo "Jalankan sebagai root." >&2; exit 1; }
BASE="${NS_PANEL_BASE:-https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAGE="$(mktemp -d /tmp/ns-update-v83.XXXXXX)"
trap 'rm -rf -- "$STAGE"' EXIT
mkdir -p "$STAGE/slowdns-merged" "$STAGE/media" "$STAGE/menu"

fetch() { # $1=path repo
    if [[ -s "$SCRIPT_DIR/$1" ]]; then
        mkdir -p "$STAGE/$(dirname "$1")"
        cp -a "$SCRIPT_DIR/$1" "$STAGE/$1"
    else
        mkdir -p "$STAGE/$(dirname "$1")"
        curl -fsSL --retry 3 --connect-timeout 15 "${BASE}$1" -o "$STAGE/$1"
    fi
    [[ -s "$STAGE/$1" ]] || { echo "Payload kosong: $1" >&2; exit 1; }
}

for f in \
  slowdns-merged/install-slowdns-merged \
  slowdns-merged/ns-slowdns-rules-apply \
  slowdns-merged/cf-lib.sh \
  slowdns-merged/slowdns.service \
  slowdns-merged/slowdns-1ft.service \
  slowdns-merged/slowdns-hc.service \
  slowdns-merged/slowdns-rules.service \
  slowdns-merged/dnstt-server-linux-amd64 \
  slowdns-merged/dnstt-server-linux-arm64 \
  slowdns-merged/slowdns-1ft-linux-amd64 \
  slowdns-merged/slowdns-1ft-linux-arm64 \
  slowdns-merged/slowdns-hc \
  slowdns-merged/SHA256SUMS \
  slowdns-merged/BINARIES-README.txt \
  media/ns-dns-demux-linux-amd64 \
  media/ns-dns-demux-linux-arm64 \
  media/ns-dns-demux.service \
  media/ns-dns-demux.go \
  media/ns-slowdns-probe \
  menu/m-slowdns \
  menu/update-script; do
    fetch "$f"
done

bash -n "$STAGE/slowdns-merged/install-slowdns-merged"
bash -n "$STAGE/slowdns-merged/ns-slowdns-rules-apply"
bash -n "$STAGE/menu/m-slowdns"
bash -n "$STAGE/menu/update-script"
python3 -m py_compile "$STAGE/media/ns-slowdns-probe"
(cd "$STAGE/slowdns-merged" && sha256sum -c SHA256SUMS)

BACKUP="/root/ns-update-v83-backup-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP"
for f in /usr/local/bin/dnstt-slowdns /usr/local/bin/slowdns-1ft \
         /usr/local/bin/slowdns-hc /usr/local/sbin/ns-dns-demux \
         /usr/local/sbin/ns-slowdns-setup /usr/local/sbin/m-slowdns \
         /etc/systemd/system/slowdns.service \
         /etc/systemd/system/slowdns-1ft.service \
         /etc/systemd/system/slowdns-hc.service \
         /etc/systemd/system/ns-dns-demux.service; do
    [[ -e "$f" ]] && cp -a "$f" "$BACKUP/" || true
done
echo "Backup: $BACKUP"

LIB=/usr/local/lib/ns-tunneling/slowdns-merged
MEDIA=/usr/local/lib/ns-tunneling/media
install -d -o root -g root -m 0755 "$LIB" "$MEDIA"
for f in "$STAGE"/slowdns-merged/*; do
    install -o root -g root -m 0755 "$f" "$LIB/$(basename "$f")"
done
chmod 0644 "$LIB"/*.service "$LIB/SHA256SUMS" "$LIB/BINARIES-README.txt" "$LIB/cf-lib.sh"
install -o root -g root -m 0750 "$LIB/install-slowdns-merged" /usr/local/sbin/ns-slowdns-setup
install -o root -g root -m 0755 "$LIB/ns-slowdns-rules-apply" /usr/local/sbin/ns-slowdns-rules-apply

for f in ns-dns-demux-linux-amd64 ns-dns-demux-linux-arm64 ns-dns-demux.go ns-slowdns-probe; do
    install -o root -g root -m 0755 "$STAGE/media/$f" "$MEDIA/$f"
done
install -o root -g root -m 0644 "$STAGE/media/ns-dns-demux.service" "$MEDIA/ns-dns-demux.service"
install -o root -g root -m 0755 "$STAGE/media/ns-slowdns-probe" /usr/local/sbin/ns-slowdns-probe
case "$(uname -m)" in
    x86_64|amd64) DEMUX=ns-dns-demux-linux-amd64 ;;
    aarch64|arm64) DEMUX=ns-dns-demux-linux-arm64 ;;
    *) echo "Arsitektur tidak didukung: $(uname -m)" >&2; exit 1 ;;
esac
install -o root -g root -m 0755 "$STAGE/media/$DEMUX" /usr/local/sbin/ns-dns-demux
install -o root -g root -m 0644 "$STAGE/media/ns-dns-demux.service" /etc/systemd/system/ns-dns-demux.service
install -o root -g root -m 0755 "$STAGE/menu/m-slowdns" /usr/local/sbin/m-slowdns
install -o root -g root -m 0755 "$STAGE/menu/update-script" /usr/local/sbin/update-script

systemctl daemon-reload
systemctl enable ns-dns-demux.service >/dev/null 2>&1 || true
systemctl restart ns-dns-demux.service

if [[ -s /etc/slowdns/nsdomain && -s /etc/slowdns/hc-domain && -s /etc/slowdns/xray-domain ]]; then
    /usr/local/sbin/ns-slowdns-setup install
else
    echo "Domain SlowDNS belum lengkap; payload v83 terpasang, konfigurasi lewat menu [05] opsi 10."
fi

for svc in slowdns slowdns-1ft slowdns-hc slowdns-mux ns-dns-demux; do
    if systemctl is-active --quiet "$svc"; then
        echo "SLOWDNS_V83_SERVICE_${svc//-/_}=active"
    else
        echo "SLOWDNS_V83_SERVICE_${svc//-/_}=inactive"
    fi
done
ss -H -uln | grep -E ':(53|5300|5301|5353|15353|15354)[[:space:]]' || true
if [[ -x /usr/local/sbin/ns-slowdns-probe ]]; then
    /usr/local/sbin/ns-slowdns-probe
fi
echo "[SUKSES] Update v83 selesai: 1FTunnel :5301 terpisah, HC :5300, NSDNS :15354."
