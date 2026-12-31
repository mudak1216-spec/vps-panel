#!/usr/bin/env bash
# NS TUNNELING VIP — aktifkan API JSON pembuatan akun (POST /api/v1/accounts)
# untuk aplikasi Tunneling SSH Xray v1.1.0.
#
# Cara pakai (di VPS, sebagai root):
#   cd <direktori panel vip>   # direktori yang berisi update-portal-api.sh
#   bash update-portal-api.sh
#
# Yang dilakukan script ini (IDEMPOTENT — aman dijalankan ulang):
#   1. Salin web-portal/app.py BARU (di samping script ini) ke
#      /usr/local/lib/ns-tunneling-portal/app.py (backup dulu).
#   2. Tambah field "api_key" ke /etc/ns-tunneling/portal.json HANYA bila
#      belum ada — field lain TIDAK disentuh (tidak seperti install_web_portal
#      yang meregenerasi portal.json utuh). Kunci disimpan juga di
#      /etc/ns-tunneling/portal-api-key.txt (0600) dan DICETAK SEKALI.
#   3. Tambah "location = /api/v1/accounts" ke /etc/nginx/conf.d/xray.conf
#      (bila belum ada) supaya https://<domain>/api/v1/accounts sampai ke
#      portal — "location = /" nginx hanya cocok untuk path "/" persis,
#      jadi tanpa blok ini API tidak akan terjangkau dari luar.
#   4. Restart portal + reload nginx, lalu verifikasi endpoint hidup
#      (401 tanpa kunci, 400 dengan kunci + body yang gagal validasi —
#      tanpa membuat akun).
#
# Script ini TIDAK menjalankan setup.sh, TIDAK menghapus/mengubah akun
# atau config Xray/SSH yang sudah ada, dan TIDAK membuka port baru.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORTAL_DIR="/usr/local/lib/ns-tunneling-portal"
PORTAL_APP="$PORTAL_DIR/app.py"
HELPER="/usr/local/sbin/ns-tunneling-create-user"
UPDATE_AUTH="/usr/local/sbin/ns-tunneling-portal-update-auth"
SERVICE_FILE="/etc/systemd/system/ns-tunneling-portal.service"
SUDOERS_FILE="/etc/sudoers.d/ns-tunneling-portal"
CONFIG="/etc/ns-tunneling/portal.json"
KEY_FILE="/etc/ns-tunneling/portal-api-key.txt"
NGINX_CONF="/etc/nginx/conf.d/xray.conf"
SRC_APP="$SCRIPT_DIR/web-portal/app.py"
DATE="$(date +%Y%m%d-%H%M%S)"

say()  { printf '%s\n' "$*"; }
warn() { printf 'PERINGATAN: %s\n' "$*" >&2; }
die()  { printf 'GAGAL: %s\n' "$*" >&2; exit 1; }

[[ "${EUID}" -eq 0 ]] || die "jalankan sebagai root (sudo bash update-portal-api.sh)."
[[ -f "$SRC_APP" ]] || die "app.py baru tidak ditemukan di $SRC_APP — jalankan script ini dari direktori panel vip."
command -v python3 >/dev/null 2>&1 || die "python3 tidak ditemukan."
command -v systemctl >/dev/null 2>&1 || die "systemctl tidak ditemukan."

# ---------------------------------------------------------------- portal
# Bila portal belum terinstal sama sekali, pasang file portal minimal dari
# sumber di samping script — tanpa setup.sh penuh dan tanpa menyentuh akun.
if [[ ! -f "$PORTAL_APP" ]]; then
    say "Portal belum terinstal di $PORTAL_DIR — memasang file portal minimal..."
    for f in "$SCRIPT_DIR/web-portal/create-account" "$SCRIPT_DIR/web-portal/update-admin" \
             "$SCRIPT_DIR/web-portal/ns-tunneling-portal.service"; do
        [[ -f "$f" ]] || die "file sumber $f tidak ada; instalasi penuh diperlukan — jalankan setup.sh (menu install_web_portal) dulu, lalu ulangi script ini."
    done
    install -d -o root -g root -m 0755 "$PORTAL_DIR"
    install -o root -g root -m 0755 "$SRC_APP" "$PORTAL_APP"
    install -o root -g root -m 0750 "$SCRIPT_DIR/web-portal/create-account" "$HELPER"
    install -o root -g root -m 0750 "$SCRIPT_DIR/web-portal/update-admin" "$UPDATE_AUTH"
    install -o root -g root -m 0644 "$SCRIPT_DIR/web-portal/ns-tunneling-portal.service" "$SERVICE_FILE"
    say "File portal minimal terpasang."
fi

# Helper + sudoers: pasang bila hilang (dari sumber di samping script).
if [[ ! -x "$HELPER" ]]; then
    [[ -f "$SCRIPT_DIR/web-portal/create-account" ]] || die "helper $HELPER hilang dan sumbernya tidak ada — jalankan setup.sh dulu."
    install -o root -g root -m 0750 "$SCRIPT_DIR/web-portal/create-account" "$HELPER"
    say "Helper ns-tunneling-create-user dipasang."
fi
if [[ ! -f "$SUDOERS_FILE" ]]; then
    cat > "$SUDOERS_FILE" <<'EOF'
www-data ALL=(root) NOPASSWD: /usr/local/sbin/ns-tunneling-create-user, /usr/local/sbin/ns-tunneling-portal-update-auth
EOF
    chmod 0440 "$SUDOERS_FILE"
    if command -v visudo >/dev/null 2>&1 && ! visudo -cf "$SUDOERS_FILE" >/dev/null 2>&1; then
        rm -f "$SUDOERS_FILE"
        die "sudoers portal tidak valid; pembuatan akun via API tidak akan jalan."
    fi
    say "Sudoers portal dipasang."
fi

# portal.json HARUS sudah ada (berisi kredensial login admin). Membuatnya
# dari nol berarti membuat password admin baru — itu tugas install_web_portal,
# bukan script update ini.
[[ -f "$CONFIG" ]] || die "portal.json tidak ada di $CONFIG — portal belum pernah diinstal. Jalankan setup.sh (install_web_portal) dulu, lalu ulangi script ini."
python3 -m json.tool "$CONFIG" >/dev/null 2>&1 || die "portal.json rusak (bukan JSON valid) — perbaiki dulu sebelum update."

# ---------------------------------------------------------------- app.py
cp -a "$PORTAL_APP" "$PORTAL_APP.bak.$DATE"
say "Backup app.py lama: $PORTAL_APP.bak.$DATE"
install -o root -g root -m 0755 "$SRC_APP" "$PORTAL_APP"
say "app.py baru terpasang."

# ---------------------------------------------------------------- api_key
# Tambah api_key ke portal.json HANYA bila belum ada; pertahankan semua
# field + owner root:www-data + mode 0640. Kunci TIDAK dicetak bila sudah ada.
NEW_KEY=0
API_KEY="$(python3 - "$CONFIG" <<'PY'
import json, sys
path = sys.argv[1]
with open(path, encoding="utf-8") as h:
    data = json.load(h)
print(data.get("api_key") or "")
PY
)"
if [[ -z "$API_KEY" ]]; then
    API_KEY="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
    API_KEY="$API_KEY" python3 - "$CONFIG" <<'PY'
import grp, json, os, sys, tempfile
path = sys.argv[1]
key = os.environ["API_KEY"]
with open(path, encoding="utf-8") as h:
    data = json.load(h)
data["api_key"] = key
d = os.path.dirname(path)
fd, tmp = tempfile.mkstemp(prefix=".portal.json.", dir=d)
try:
    with os.fdopen(fd, "w", encoding="utf-8") as h:
        json.dump(data, h)
    os.chmod(tmp, 0o640)
    # owner root:www-data + mode 0640 seperti portal.json asal
    try:
        os.chown(tmp, 0, grp.getgrnam("www-data").gr_gid)
    except KeyError:
        os.chown(tmp, 0, 0)
    os.replace(tmp, path)
finally:
    if os.path.exists(tmp):
        os.unlink(tmp)
PY
    python3 -m json.tool "$CONFIG" >/dev/null 2>&1 || die "portal.json rusak setelah penambahan api_key — pulihkan dari backup app.py? (portal.json TIDAK di-backup script ini; cek /etc/ns-tunneling/)."
    umask 077
    printf '%s\n' "$API_KEY" > "$KEY_FILE"
    chmod 0600 "$KEY_FILE"
    NEW_KEY=1
    say "API key baru dibuat dan disimpan di $KEY_FILE (0600)."
else
    say "API key sudah ada di portal.json — dipakai yang lama (tidak dicetak ulang)."
    if [[ ! -f "$KEY_FILE" ]]; then
        umask 077
        printf '%s\n' "$API_KEY" > "$KEY_FILE"
        chmod 0600 "$KEY_FILE"
        say "Kunci yang sudah ada disalin ke $KEY_FILE (0600) untuk arsip."
    fi
fi

# ---------------------------------------------------------------- nginx
# "location = /" hanya cocok untuk path "/" persis — /api/v1/accounts akan
# jatuh ke "location /" (backend SSH-WS 10016) tanpa blok di bawah ini.
if [[ -f "$NGINX_CONF" ]]; then
    if grep -q "location = /api/v1/accounts" "$NGINX_CONF"; then
        say "Blok nginx /api/v1/accounts sudah ada — dilewati."
    else
        cp -a "$NGINX_CONF" "$NGINX_CONF.bak.$DATE"
        say "Backup nginx: $NGINX_CONF.bak.$DATE"
        python3 - "$NGINX_CONF" <<'PY'
import sys
path = sys.argv[1]
block = """    location = /api/v1/accounts {
        client_max_body_size 10k;
        proxy_http_version 1.1;
        proxy_redirect off;
        proxy_intercept_errors off;
        proxy_pass http://127.0.0.1:8188;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_set_header X-Forwarded-Proto https;
        proxy_connect_timeout 5s;
        proxy_read_timeout 35s;
        proxy_send_timeout 35s;
        proxy_buffering off;
    }
"""
with open(path, encoding="utf-8") as h:
    text = h.read()
anchor = "    location = /account {"
if anchor not in text:
    sys.exit("anchor 'location = /account {' tidak ditemukan di xray.conf — patch nginx dibatalkan.")
text = text.replace(anchor, block + anchor, 1)
with open(path, "w", encoding="utf-8") as h:
    h.write(text)
PY
        if command -v nginx >/dev/null 2>&1 && nginx -t >/dev/null 2>&1; then
            systemctl reload nginx
            say "Blok nginx /api/v1/accounts ditambah + nginx di-reload."
        else
            cp -a "$NGINX_CONF.bak.$DATE" "$NGINX_CONF"
            warn "nginx -t gagal — patch nginx dibatalkan (file dipulihkan). API tetap jalan di 127.0.0.1:8188, tapi https://<domain>/api/v1/accounts belum terjangkau sampai nginx diperbaiki."
        fi
    fi
else
    warn "$NGINX_CONF tidak ditemukan — lewati patch nginx. Pastikan https://<domain>/api/v1/accounts di-proxy ke 127.0.0.1:8188 secara manual."
fi

# ---------------------------------------------------------------- restart + verifikasi
systemctl daemon-reload
systemctl restart ns-tunneling-portal
say "Portal di-restart."

READY=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
    if curl -fsS --max-time 3 http://127.0.0.1:8188/ >/dev/null 2>&1; then READY=1; break; fi
    sleep 1
done
[[ "$READY" == "1" ]] || die "portal tidak merespons di 127.0.0.1:8188 setelah restart — cek: journalctl -u ns-tunneling-portal -n 30"

CODE_NOOKEY="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -X POST http://127.0.0.1:8188/api/v1/accounts -H 'Content-Type: application/json' -d '{"protocol":"ssh","username":"cek","days":30}' || echo 000)"
[[ "$CODE_NOOKEY" == "401" ]] || die "verifikasi gagal: POST tanpa kunci harus 401, dapat $CODE_NOOKEY."
CODE_KEY="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -X POST http://127.0.0.1:8188/api/v1/accounts -H 'Content-Type: application/json' -H "X-API-Key: $API_KEY" -d '{"protocol":"tidak-ada","username":"cek","days":30}' || echo 000)"
[[ "$CODE_KEY" == "400" ]] || die "verifikasi gagal: POST berkunci + protocol salah harus 400, dapat $CODE_KEY."
say "Verifikasi OK: tanpa kunci -> 401, berkunci + body salah -> 400 (endpoint hidup, tanpa membuat akun)."

DOMAIN="$(cat /etc/xray/domain 2>/dev/null || echo '<domain-vps>')"
say ""
say "SELESAI — API pembuatan akun aktif."
say "API URL : https://$DOMAIN/api/v1/accounts"
if [[ "$NEW_KEY" == "1" ]]; then
    say "API Key : $API_KEY"
    say "(Kunci ini HANYA dicetak sekali di sini; salin ke form server di aplikasi Tunneling SSH Xray. Arsip: $KEY_FILE)"
else
    say "API Key : (sudah ada — lihat $KEY_FILE di VPS)"
fi
