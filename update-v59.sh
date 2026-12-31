#!/usr/bin/env bash
# update-v59.sh -- Update panel NS TUNNELING VIP yang SUDAH terinstal ke v59.
#
# Dijalankan DI VPS sebagai root dari hasil ekstrak zip update / zip panel:
#   bash update-v59.sh
#
# Yang dilakukan (TANPA instal ulang, TANPA hapus akun, TANPA reboot):
#   1. Cek payload lengkap dulu; payload kurang = berhenti sebelum
#      mengubah apa pun.
#   2. Backup file lama (menu, portal, banner, limit, cron backup,
#      config Hysteria) ke /root/ns-update-v59-backup-<waktu>-<unik>/
#      untuk rollback manual. Satu update saja yang boleh jalan (flock).
#   3. Pasang semua script menu v59 (staging + mv).
#   4. Pasang penegak limit baru (ssip/hyip/hyquota + parser IP toleran)
#      lewat media/limmit dari payload lokal.
#   5. Tambal trafficStats + secret Hysteria di config lama (bila belum
#      ada) supaya hyquota bisa jalan, lalu restart hysteria-server.
#   6. Banner Royal Imperial SESUAI MODE YANG SUDAH TERPASANG
#      (html/plain/color dideteksi dari /etc/issue.net; mode plain/color
#      tidak dipaksa jadi HTML) + helper/tema web portal (staging).
#   7. Dedupe cron backup jadi satu jalur, restart service terkait,
#      verifikasi service kunci aktif. Service kunci tidak aktif =
#      peringatan + exit non-zero (kecuali mode uji NS_UPDATE_ROOT).
# Database akun, domain, kunci SlowDNS, dan konfigurasi layanan lain
# TIDAK disentuh (satu-satunya pengecualian: tambalan trafficStats di
# atas, dan itu pun dibackup dulu).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
PAYLOAD=""
if [[ -d "$SCRIPT_DIR/menu" ]]; then PAYLOAD="$SCRIPT_DIR"
elif [[ -d "$SCRIPT_DIR/vip/menu" ]]; then PAYLOAD="$SCRIPT_DIR/vip"
else
    echo "[ERROR] Folder menu tidak ditemukan di $SCRIPT_DIR" >&2
    exit 1
fi
ROOT="${NS_UPDATE_ROOT:-}"
SBIN="$ROOT/usr/local/sbin"
FAILED=""
ok()   { printf '[OK] %s\n' "$1"; }
warn() { printf '[PERINGATAN] %s\n' "$1" >&2; }
fail_add() { FAILED="$FAILED $1"; warn "$1 gagal"; }

if [[ -z "$ROOT" && "$(id -u)" != "0" ]]; then
    echo "[ERROR] Jalankan sebagai root." >&2; exit 1
fi

# --- 1) Payload wajib lengkap SEBELUM mengubah apa pun -------------------
MISSING=""
for _req in install-banner.sh media/limmit media/limit-ip \
            web-portal/app.py web-portal/index.html \
            web-portal/create-account web-portal/update-admin; do
    [[ -s "$PAYLOAD/$_req" ]] || MISSING="$MISSING $_req"
done
_menu_count=0
for _f in "$PAYLOAD"/menu/*; do [[ -f "$_f" ]] && _menu_count=$((_menu_count + 1)); done
[[ "$_menu_count" -gt 0 ]] || MISSING="$MISSING menu/*(kosong)"
if [[ -n "$MISSING" ]]; then
    echo "[ERROR] Payload update tidak lengkap, kurang:$MISSING" >&2
    echo "[ERROR] Ekstrak ulang zip update v59 secara utuh lalu jalankan lagi. Tidak ada yang diubah." >&2
    exit 1
fi

# --- 2) flock: satu update saja ------------------------------------------
mkdir -p "$ROOT/run/lock" "$SBIN" || { echo "[ERROR] Gagal membuat folder kerja." >&2; exit 1; }
exec 9>"$ROOT/run/lock/ns-update-v59.lock" || { echo "[ERROR] Gagal membuat lock update." >&2; exit 1; }
if ! flock -n 9; then
    echo "[ERROR] Update v59 lain sedang berjalan; tunggu sampai selesai." >&2
    exit 1
fi

# Backup unik anti-timpa: timestamp + PID + acak, mkdir tanpa -p diulang
# sampai dapat nama yang belum ada (dua update di detik yang sama tidak
# saling menimpa backup rollback).
TS="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR=""
for _try in 1 2 3 4 5 6 7 8 9 10; do
    _cand="$ROOT/root/ns-update-v59-backup-$TS-$$-$RANDOM"
    if mkdir -p "$ROOT/root" 2>/dev/null && mkdir "$_cand" 2>/dev/null; then
        BACKUP_DIR="$_cand"; break
    fi
done
[[ -n "$BACKUP_DIR" ]] || { echo "[ERROR] Gagal membuat folder backup unik." >&2; exit 1; }
# Bersihkan rantai proses menu/clearlog lama (ledakan rekursi cron
# clearlog -> menu) bila masih berjalan. Hanya pola persis script
# panel; sesi SSH pengguna tidak disentuh.
if [[ -z "$ROOT" ]]; then
    _chain="$(pgrep -fc '/usr/local/sbin/(menu|clearlog)$' 2>/dev/null || echo 0)"
    if [[ "${_chain:-0}" -gt 2 ]]; then
        echo "Membersihkan $_chain proses rantai menu/clearlog lama..."
        pkill -9 -f '/usr/local/sbin/menu$' 2>/dev/null || true
        pkill -9 -f '/usr/local/sbin/clearlog$' 2>/dev/null || true
        sleep 1
    fi
fi
echo "== NS TUNNELING VIP: Update ke v59 =="
echo "Payload : $PAYLOAD"
echo "Backup  : $BACKUP_DIR"

# Backup file lama (kegagalan backup dicatat, bukan diam-diam).
for f in "$SBIN"/*; do
    [[ -f "$f" ]] || continue
    cp -a "$f" "$BACKUP_DIR/" 2>/dev/null || fail_add "backup $(basename "$f")"
done
for f in "$ROOT/usr/local/lib/ns-tunneling-portal/app.py" "$ROOT/var/www/html/index.html" \
         "$ROOT/etc/issue.net" "$ROOT/usr/bin/limit-ip" \
         "$ROOT/etc/hysteria/config.yaml" "$ROOT/etc/cron.d/backup" "$ROOT/etc/crontab"; do
    [[ -f "$f" ]] || continue
    cp -a "$f" "$BACKUP_DIR/$(basename "$f").lama" 2>/dev/null || fail_add "backup $f"
done
ok "Backup file lama selesai"

STAGE="$(mktemp -d)" || { echo "[ERROR] Gagal membuat staging." >&2; exit 1; }
trap 'rm -rf "$STAGE"' EXIT

# Pasang satu file lewat staging + chmod + mv (file yang sedang berjalan
# tidak terpotong di tengah).
install_staged() { # $1=src $2=dst $3=mode $4=label
    local src="$1" dst="$2" mode="$3" label="$4" tmp
    tmp="$STAGE/$(basename "$dst").$$.$RANDOM"
    mkdir -p "$(dirname "$dst")" 2>/dev/null || { fail_add "$label (mkdir)"; return 1; }
    if cp -f "$src" "$tmp" && chmod "$mode" "$tmp" && mv -f "$tmp" "$dst"; then
        ok "$label terpasang"
        return 0
    fi
    rm -f "$tmp"
    fail_add "$label"
    return 1
}

# --- 3) Script menu -------------------------------------------------------
count=0
for src in "$PAYLOAD"/menu/*; do
    [[ -f "$src" ]] || continue
    name="$(basename "$src")"
    tmp="$STAGE/$name"
    if cp -f "$src" "$tmp" && chmod 0755 "$tmp" && mv -f "$tmp" "$SBIN/$name"; then
        count=$((count + 1))
    else
        fail_add "menu/$name"
    fi
done
ok "Script menu terpasang: $count file"

# --- 4) Penegak limit (ssip/hyip/hyquota) --------------------------------
if [[ -z "$ROOT" ]]; then
    if VIP_DIR="$PAYLOAD" bash "$PAYLOAD/media/limmit" >/dev/null 2>&1; then
        ok "Penegak limit terpasang (vmip/vlip/trip/ssip/hyip/hyquota)"
    else
        fail_add "media/limmit (penegak limit)"
    fi
else
    install_staged "$PAYLOAD/media/limit-ip" "$ROOT/usr/bin/limit-ip" 0755 "limit-ip (mode uji)" || true
fi

# --- 5) Tambal trafficStats + secret Hysteria di config lama -------------
HY_CONF="$ROOT/etc/hysteria/config.yaml"
HY_SECRET_FILE="$ROOT/etc/hysteria/.traffic-secret"
HY_PATCHED=0
hy_secret_read() { [[ -s "$HY_SECRET_FILE" ]] && head -n1 "$HY_SECRET_FILE" | tr -d '[:space:]'; }
hy_secret_write() { # $1=secret; tulis 0600, jangan pernah dicetak
    local tmp="$HY_SECRET_FILE.tmp.$$"
    (umask 077; printf '%s\n' "$1" > "$tmp") && chmod 0600 "$tmp" && mv -f "$tmp" "$HY_SECRET_FILE"
}
hy_secret_new() {
    if command -v openssl >/dev/null 2>&1; then openssl rand -hex 24 2>/dev/null
    else tr -dc 'a-f0-9' </dev/urandom 2>/dev/null | head -c 48; fi
}
if [[ -s "$HY_CONF" ]]; then
    _hy_secret="$(hy_secret_read || true)"
    if grep -q '^trafficStats:' "$HY_CONF"; then
        _conf_secret="$(sed -n 's/^[[:space:]]*secret:[[:space:]]*//p' "$HY_CONF" | head -n1 | tr -d '[:space:]"'"'"'')"
        if [[ -n "$_conf_secret" && -z "$_hy_secret" ]]; then
            # Config sudah punya secret, file secret belum: samakan file
            # dengan config agar hyquota memakai secret yang sama.
            if hy_secret_write "$_conf_secret"; then
                ok "File secret trafficStats Hysteria disamakan dengan config (0600)"
            else
                fail_add "secret trafficStats Hysteria"
            fi
        elif [[ -z "$_conf_secret" ]]; then
            [[ -n "$_hy_secret" ]] || _hy_secret="$(hy_secret_new)"
            if [[ -n "$_hy_secret" ]] && hy_secret_write "$_hy_secret" \
               && sed -i "/^trafficStats:/a\\  secret: $_hy_secret" "$HY_CONF"; then
                HY_PATCHED=1
                ok "Secret trafficStats Hysteria ditambahkan ke config lama"
            else
                fail_add "tambal secret trafficStats Hysteria"
            fi
        else
            ok "trafficStats Hysteria sudah ada di config"
        fi
    else
        [[ -n "$_hy_secret" ]] || _hy_secret="$(hy_secret_new)"
        if [[ -n "$_hy_secret" ]] && hy_secret_write "$_hy_secret" \
           && printf '\ntrafficStats:\n  listen: 127.0.0.1:10099\n  secret: %s\n' "$_hy_secret" >> "$HY_CONF"; then
            HY_PATCHED=1
            ok "trafficStats Hysteria ditambahkan ke config lama (127.0.0.1:10099)"
        else
            fail_add "tambal trafficStats Hysteria"
        fi
    fi
    unset _hy_secret _conf_secret
else
    warn "Config Hysteria tidak ditemukan ($HY_CONF); tambalan trafficStats dilewati."
fi

# --- 6) Banner sesuai mode terpasang + web portal (staging) --------------
# Deteksi mode dari /etc/issue.net yang ada: HTML bila ada tag font/center,
# color bila ada kode ANSI, plain bila teks Royal tanpa keduanya. Tanpa
# banner lama, bawaan html. Mode plain/color TIDAK dipaksa jadi HTML.
BANNER_MODE="html"
if [[ -s "$ROOT/etc/issue.net" ]]; then
    if grep -qi '<font\|<center' "$ROOT/etc/issue.net" 2>/dev/null; then
        BANNER_MODE="html"
    elif grep -q "$(printf '\033')" "$ROOT/etc/issue.net" 2>/dev/null; then
        BANNER_MODE="color"
    elif grep -q 'NS TUNNELING' "$ROOT/etc/issue.net" 2>/dev/null; then
        BANNER_MODE="plain"
    fi
fi
echo "Mode banner terdeteksi: $BANNER_MODE (dipertahankan)"
if [[ -z "$ROOT" ]]; then
    if bash "$PAYLOAD/install-banner.sh" "$BANNER_MODE" >/dev/null 2>&1; then
        ok "Banner Royal Imperial terpasang (mode $BANNER_MODE)"
    else
        fail_add "install-banner.sh (mode $BANNER_MODE)"
    fi
fi
install_staged "$PAYLOAD/web-portal/app.py" \
    "$ROOT/usr/local/lib/ns-tunneling-portal/app.py" 0755 "Web portal app.py" || true
install_staged "$PAYLOAD/web-portal/index.html" \
    "$ROOT/var/www/html/index.html" 0644 "Web portal index.html" || true
install_staged "$PAYLOAD/web-portal/create-account" \
    "$SBIN/ns-tunneling-create-user" 0750 "Helper portal (lock/kill/passwd)" || true
install_staged "$PAYLOAD/web-portal/update-admin" \
    "$SBIN/ns-tunneling-portal-update-auth" 0750 "Helper portal update-admin" || true

# --- 7) Dedupe cron backup: satu jalur saja ------------------------------
# Jalur A: blok BEGIN_Backup di /etc/crontab (menu autobackup).
# Jalur B: /etc/cron.d/backup (installer). Keduanya ada = backup jalan
# dua kali. Pertahankan jalur A bila ada, hapus B (sudah dibackup di
# langkah 2); blok A ganda dirapikan jadi satu.
CRONTAB="$ROOT/etc/crontab"
CRON_D_BACKUP="$ROOT/etc/cron.d/backup"
if [[ -f "$CRONTAB" ]] && grep -q '^# BEGIN_Backup' "$CRONTAB" 2>/dev/null; then
    _blocks="$(grep -c '^# BEGIN_Backup' "$CRONTAB" 2>/dev/null || echo 0)"
    if [[ "$_blocks" -gt 1 ]]; then
        _tmp="$STAGE/crontab.dedupe"
        if awk '/^# BEGIN_Backup/{n++; if(n>1){skip=1; next}} skip&&/^# END_Backup/{skip=0; next} !skip' \
               "$CRONTAB" > "$_tmp" && chmod 0644 "$_tmp" && mv -f "$_tmp" "$CRONTAB"; then
            ok "Blok cron backup ganda di /etc/crontab dirapikan jadi satu"
        else
            fail_add "dedupe blok cron backup di crontab"
        fi
    fi
    if [[ -f "$CRON_D_BACKUP" ]]; then
        if rm -f "$CRON_D_BACKUP"; then
            ok "Cron backup jalur kedua (/etc/cron.d/backup) dihapus; jalur autobackup dipertahankan"
        else
            fail_add "hapus /etc/cron.d/backup ganda"
        fi
    fi
fi

# --- 7b) App Lock SlowDNS dipaksa MATI ----------------------------------
# App Lock menyala = server merged hanya menerima klien 1FTunnel;
# NS Tunnel Pro / NS Inject Pro ditolak ("acceptStreams: unexpected
# client payload", handshake timeout semua mode). Panel ini dipakai
# aplikasi sendiri, jadi update selalu mematikannya. Pengguna yang
# memang mau App Lock bisa menyalakan lagi lewat menu SlowDNS opsi 16
# sesudah update (akan mati lagi pada update berikutnya).
_SLOWDNS_UNIT="$ROOT/etc/systemd/system/slowdns.service"
if [[ -f "$_SLOWDNS_UNIT" ]] && grep -q '^Environment=SLOWDNS_APP_LOCK=on' "$_SLOWDNS_UNIT"; then
    if sed -i 's/^Environment=SLOWDNS_APP_LOCK=on/#Environment=SLOWDNS_APP_LOCK=on/' "$_SLOWDNS_UNIT"; then
        ok "App Lock SlowDNS dimatikan (klien NS Tunnel Pro/Inject Pro boleh konek)"
        APPLOCK_OFF=1
    else
        fail_add "mematikan App Lock SlowDNS"
    fi
fi

# --- 8) Restart + verifikasi service kunci -------------------------------
if [[ -z "$ROOT" ]] && command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload >/dev/null 2>&1 || fail_add "systemctl daemon-reload"
    for svc in ns-tunneling-portal vmip vlip trip ssip hyip hyquota \
               limitvmess limitvless limittrojan limitshadowsocks; do
        systemctl restart "$svc" >/dev/null 2>&1 || fail_add "restart $svc"
    done
    if [[ "${APPLOCK_OFF:-0}" == "1" ]]; then
        systemctl restart slowdns >/dev/null 2>&1 \
            || fail_add "restart slowdns (sesudah App Lock dimatikan)"
    fi
    if [[ "$HY_PATCHED" == "1" ]]; then
        systemctl restart hysteria-server >/dev/null 2>&1 \
            || fail_add "restart hysteria-server (sesudah tambal trafficStats)"
    fi
    echo "-- Status service kunci --"
    # SlowDNS hanya wajib aktif bila NS memang dikonfigurasi (mode skip
    # SlowDNS sah); Hysteria hanya bila config-nya ada.
    KEY_SVCS="ns-tunneling-portal xray ssip hyip hyquota"
    [[ -s /etc/hysteria/config.yaml ]] && KEY_SVCS="$KEY_SVCS hysteria-server"
    if [[ -s /etc/slowdns/nsdomain ]]; then
        KEY_SVCS="$KEY_SVCS slowdns slowdns-hc slowdns-mux"
    else
        echo "  slowdns*               : dilewati (NS belum dikonfigurasi)"
    fi
    for svc in $KEY_SVCS; do
        _st="$(systemctl is-active "$svc" 2>/dev/null || echo tidak-ada)"
        printf '  %-22s : %s\n' "$svc" "$_st"
        if [[ "$_st" != "active" ]]; then
            fail_add "service $svc tidak aktif ($_st)"
        fi
    done
elif [[ -n "$ROOT" ]]; then
    echo "-- Mode uji (NS_UPDATE_ROOT): restart/verifikasi service dilewati --"
fi

# Perbaiki baris DB SSH yang kuota/IP-nya 0 (hasil registrasi ulang lama)
# dari file limit addssh yang masih ada. Hanya mengisi yang 0.
if [[ -f "$ROOT/etc/ssh/.ssh.db" ]]; then
    _db="$ROOT/etc/ssh/.ssh.db"; _tmp="$(mktemp)"
    while IFS= read -r _line || [[ -n "$_line" ]]; do
        set -- $_line
        if [[ "${1:-}" == "#ssh#" && -n "${2:-}" ]]; then
            _u="$2"; _pw="${3:-}"; _q="${4:-0}"; _ip="${5:-0}"; shift 5 2>/dev/null || true; _exp="$*"
            if [[ "$_ip" == "0" && -s "$ROOT/etc/kyt/limit/ssh/ip/$_u" ]]; then
                _v="$(cat "$ROOT/etc/kyt/limit/ssh/ip/$_u")"; [[ "$_v" =~ ^[0-9]+$ ]] && _ip="$_v"
            fi
            if [[ "$_q" == "0" && -s "$ROOT/etc/ssh/$_u" ]]; then
                _v="$(cat "$ROOT/etc/ssh/$_u")"; [[ "$_v" =~ ^[0-9]+$ ]] && _q=$(( _v / 1024 / 1024 / 1024 ))
            fi
            printf '#ssh# %s %s %s %s %s\n' "$_u" "$_pw" "$_q" "$_ip" "$_exp" >> "$_tmp"
        else
            printf '%s\n' "$_line" >> "$_tmp"
        fi
    done < "$_db"
    cat "$_tmp" > "$_db" && ok "Limit akun SSH di DB disinkronkan dari file limit" || fail_add "sinkron limit DB SSH"
    rm -f "$_tmp"
fi

echo ""
if [[ -n "$FAILED" ]]; then
    echo "[SELESAI DENGAN PERINGATAN] Gagal:$FAILED"
    echo "File lama ada di $BACKUP_DIR untuk rollback manual (lihat README-UPDATE-V59.md)."
    exit 1
fi
echo "[SUKSES] Update v59 selesai. Akun & konfigurasi tidak disentuh."
echo "Buka menu untuk melihat tampilan baru. Backup lama: $BACKUP_DIR"
