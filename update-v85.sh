#!/usr/bin/env bash
# update-v85.sh -- SlowDNS Dark VPN Only backend terpisah.
#   slowdns-dark :5302 (domain nsinject /etc/nsdns/nsdomain, kunci
#   /etc/slowdns/server.key, MTU 1232, upstream Dropbear 127.0.0.1:109
#   bila listen selain itu mux 127.0.0.1:10053, app-lock dark).
#   Engine default legacy: suffix nsinject/NSDNS tetap -> NSDNS
#   :15354. HC tetap :5300, 1FTunnel/Xray tetap :5301.
# Update ini TIDAK switch engine otomatis. Sesudah DARK_OK=1,
# switch eksplisit: menu SlowDNS opsi 22 pilih dark1f, atau
#   ns-slowdns-setup engine dark1f
# Rollback: ns-slowdns-setup engine legacy
#
# Jalur utama tetap menu panel **Update Script**. Script ini hanya
# bootstrap ke menu/update-script yang sama (satu jalur verifikasi:
# hash binary, listener :5302, app-lock dark, demux, HC, 1FT,
# NSDNS :15354, UDPGW 7100/7200/7300, output DARK_OK/UDPGW_OK/dll),
# supaya logika update tidak bercabang dua.
set -Eeuo pipefail

[[ "${EUID}" -eq 0 ]] || { echo "Jalankan sebagai root." >&2; exit 1; }
BASE="${NS_PANEL_BASE:-https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/}"
[[ "$BASE" == */ ]] || BASE="$BASE/"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || echo "")"

STAGE="$(mktemp -d /tmp/ns-update-v85.XXXXXX)"
trap 'rm -rf -- "$STAGE"' EXIT

# Checkout repo lokal: pakai file lokal apa adanya (file://), bukan
# versi GitHub yang mungkin belum ter-push. Selain itu unduh dari BASE.
if [[ -n "$SCRIPT_DIR" && -s "$SCRIPT_DIR/menu/update-script" \
      && -s "$SCRIPT_DIR/slowdns-merged/SHA256SUMS" ]]; then
    cp -a "$SCRIPT_DIR/menu/update-script" "$STAGE/update-script"
    export NS_UPDATE_BASE="file://$SCRIPT_DIR/"
    echo "Sumber update v85: repo lokal $SCRIPT_DIR"
else
    curl -fsSL --retry 3 --connect-timeout 15 "${BASE}menu/update-script" \
        -o "$STAGE/update-script"
    export NS_UPDATE_BASE="$BASE"
    echo "Sumber update v85: $BASE"
fi
[[ -s "$STAGE/update-script" ]] || { echo "Payload update-script kosong." >&2; exit 1; }
bash -n "$STAGE/update-script"
chmod 0755 "$STAGE/update-script"

set +e
bash "$STAGE/update-script" --yes
RC=$?
set -e

ENGINE_NOW="legacy"
[[ "$(head -n1 /etc/slowdns/engine 2>/dev/null | tr -d '[:space:]')" == "dark1f" ]] && ENGINE_NOW="dark1f"
echo "ENGINE=$ENGINE_NOW"
if [[ "$RC" -eq 0 ]]; then
    echo "[SUKSES] Update v85 selesai (engine tidak di-switch otomatis)."
    if [[ "$ENGINE_NOW" == "dark1f" ]]; then
        echo "Dark VPN Only routing aktif (:5302). Rollback: ns-slowdns-setup engine legacy"
    else
        echo "Engine legacy: NSDNS :15354 tetap routing."
        echo "Switch eksplisit: menu SlowDNS opsi 22 pilih dark1f, atau ns-slowdns-setup engine dark1f"
    fi
else
    echo "[GAGAL] Update v85 exit=$RC; lihat output DARK_OK/ONEFT_OK/HC_OK/DEMUX_OK/NSDNS_OK/UDPGW_OK di atas." >&2
fi
exit "$RC"
