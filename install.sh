#!/usr/bin/env bash
# Bootstrap installer Dark VPN / VPS Panel
# Pemakaian: bash <(curl -Ls https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/install.sh)
set -euo pipefail

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
    echo "Script ini harus dijalankan sebagai root. Gunakan: sudo -i lalu ulangi perintah install." >&2
    exit 1
fi

SETUP_URL="https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/setup.sh"
SETUP_FILE="/root/setup.sh"

echo "Mengunduh installer dari GitHub..."
curl -fsSL "$SETUP_URL" -o "$SETUP_FILE"
chmod +x "$SETUP_FILE"

if [[ -r /dev/tty ]] && (exec 3</dev/tty) 2>/dev/null; then
    exec bash "$SETUP_FILE" </dev/tty
else
    exec bash "$SETUP_FILE"
fi
