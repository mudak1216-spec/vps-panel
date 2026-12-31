#!/usr/bin/env bash
# update-v81.sh -- Update panel NS TUNNELING VIP yang SUDAH terinstal ke
# v81 (WAJIB UPDATE VPS; bukan instal ulang, akun/konfigurasi aman).
# Untuk VPS IP publik (p9kp/9gu1 DigitalOcean: field NAT kosong, port
# 80/443). VPS NAT (indo 30014/30015) UDP 53 publik tidak diteruskan
# provider: SlowDNS memang tidak bisa di sana dan probe v81 akan
# melaporkan gagal (tidak ada [SUKSES] palsu). NAT indo tidak disentuh
# update ini selain panel umumnya; jangan pakai update ini untuk
# mengharapkan SlowDNS di NAT.
#
# Perbaikan v81 (19 Des 2026, VPS fresh p9kp UDP53 blackhole total:
# delegasi nsinject-wabh ada di Cloudflare tetapi authoritative tidak
# menjawab, Google SERVFAIL, 9gu1 sehat):
#   * Akar: paket full v80 = update v80 + README, material NSDNS tidak
#     ada di zip dan tidak ada keygen. setup.sh stage_nsdns_payload
#     gagal hanya peringatan, install-nsdns.sh die cek material
#     SEBELUM blok pasang demux, kegagalan ditelan setup, sedangkan
#     rules-apply tetap DNAT UDP 53 -> 127.0.0.1:5353 kosong.
#   * Demux dipasang+enable TANPA SYARAT terpisah dari NSDNS di semua
#     jalur: update ini (sebelum install-nsdns), setup.sh dns_fwd,
#     install-slowdns-merged, install-dns53-split, install-nsdns.sh
#     (awal skrip), dan rules-apply (dari payload staging).
#   * Material NSDNS fresh dibuat DI VPS saat instal/update pertama
#     yang belum punya material (nsdns/nsdns-keygen.py stdlib,
#     format auth sama). Paket zip TANPA secret: tidak ada
#     root.key/client-material/server-material/server-noise.
#     Material lama terpasang dipertahankan apa adanya.
#     CATATAN: root fresh != root lama APK sekarang; keluaran
#     NSDNS_MATERIAL_FRESH=/NSDNS_AUTH_COMPAT= melaporkan apa adanya.
#   * rules-apply menolak DNAT ke :5353 bila demux tidak listen:
#     pasang/jalankan demux dulu, bila tetap mati jump+DNAT dicabut,
#     SLOWDNS_DEMUX_OK=0/SLOWDNS_RULES_OK=0, exit nonzero.
#   * install-nsdns cek arsitektur demux (DNAT 5353 saja + demux
#     listen + backend 5300/15354), bukan DNAT lama 15354/5300.
#   * Kegagalan NSDNS tidak ditelan setup; probe wajib apex+poll
#     NOERROR, demux masuk ringkasan+retry (restart demux), urutan
#     boot unit demux sebelum slowdns-rules/slowdns/nsdns/split.
# Keluaran wajib (semua =1 baru [SUKSES] Update v81):
#   SLOWDNS_RULES_OK=1 SLOWDNS_PROBE_OK=1 NSDNS_PROBE_OK=1
#   SLOWDNS_DEMUX_OK=1 NSDNS_BACKEND_OK=1 NSDNS_CORE=nsdns-server v79-apex
# Dijalankan DI VPS sebagai root:  bash vip/update-v81.sh
# (atau lewat NS Installer v1.3.25 paket bawaan v81). Di p9kp update
# ini saja cukup, TIDAK instal ulang.
#
# Riwayat: update-v77 poll NSDNS valid + NXDOMAIN frame invalid
# (penerimaan publiknya false-fail, diperbaiki v79); update-v76
# DNAT UDP53 + probe nyata; update-v75 cabut CT zone + flock.
# update-v74.sh -- Update panel NS TUNNELING VIP yang SUDAH terinstal ke
# v74: binary nsdns-server diganti v71-pacing -> v72-dnsttclock
# (pasangan klien NSDNS v72 di NS Inject Pro v1.7.27 / NS Tunnel Pro
# v1.3.18; perbaikan akar antre/ping/reconnect HC sendiri vs standar).
# Termasuk SEMUA perbaikan deployment v73 (conntrack zone NSDNS,
# sysctl UDP, unit/mux, NSDNS_ZONE=/NSDNS_LISTEN=), link OneRing v72,
# dan v62-v71. Material/kunci tidak berubah, tidak ada root.key.
# Keluaran akhir wajib: NSDNS_CORE=nsdns-server v72-dnsttclock dan
# NSDNS_ZONE=0 (v75: CT zone v73 dicabut, routing pra-v73) dan SLOWDNS_LISTEN=1.
# Dijalankan DI VPS sebagai root:  bash vip/update-v74.sh
# (atau lewat NS Installer v1.3.18 paket bawaan v74).
#
# update-v73.sh -- Update panel NS TUNNELING VIP yang SUDAH terinstal ke
# v73: perbaikan deployment server NSDNS (audit vs SlowDNS standar,
# gejala NSDNS antre penuh/reconnect loop padahal standar bagus):
# conntrack zone NSDNS (flow resolver sama tidak lagi ter-pin ke
# backend query pertama), cermin aturan IPv6, sysctl buffer UDP +
# conntrack, unit nsdns setara standar (ExecStartPre routing, Wants
# mux, GOGC=300, flag eksplisit, limit), limit FD slowdns-mux,
# multiplexer half-close + task pipe tidak di-GC, restart mux/nsdns hanya bila berubah, verifikasi
# listening UDP 15354. Keluaran baru NSDNS_LISTEN= / NSDNS_ZONE=.
# Binary nsdns-server tetap v71-pacing, material/kunci tidak berubah.
# Termasuk v72 (link OneRing) dan semua perbaikan v62-v71.
#
# v72: generator link OneRing akun Xray WS-TLS (VMess/VLESS/Trojan):
# link tambahan sni=onering:<host-domain>:<bug-host> (ter-URL-encode
# di VLESS/Trojan, mentah di JSON VMess) di menu add*/trial*, portal
# (link_onering) dan cekakun. Bug host: prompt menu add* (disimpan ke
# /etc/ns-panel/onering.conf) / env NS_ONERING_BUG / config itu;
# default host-domain. Link lama + SlowDNS tidak berubah, port publik
# NAT dihormati. Termasuk v71: NSDNS pacing sisi klien+server
# (binary server v71-pacing).
# Pasangan aplikasi NS Inject Pro v1.7.22 / NS Tunnel Pro v1.3.13
# (channel cap adaptif 16/13/10 tier ping/DNS, hev max-session 48
# khusus SlowDNS, admission SOCKS, koalesensi DNS, klien NSDNS v71).
# Update ini memasang binary nsdns-server v71 dari payload dan
# me-restart service nsdns lewat install-nsdns.sh, lalu mencetak
# NSDNS_CORE= (versi binary aktif) di keluaran akhir.
# Termasuk v70 (pacer downstream server anti-bufferbloat) dan
# perbaikan v62-v69.
#
# v65: acme --standalone gagal timeout bila A host masih menunjuk IP
# VPS lama: validasi HTTP pergi ke IP lama. (Koreksi kasus ogn5:
# IP VPS indo memang 222.167.203.251 dan A sudah cocok; standalone
# timeout karena port 80 tidak terjangkau -- lihat v67 di bawah.)
# Sekarang helper
# menu/ns-cert-lib dipakai fixcert/addhost/setup/update ini:
# auto-pointing SEMUA record A host ke IP publik VPS ini SEBELUM
# sertifikat, terbit via DNS-01 Cloudflare bila kredensial tersedia
# (env NS Installer / prompt fixcert), fallback standalone sesudah
# propagasi A terlihat. Tanpa kredensial + A terbukti IP lain:
# berhenti dengan pesan jelas, bukan timeout standalone.
# Update ini sendiri, bila kredensial Cloudflare env tersedia,
# langsung memperbaiki A host + menerbitkan/memvalidasi sertifikat.
# v66/v67: web portal timeout dari luar padahal sertifikat valid
# (kasus ogn5.nsstorevpn.pp.ua 17 Des 2026): panel lama tidak pernah
# membuka firewall dan tidak memverifikasi HAProxy/nginx/portal
# listening. Update ini memasang menu/fixweb + payload media, lalu
# menjalankannya: sinkron hap.pem, perbaiki config kuno, buka
# iptables/ufw/firewalld port web, restart portal->nginx->haproxy,
# verifikasi lokal http/https/portal (WEB_OK=). Lokal OK tetapi luar
# timeout = firewall provider VPS.
# v67: WebSocket di VPS NAT (NodeKPT): link akun WS polos/TLS kini
# memakai port publik NAT (30014/30015) dari env NS_NAT_HTTP_PORT /
# NS_NAT_HTTPS_PORT (NS Installer) yang dipersist ke
# /etc/ns-panel/nat.conf; nginx WS timeout 86400s (dulu putus ~60s);
# fixweb memverifikasi upgrade WS polos + TLS (WS_OK=).
# v68: WS TLS=400 padahal WS polos=101 (NAT NodeKPT, 17 Des 2026):
# HAProxy menawarkan ALPN h2 duluan, probe/klien yang menawarkan
# h2+http/1.1 mendapat HTTP/2, lalu header Connection/Upgrade
# WebSocket (terlarang di HTTP/2) ditolak nginx 400. Sekarang ALPN
# http/1.1,h2 (gRPC yang hanya menawarkan h2 tetap dapat h2) dan
# probe fixweb memaksa --http1.1 seperti klien WS Xray.
# Termasuk perbaikan v67 (NAT), v66 (web), v65, v64, v63, v62.
#
# Dijalankan DI VPS sebagai root dari hasil ekstrak zip update / zip panel:
#   bash update-v74.sh
#
# Kontrak NS Installer (env, semua opsional):
#   SLOWDNS_NSDNS_DOMAIN  nama NSDNS yang di-pointing APK
#   CF_API_TOKEN / CF_EMAIL + CF_API_KEY  kredensial Cloudflare
#                         (alias CLOUDFLARE_*; untuk auto-pointing
#                         SlowDNS/NSDNS + A host + sertifikat DNS-01)
#   SLOWDNS_NSDNS_SKIP=1  lewati pemasangan NSDNS
#   NS_CERT_SKIP=1        lewati perbaikan A/sertifikat saat update
#   NS_WEB_SKIP=1         lewati fixweb saat update
#   NS_NAT_HTTP_PORT / NS_NAT_HTTPS_PORT / NS_NAT_SSH_PORT
#                         port publik NAT (NodeKPT mis. 30014/30015/10009);
#                         dipersist ke /etc/ns-panel/nat.conf untuk link akun
#   NS_ONERING_BUG        bug host OneRing (mis. bug.example.com);
#                         dipersist ke /etc/ns-panel/onering.conf
#
# Keluaran mesin di akhir: ONERING_BUG= / NSDNS_NS= / NSDNS_PUBKEY= / NSDNS_POINTED=
# CERT_OK= / CERT_METHOD= / HOST_A_POINTED= dan WEB_OK= / WEB_HTTP= /
# WEB_HTTPS= / FIREWALL_OK=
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
LIB_MERGED="$ROOT/usr/local/lib/ns-tunneling/slowdns-merged"
STAGE_DIR="$ROOT/usr/local/lib/ns-tunneling/panel-vip"
FAILED=""
ok()   { printf '[OK] %s\n' "$1"; }
warn() { printf '[PERINGATAN] %s\n' "$1" >&2; }
fail_add() { FAILED="$FAILED $1"; warn "$1 gagal"; }

if [[ -z "$ROOT" && "$(id -u)" != "0" ]]; then
    echo "[ERROR] Jalankan sebagai root." >&2; exit 1
fi

# --- 1) Payload wajib lengkap SEBELUM mengubah apa pun -------------------
MISSING=""
for _req in install-nsdns.sh \
            nsdns/nsdns-server nsdns/nsdns.service nsdns/nsdns-keygen.py \
            slowdns/multiplexer.py slowdns/slowdns-mux.service \
            slowdns-merged/cf-lib.sh slowdns-merged/ns-slowdns-rules-apply \
            slowdns-merged/install-slowdns-merged \
            menu/ns-slowdns-display menu/m-slowdns menu/pasangdomain \
            menu/ns-cert-lib menu/fixcert menu/addhost menu/fixweb menu/ns-nat-ports menu/ns-onering-link \
            media/haproxy.cfg media/nginx.conf media/xray.conf \
            media/ns-slowdns-probe media/ns-dns53-apply media/ns-dnsfwd \
            media/ns-dns-demux-linux-amd64 media/ns-dns-demux-linux-arm64 \
            media/ns-dns-demux.service media/ns-dns-demux.go \
            web-portal/ns-tunneling-portal.service web-portal/index.html \
            web-portal/app.py web-portal/create-account; do
    [[ -s "$PAYLOAD/$_req" ]] || MISSING="$MISSING $_req"
done
_menu_count=0
for _f in "$PAYLOAD"/menu/*; do [[ -f "$_f" ]] && _menu_count=$((_menu_count + 1)); done
[[ "$_menu_count" -gt 0 ]] || MISSING="$MISSING menu/*(kosong)"
if [[ -n "$MISSING" ]]; then
    echo "[ERROR] Payload update tidak lengkap, kurang:$MISSING" >&2
    echo "[ERROR] Ekstrak ulang zip update v81 secara utuh lalu jalankan lagi. Tidak ada yang diubah." >&2
    exit 1
fi
# Secret TIDAK BOLEH ada di payload update v81: root.key,
# server-noise.key, server-material.json. Material yang sudah
# terpasang di /opt/nsdns dipertahankan install-nsdns.sh.
if find "$PAYLOAD" \( -name 'root.key' -o -name 'server-noise.key' \
        -o -name 'server-material.json' -o -name 'client-material.json' \) -print -quit 2>/dev/null | grep -q .; then
    echo "[ERROR] Payload mengandung secret (root.key/client-material.json/server-noise.key/server-material.json); update dibatalkan demi keamanan." >&2
    exit 1
fi

# --- 2) flock + backup ----------------------------------------------------
mkdir -p "$ROOT/run/lock" "$SBIN" || { echo "[ERROR] Gagal membuat folder kerja." >&2; exit 1; }
exec 9>"$ROOT/run/lock/ns-update-v81.lock" || { echo "[ERROR] Gagal membuat lock update." >&2; exit 1; }
if ! flock -n 9; then
    echo "[ERROR] Update v81 lain sedang berjalan; tunggu sampai selesai." >&2
    exit 1
fi
TS="$(date +%Y%m%d-%H%M%S)"
BACKUP_DIR=""
for _try in 1 2 3 4 5 6 7 8 9 10; do
    _cand="$ROOT/root/ns-update-v81-backup-$TS-$$-$RANDOM"
    if mkdir -p "$ROOT/root" 2>/dev/null && mkdir "$_cand" 2>/dev/null; then
        BACKUP_DIR="$_cand"; break
    fi
done
[[ -n "$BACKUP_DIR" ]] || { echo "[ERROR] Gagal membuat folder backup unik." >&2; exit 1; }
chmod 0700 "$BACKUP_DIR" 2>/dev/null || true
echo "== NS TUNNELING VIP: Update ke v81 (demux tanpa syarat + keygen NSDNS fresh + anti blackhole UDP53) =="
echo "Payload : $PAYLOAD"
echo "Backup  : $BACKUP_DIR"
for f in "$SBIN"/*; do
    [[ -f "$f" ]] || continue
    cp -a "$f" "$BACKUP_DIR/" 2>/dev/null || fail_add "backup $(basename "$f")"
done
for f in "$ROOT/usr/local/lib/ns-tunneling-portal/app.py" \
         "$LIB_MERGED/cf-lib.sh" "$LIB_MERGED/ns-slowdns-rules-apply" \
         "$LIB_MERGED/install-slowdns-merged" \
         "$ROOT/opt/nsdns/nsdns-server" \
         "$ROOT/etc/systemd/system/nsdns.service" \
         "$ROOT/etc/nsdns/nsdomain" "$ROOT/etc/nsdns/server.pub" \
         "$ROOT/etc/systemd/system/slowdns-mux.service" \
         "$ROOT/etc/slowdns/multiplexer.py" \
         "$ROOT/etc/sysctl.d/99-ns-slowdns.conf" \
         "$SBIN/ns-slowdns-probe" "$SBIN/ns-dns53-apply" \
         "$ROOT/root/ns-installer-domains"; do
    [[ -f "$f" ]] || continue
    cp -a "$f" "$BACKUP_DIR/$(basename "$f").lama" 2>/dev/null || fail_add "backup $f"
done
ok "Backup file lama selesai"

STAGE="$(mktemp -d)" || { echo "[ERROR] Gagal membuat staging." >&2; exit 1; }
trap 'rm -rf "$STAGE"' EXIT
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

# --- 3) Menu + portal + helper merged -------------------------------------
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
install_staged "$PAYLOAD/web-portal/app.py" \
    "$ROOT/usr/local/lib/ns-tunneling-portal/app.py" 0755 "Web portal app.py" || true
install_staged "$PAYLOAD/web-portal/create-account" \
    "$SBIN/ns-tunneling-create-user" 0750 "Helper portal create-account" || true
mkdir -p "$LIB_MERGED" || fail_add "mkdir $LIB_MERGED"
install_staged "$PAYLOAD/slowdns-merged/cf-lib.sh" "$LIB_MERGED/cf-lib.sh" 0644 "cf-lib.sh" || true
install_staged "$PAYLOAD/slowdns-merged/ns-slowdns-rules-apply" "$LIB_MERGED/ns-slowdns-rules-apply" 0755 "ns-slowdns-rules-apply (lib)" || true
install_staged "$PAYLOAD/slowdns-merged/ns-slowdns-rules-apply" "$SBIN/ns-slowdns-rules-apply" 0755 "ns-slowdns-rules-apply" || true
install_staged "$PAYLOAD/slowdns-merged/install-slowdns-merged" "$LIB_MERGED/install-slowdns-merged" 0755 "install-slowdns-merged (lib)" || true
install_staged "$PAYLOAD/slowdns-merged/install-slowdns-merged" "$SBIN/ns-slowdns-setup" 0750 "ns-slowdns-setup" || true
install_staged "$PAYLOAD/media/ns-slowdns-probe" "$SBIN/ns-slowdns-probe" 0755 "ns-slowdns-probe" || true
install_staged "$PAYLOAD/media/ns-dns53-apply" "$SBIN/ns-dns53-apply" 0755 "ns-dns53-apply" || true
# v81: demux dipasang tanpa syarat sebelum install-nsdns + di slowdns_repair_once (arch-aware).

# --- 3b) Port publik NAT (link akun WS polos/TLS) -------------------------
# VPS NAT (NodeKPT): 80/443 di dalam VPS diteruskan ke port publik
# lain (30014/30015). Env dari NS Installer dipersist supaya menu
# add*/trial*/portal menulis link dengan port publik yang benar.
# Tanpa env, file lama dipertahankan (update ulang tidak menghapus).
if [[ -n "${NS_NAT_HTTP_PORT:-}${NS_NAT_HTTPS_PORT:-}${NS_NAT_SSH_PORT:-}" ]]; then
    mkdir -p "$ROOT/etc/ns-panel" || fail_add "mkdir /etc/ns-panel"
    {
        [[ "${NS_NAT_HTTP_PORT:-}" =~ ^[0-9]{1,5}$ ]] && printf 'NS_NAT_HTTP_PORT=%s\n' "$NS_NAT_HTTP_PORT"
        [[ "${NS_NAT_HTTPS_PORT:-}" =~ ^[0-9]{1,5}$ ]] && printf 'NS_NAT_HTTPS_PORT=%s\n' "$NS_NAT_HTTPS_PORT"
        [[ "${NS_NAT_SSH_PORT:-}" =~ ^[0-9]{1,5}$ ]] && printf 'NS_NAT_SSH_PORT=%s\n' "$NS_NAT_SSH_PORT"
    } > "$ROOT/etc/ns-panel/nat.conf" && chmod 0644 "$ROOT/etc/ns-panel/nat.conf" \
        && ok "Port publik NAT tersimpan: HTTP=${NS_NAT_HTTP_PORT:-80} HTTPS=${NS_NAT_HTTPS_PORT:-443} SSH=${NS_NAT_SSH_PORT:-22} (link WS memakai port ini)" \
        || fail_add "menulis /etc/ns-panel/nat.conf"
fi

# --- 3c) Bug host OneRing (link sni=onering:<host>:<bug>) -----------------
# Env NS_ONERING_BUG dari NS Installer dipersist; tanpa env, config
# lama dipertahankan, dan bila belum ada dibuat template (default
# link memakai host-domain sampai bug diisi prompt menu / file ini).
ONERING_BUG_EFF=""
mkdir -p "$ROOT/etc/ns-panel" || fail_add "mkdir /etc/ns-panel (onering)"
if [[ "${NS_ONERING_BUG:-}" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*$ ]]; then
    if printf '# Bug host OneRing panel NS (link sni=onering:<host>:<bug>).\nNS_ONERING_BUG=%s\n' "$NS_ONERING_BUG" \
            > "$ROOT/etc/ns-panel/onering.conf" && chmod 0644 "$ROOT/etc/ns-panel/onering.conf"; then
        ONERING_BUG_EFF="$NS_ONERING_BUG"
        ok "Bug host OneRing tersimpan: $ONERING_BUG_EFF (/etc/ns-panel/onering.conf)"
    else
        fail_add "menulis /etc/ns-panel/onering.conf"
    fi
elif [[ -n "${NS_ONERING_BUG:-}" ]]; then
    warn "NS_ONERING_BUG tidak valid (hostname polos); diabaikan, config lama/default dipakai."
fi
if [[ -z "$ONERING_BUG_EFF" && -r "$ROOT/etc/ns-panel/onering.conf" ]]; then
    ONERING_BUG_EFF="$(grep -E '^(NS_ONERING_BUG|BUG_HOST|ONERING_BUG)=' "$ROOT/etc/ns-panel/onering.conf" 2>/dev/null | tail -n1 | cut -d= -f2- | tr -d '[:space:]')"
    [[ "$ONERING_BUG_EFF" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*$ ]] || ONERING_BUG_EFF=""
fi
if [[ ! -e "$ROOT/etc/ns-panel/onering.conf" ]]; then
    printf '# Bug host OneRing panel NS (link sni=onering:<host>:<bug>).\n# Isi bug operator lalu simpan; kosong = host-domain VPS.\n#NS_ONERING_BUG=bug.example.com\n' \
        > "$ROOT/etc/ns-panel/onering.conf" && chmod 0644 "$ROOT/etc/ns-panel/onering.conf" \
        || fail_add "membuat template /etc/ns-panel/onering.conf"
fi
[[ -n "$ONERING_BUG_EFF" ]] || ONERING_BUG_EFF="(default: host-domain)"
ok "Link OneRing aktif di menu add/trial, portal (link_onering), cekakun; bug=$ONERING_BUG_EFF"

# --- 4) Stage payload NSDNS + pasang --------------------------------------
mkdir -p "$STAGE_DIR/nsdns" "$STAGE_DIR/slowdns-merged" "$STAGE_DIR/menu" "$STAGE_DIR/slowdns" \
    || fail_add "mkdir staging NSDNS"
chmod 0700 "$STAGE_DIR" 2>/dev/null || true
install_staged "$PAYLOAD/install-nsdns.sh" "$STAGE_DIR/install-nsdns.sh" 0750 "install-nsdns.sh (staging)" || true
install_staged "$PAYLOAD/install-nsdns.sh" "$SBIN/ns-nsdns-setup" 0750 "ns-nsdns-setup" || true
for f in nsdns-server nsdns.service nsdns-keygen.py; do
    _mode=0600; [[ "$f" == "nsdns-server" || "$f" == "nsdns-keygen.py" ]] && _mode=0755
    install_staged "$PAYLOAD/nsdns/$f" "$STAGE_DIR/nsdns/$f" "$_mode" "nsdns/$f (staging)" || true
done
install_staged "$PAYLOAD/nsdns/nsdns-keygen.py" "$SBIN/nsdns-keygen.py" 0755 "nsdns-keygen.py" || true
# Material staging hanya salinan yang sudah terpasang di VPS ini
# (folder staging 0700), bukan dari zip: zip v81 tanpa secret.
for f in server-material.json server-noise.key; do
    [[ -s "$ROOT/opt/nsdns/$f" ]] && install_staged "$ROOT/opt/nsdns/$f" "$STAGE_DIR/nsdns/$f" 0600 "nsdns/$f (staging dari terpasang)" || true
done
[[ -s "$ROOT/etc/nsdns/server.pub" ]] && install_staged "$ROOT/etc/nsdns/server.pub" "$STAGE_DIR/nsdns/server-pubkey.txt" 0600 "nsdns/server-pubkey.txt (staging dari terpasang)" || true
install_staged "$PAYLOAD/slowdns-merged/cf-lib.sh" "$STAGE_DIR/slowdns-merged/cf-lib.sh" 0644 "cf-lib.sh (staging NSDNS)" || true
install_staged "$PAYLOAD/slowdns-merged/ns-slowdns-rules-apply" "$STAGE_DIR/slowdns-merged/ns-slowdns-rules-apply" 0755 "rules-apply (staging NSDNS)" || true
install_staged "$PAYLOAD/menu/ns-slowdns-display" "$STAGE_DIR/menu/ns-slowdns-display" 0755 "ns-slowdns-display (staging NSDNS)" || true
if [[ -s "$PAYLOAD/slowdns/multiplexer.py" && -s "$PAYLOAD/slowdns/slowdns-mux.service" ]]; then
    install_staged "$PAYLOAD/slowdns/multiplexer.py" "$STAGE_DIR/slowdns/multiplexer.py" 0644 "multiplexer.py (staging NSDNS)" || true
    install_staged "$PAYLOAD/slowdns/slowdns-mux.service" "$STAGE_DIR/slowdns/slowdns-mux.service" 0644 "slowdns-mux.service (staging NSDNS)" || true
fi


# Stage payload web (config HAProxy/nginx + unit portal) untuk fixweb.
mkdir -p "$STAGE_DIR/media" "$STAGE_DIR/web-portal" || fail_add "mkdir staging web"
for f in haproxy.cfg haproxy-1.8.cfg nginx.conf xray.conf; do
    [[ -s "$PAYLOAD/media/$f" ]] && install_staged "$PAYLOAD/media/$f" "$STAGE_DIR/media/$f" 0644 "media/$f (staging web)" || true
done
for f in ns-slowdns-probe ns-dns53-apply ns-dnsfwd ns-dns-demux-linux-amd64 ns-dns-demux-linux-arm64 ns-dns-demux.service ns-dns-demux.go; do
    install_staged "$PAYLOAD/media/$f" "$STAGE_DIR/media/$f" 0755 "media/$f (staging v81)" || true
    install_staged "$PAYLOAD/media/$f" "$ROOT/usr/local/lib/ns-tunneling/media/$f" 0755 "media/$f (lib demux)" || true
done
for f in ns-tunneling-portal.service index.html; do
    install_staged "$PAYLOAD/web-portal/$f" "$STAGE_DIR/web-portal/$f" 0644 "web-portal/$f (staging web)" || true
done

# v81: demux dipasang+enable TANPA SYARAT sebelum install-nsdns,
# terpisah dari material NSDNS (akar blackhole p9kp: install-nsdns
# die cek material sebelum demux terpasang, DNAT ke :5353 kosong).
install_demux_early() {
    case "$(uname -m)" in
        x86_64|amd64) _demux_arch=amd64 ;;
        aarch64|arm64) _demux_arch=arm64 ;;
        *) fail_add "binary ns-dns-demux untuk arch $(uname -m) tidak ada"; return 1 ;;
    esac
    install_staged "$PAYLOAD/media/ns-dns-demux-linux-$_demux_arch" "$ROOT/usr/local/sbin/ns-dns-demux" 0755 "ns-dns-demux ($_demux_arch, tanpa syarat)" || return 1
    install_staged "$PAYLOAD/media/ns-dns-demux.service" "$ROOT/etc/systemd/system/ns-dns-demux.service" 0644 "ns-dns-demux.service (tanpa syarat)" || return 1
    if [[ -z "$ROOT" ]] && command -v systemctl >/dev/null 2>&1; then
        systemctl daemon-reload >/dev/null 2>&1 || true
        systemctl enable ns-dns-demux >/dev/null 2>&1 || true
        systemctl restart ns-dns-demux >/dev/null 2>&1 \
            || systemctl start ns-dns-demux >/dev/null 2>&1 \
            || fail_add "start ns-dns-demux v81"
        systemctl disable --now ns-dns-apex >/dev/null 2>&1 || true
        _demux_ver="$(/usr/local/sbin/ns-dns-demux -version 2>/dev/null || echo unknown)"
        echo "SLOWDNS_DEMUX_CORE=$_demux_ver"
        [[ "$_demux_ver" == "ns-dns-demux v81" ]] || fail_add "versi ns-dns-demux tidak v81 ($_demux_ver)"
        local _i _ok=0
        for _i in 1 2 3 4 5; do
            if python3 -c 'import sys; port="%04X"%5353; sys.exit(0 if any(len(f)>3 and f[1].rsplit(":",1)[-1]==port and f[3]=="07" for path in ("/proc/net/udp","/proc/net/udp6") for f in [l.split() for l in open(path).read().splitlines()[1:]]) else 1)' 2>/dev/null; then
                _ok=1; break
            fi
            sleep 1
        done
        if [[ "$_ok" == "1" ]]; then
            echo "SLOWDNS_DEMUX_OK=1 (ns-dns-demux listen UDP :5353, sebelum install-nsdns)"
        else
            echo "SLOWDNS_DEMUX_OK=0 (ns-dns-demux TIDAK listen UDP :5353)"
            fail_add "ns-dns-demux tidak listen :5353 sebelum install-nsdns"
            return 1
        fi
    fi
    return 0
}
install_demux_early || true

NSDNS_SKIPPED=0
NSDNS_POINTED=""
NSDNS_CORE=""
NSDNS_ZONE=""
NSDNS_LISTEN=""
NSDNS_BACKEND_OK=""
NSDNS_MATERIAL_FRESH=""
NSDNS_AUTH_COMPAT=""
if [[ "${SLOWDNS_NSDNS_SKIP:-${NSDNS_SKIP:-0}}" == "1" ]]; then
    NSDNS_SKIPPED=1
    warn "NSDNS dilewati (SLOWDNS_NSDNS_SKIP=1). Pasang nanti: menu [05] opsi 21."
elif [[ -n "$ROOT" ]]; then
    echo "-- Mode uji (NS_UPDATE_ROOT): pemasangan service NSDNS dilewati --"
    NSDNS_SKIPPED=1
else
    # Nama NSDNS: env NS Installer > kontrak NS_NSDNS > nama lama/acak
    # (dua terakhir ditangani install-nsdns.sh sendiri).
    NSDNS_ARG="${SLOWDNS_NSDNS_DOMAIN:-${NSDNS_DOMAIN:-${NS_INSTALLER_NS_NSDNS:-}}}"
    if [[ -z "$NSDNS_ARG" && -s /root/ns-installer-domains ]]; then
        NSDNS_ARG="$(grep '^NS_NSDNS=' /root/ns-installer-domains | head -n1 | cut -d= -f2- | tr -d '[:space:]')"
    fi
    # slowdns-mux yang belum ada BUKAN kegagalan: install-nsdns.sh
    # memasang + menjalankan multiplexer dari payload (VPS yang
    # SlowDNS merged-nya belum dikonfigurasi belum punya service ini).
    if [[ ! -f /etc/systemd/system/slowdns-mux.service ]]; then
        echo "slowdns-mux belum ada di VPS ini; akan dipasang dari payload oleh install-nsdns.sh."
    fi
    echo "Memasang NSDNS${NSDNS_ARG:+ ($NSDNS_ARG)}..."
    if [[ -n "$NSDNS_ARG" ]]; then
        bash "$STAGE_DIR/install-nsdns.sh" "$NSDNS_ARG" | tee /root/install-nsdns.log
    else
        bash "$STAGE_DIR/install-nsdns.sh" | tee /root/install-nsdns.log
    fi
    _rc="${PIPESTATUS[0]}"
    NSDNS_POINTED="$(grep '^NSDNS_POINTED=' /root/install-nsdns.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    NSDNS_CORE="$(grep '^NSDNS_CORE=' /root/install-nsdns.log 2>/dev/null | tail -n1 | cut -d= -f2-)"
    NSDNS_ZONE="$(grep '^NSDNS_ZONE=' /root/install-nsdns.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    NSDNS_LISTEN="$(grep '^NSDNS_LISTEN=' /root/install-nsdns.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    NSDNS_BACKEND_OK="$(grep '^NSDNS_BACKEND_OK=' /root/install-nsdns.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    NSDNS_MATERIAL_FRESH="$(grep '^NSDNS_MATERIAL_FRESH=' /root/install-nsdns.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    NSDNS_AUTH_COMPAT="$(grep '^NSDNS_AUTH_COMPAT=' /root/install-nsdns.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    if [[ "$NSDNS_MATERIAL_FRESH" == "1" ]]; then
        warn "Material NSDNS FRESH (root baru) dibuat di VPS ini karena belum ada material. Apex+poll probe wajib NOERROR, tetapi APK NS Inject/Tunnel Pro sekarang membawa client material root lama (NSDNS_AUTH_COMPAT=${NSDNS_AUTH_COMPAT:-0}); auth HC NSDNS dari APK sekarang tidak cocok dengan root fresh. Client material pasangan ada di /opt/nsdns/client-material.json (0600). Agar APK sekarang langsung bisa HC, salin material lama dari VPS lama ke /opt/nsdns lalu update ulang."
    fi
    if [[ "$_rc" -ne 0 ]]; then
        fail_add "install-nsdns.sh (exit $_rc, lihat /root/install-nsdns.log)"
    else
        ok "NSDNS terpasang (auto-pointed=${NSDNS_POINTED:-?})"
    fi
fi

# Kontrak NS Installer: nama NSDNS final selalu tercatat.
if [[ -z "$ROOT" && -s /etc/nsdns/nsdomain ]]; then
    _final="$(head -n1 /etc/nsdns/nsdomain | tr -d '[:space:]')"
    _contract=/root/ns-installer-domains
    if [[ -f "$_contract" ]]; then
        if grep -q '^NS_NSDNS=' "$_contract"; then
            sed -i "s|^NS_NSDNS=.*|NS_NSDNS=$_final|" "$_contract" || fail_add "kontrak NS_NSDNS"
        else
            printf 'NS_NSDNS=%s\n' "$_final" >> "$_contract" || fail_add "kontrak NS_NSDNS"
        fi
    elif [[ -s /etc/xray/domain ]]; then
        { printf 'HOST=%s\n' "$(head -n1 /etc/xray/domain | tr -d '[:space:]')"
          printf 'NS_NSDNS=%s\n' "$_final"; } > "$_contract" || fail_add "kontrak NS_NSDNS"
    fi
    [[ -f "$_contract" ]] && chmod 0600 "$_contract"
fi

# --- 5) App Lock mati + restart + verifikasi -------------------------------
APPLOCK_OFF=0
_SLOWDNS_UNIT="$ROOT/etc/systemd/system/slowdns.service"
if [[ -f "$_SLOWDNS_UNIT" ]] && grep -q '^Environment=SLOWDNS_APP_LOCK=on' "$_SLOWDNS_UNIT"; then
    if sed -i 's/^Environment=SLOWDNS_APP_LOCK=on/#Environment=SLOWDNS_APP_LOCK=on/' "$_SLOWDNS_UNIT"; then
        ok "App Lock SlowDNS dimatikan (klien NS Tunnel Pro/Inject Pro boleh konek)"
        APPLOCK_OFF=1
    else
        fail_add "mematikan App Lock SlowDNS"
    fi
fi
if [[ -z "$ROOT" ]] && command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload >/dev/null 2>&1 || fail_add "systemctl daemon-reload"
    if systemctl list-unit-files ns-tunneling-portal.service >/dev/null 2>&1; then
        systemctl restart ns-tunneling-portal >/dev/null 2>&1 \
            || fail_add "restart ns-tunneling-portal"
    fi
    if [[ "$APPLOCK_OFF" == "1" ]]; then
        systemctl restart slowdns >/dev/null 2>&1 \
            || fail_add "restart slowdns (sesudah App Lock dimatikan)"
    fi
    echo "-- Status service kunci --"
    KEY_SVCS=""
    systemctl list-unit-files ns-tunneling-portal.service >/dev/null 2>&1 \
        && KEY_SVCS="$KEY_SVCS ns-tunneling-portal"
    if [[ -s /etc/slowdns/nsdomain ]]; then
        KEY_SVCS="$KEY_SVCS slowdns slowdns-hc"
    else
        echo "  slowdns/slowdns-hc     : dilewati (NS merged belum dikonfigurasi)"
    fi
    if [[ "$NSDNS_SKIPPED" != "1" ]]; then
        KEY_SVCS="$KEY_SVCS slowdns-mux nsdns"
    else
        echo "  nsdns                  : dilewati"
    fi
    for svc in $KEY_SVCS; do
        _st="$(systemctl is-active "$svc" 2>/dev/null || echo tidak-ada)"
        printf '  %-22s : %s\n' "$svc" "$_st"
        [[ "$_st" == "active" ]] || fail_add "service $svc tidak aktif ($_st)"
    done
elif [[ -n "$ROOT" ]]; then
    echo "-- Mode uji (NS_UPDATE_ROOT): restart/verifikasi service dilewati --"
fi

# v76-v81: urutan perbaikan + probe nyata (apex+poll NOERROR, demux wajib). dns53-apply dulu (hapus OUTPUT
# UDP redirect lama, jalankan ulang rules), restart slowdns lalu nsdns
# BERURUTAN, rules-apply final, lalu probe DNS sungguhan. Probe gagal
# -> satu kali retry perbaikan penuh -> probe ulang. Masih gagal =
# update gagal (kecuali VPS NAT: UDP 53 publik memang tidak
# diteruskan provider, probe hanya dilaporkan).
SLOWDNS_PROBE_OK=""; NSDNS_PROBE_OK=""; SLOWDNS_RULES_OK=""; SLOWDNS_DEMUX_OK=""; SLOWDNS_PROBE_NAT_SKIP=0
run_slowdns_probe() {
    /usr/local/sbin/ns-slowdns-probe | tee /root/slowdns-probe.log
    local _rc="${PIPESTATUS[0]}"
    SLOWDNS_PROBE_OK="$(grep '^SLOWDNS_PROBE_OK=' /root/slowdns-probe.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    NSDNS_PROBE_OK="$(grep '^NSDNS_PROBE_OK=' /root/slowdns-probe.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    SLOWDNS_RULES_OK="$(grep '^SLOWDNS_RULES_OK=' /root/slowdns-probe.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    SLOWDNS_DEMUX_OK="$(grep '^SLOWDNS_DEMUX_OK=' /root/slowdns-probe.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    return "$_rc"
}
slowdns_repair_once() {
    # v81: demux wajib hidup sebelum rules/probe; apex v79 dimatikan
    # supaya tidak ada backend kedua yang bisa ter-pin.
    case "$(uname -m)" in
        x86_64|amd64) _demux_arch=amd64 ;;
        aarch64|arm64) _demux_arch=arm64 ;;
        *) _demux_arch="" ;;
    esac
    if [[ -n "$_demux_arch" && -f "$PAYLOAD/media/ns-dns-demux-linux-$_demux_arch" ]]; then
        install_staged "$PAYLOAD/media/ns-dns-demux-linux-$_demux_arch" "$ROOT/usr/local/sbin/ns-dns-demux" 0755 "ns-dns-demux ($_demux_arch)" || true
        install_staged "$PAYLOAD/media/ns-dns-demux.service" "$ROOT/etc/systemd/system/ns-dns-demux.service" 0644 "ns-dns-demux.service" || true
        systemctl daemon-reload >/dev/null 2>&1 || true
        systemctl enable ns-dns-demux >/dev/null 2>&1 || true
        systemctl restart ns-dns-demux >/dev/null 2>&1 || fail_add "restart ns-dns-demux v81"
        systemctl disable --now ns-dns-apex >/dev/null 2>&1 || true
        _demux_ver="$(/usr/local/sbin/ns-dns-demux -version 2>/dev/null || echo unknown)"
        echo "SLOWDNS_DEMUX_CORE=$_demux_ver"
        [[ "$_demux_ver" == "ns-dns-demux v81" ]] || fail_add "versi ns-dns-demux tidak v81 ($_demux_ver)"
    else
        fail_add "binary ns-dns-demux untuk arch $(uname -m) tidak ada di payload"
    fi
    if [[ -x /usr/local/sbin/ns-dns53-apply ]]; then
        /usr/local/sbin/ns-dns53-apply | tee /root/ns-dns53-apply.log >/dev/null 2>&1 || true
    fi
    if [[ -s /etc/slowdns/nsdomain || -f /etc/slowdns/merged ]]; then
        systemctl restart slowdns >/dev/null 2>&1 || fail_add "restart slowdns v81"
    fi
    if [[ "$NSDNS_SKIPPED" != "1" && -s /etc/nsdns/nsdomain ]]; then
        systemctl restart nsdns >/dev/null 2>&1 || fail_add "restart nsdns v81"
    fi
    sleep 2
    if [[ -x /usr/local/sbin/ns-slowdns-rules-apply ]]; then
        /usr/local/sbin/ns-slowdns-rules-apply apply | tee /root/slowdns-rules.log
        grep -q '^SLOWDNS_RULES_OK=1' /root/slowdns-rules.log 2>/dev/null \
            || fail_add "verifikasi aturan SlowDNS final (SLOWDNS_RULES_OK)"
    fi
}
if [[ -z "$ROOT" ]] && command -v systemctl >/dev/null 2>&1; then
    # ns-dnsfwd hanya loopback: unit lama yang bind IP publik/5353
    # ditulis ulang ke 127.0.0.1 saja, lalu restart.
    if [[ -f /etc/systemd/system/ns-dnsfwd.service ]]; then
        install_staged "$PAYLOAD/media/ns-dnsfwd" "$ROOT/usr/local/bin/ns-dnsfwd" 0755 "ns-dnsfwd" || true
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
        systemctl daemon-reload >/dev/null 2>&1 || true
        systemctl restart ns-dnsfwd >/dev/null 2>&1 || warn "restart ns-dnsfwd gagal; cek journalctl -u ns-dnsfwd"
    fi
    # Unit ns-dns53-split: urutan boot tidak menentukan hasil (dns53
    # menjalankan ulang rules-apply), tetapi nyatakan sesudah slowdns.
    if [[ -f /etc/systemd/system/ns-dns53-split.service ]]; then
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
        systemctl daemon-reload >/dev/null 2>&1 || true
        systemctl enable ns-dns53-split >/dev/null 2>&1 || true
    fi
    echo "-- SlowDNS/NSDNS v81: demux + dns53-apply + restart berurutan + satu DNAT :5353 + probe tuple sama --"
    slowdns_repair_once
    if run_slowdns_probe; then
        ok "Probe SlowDNS/NSDNS lulus (SLOWDNS_PROBE_OK=$SLOWDNS_PROBE_OK NSDNS_PROBE_OK=$NSDNS_PROBE_OK SLOWDNS_RULES_OK=$SLOWDNS_RULES_OK SLOWDNS_DEMUX_OK=$SLOWDNS_DEMUX_OK)"
    else
        warn "Probe SlowDNS/NSDNS gagal; retry perbaikan sekali (dns53-apply + restart slowdns/nsdns + rules-apply) lalu probe ulang."
        slowdns_repair_once
        if run_slowdns_probe; then
            ok "Probe SlowDNS/NSDNS lulus sesudah retry perbaikan"
        else
            # v81: [SUKSES] hanya bila semua probe =1, termasuk di
            # VPS NAT. NAT (publik HTTP/HTTPS bukan 80/443) memang
            # tidak meneruskan UDP 53, jadi SlowDNS dari internet
            # tidak bisa di VPS itu; jelaskan, tetap gagal probe.
            _nat_http="$(grep '^NS_NAT_HTTP_PORT=' /etc/ns-panel/nat.conf 2>/dev/null | tail -n1 | cut -d= -f2)"
            _nat_https="$(grep '^NS_NAT_HTTPS_PORT=' /etc/ns-panel/nat.conf 2>/dev/null | tail -n1 | cut -d= -f2)"
            if [[ ( -n "$_nat_http" && "$_nat_http" != "80" ) || ( -n "$_nat_https" && "$_nat_https" != "443" ) ]]; then
                warn "VPS ini NAT (publik HTTP=${_nat_http:-80} HTTPS=${_nat_https:-443}); UDP 53 publik tidak diteruskan provider sehingga SlowDNS/NSDNS dari internet memang tidak bisa di VPS ini. Panel/web tetap terpasang, tetapi update TIDAK dinyatakan sukses."
            fi
            fail_add "probe SlowDNS/NSDNS gagal sesudah retry (SLOWDNS_PROBE_OK=${SLOWDNS_PROBE_OK:-?} NSDNS_PROBE_OK=${NSDNS_PROBE_OK:-?} SLOWDNS_RULES_OK=${SLOWDNS_RULES_OK:-?} SLOWDNS_DEMUX_OK=${SLOWDNS_DEMUX_OK:-?}, lihat /root/slowdns-probe.log dan /root/slowdns-rules.log)"
        fi
    fi
fi

# --- 6) Perbaiki A host + sertifikat (kasus A basi IP lama) ---------------
# Bila kredensial Cloudflare env tersedia (NS Installer mengirimnya):
# auto-pointing A host ke IP VPS ini lalu DNS-01. Tanpa kredensial,
# jangan prompt di tengah update -- arahkan ke menu fixcert.
CERT_OK=""; CERT_METHOD=""; HOST_A_POINTED=""
if [[ -z "$ROOT" && "${NS_CERT_SKIP:-0}" != "1" && -s /etc/xray/domain ]]; then
    _cert_domain="$(head -n1 /etc/xray/domain | tr -d '[:space:]')"
    if [[ "$_cert_domain" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]] \
       && [[ -f "$SBIN/ns-cert-lib" ]]; then
        echo "-- Sertifikat $_cert_domain: cek A record + terbitkan via DNS-01 bila kredensial ada --"
        # shellcheck disable=SC1091
        source "$SBIN/ns-cert-lib"
        if [[ -n "${CF_API_TOKEN:-${CLOUDFLARE_API_TOKEN:-}}" ]] \
           || { [[ -n "${CF_EMAIL:-${CLOUDFLARE_EMAIL:-}}" ]] && [[ -n "${CF_API_KEY:-${CLOUDFLARE_API_KEY:-}}" ]]; }; then
            NS_CERT_NO_CF_PROMPT=1 ns_cert_issue "$_cert_domain"
            _cert_rc=$?
            HOST_A_POINTED="$NS_CERT_POINTED"
            if [[ "$_cert_rc" == "0" ]] && ns_cert_install "$_cert_domain"; then
                CERT_OK=1; CERT_METHOD="$NS_CERT_METHOD"
                ok "Sertifikat $_cert_domain valid (metode $CERT_METHOD), A host -> $NS_CERT_IP"
                systemctl restart nginx haproxy xray >/dev/null 2>&1 || true
            else
                CERT_OK=0
                warn "Sertifikat $_cert_domain belum terbit (exit $_cert_rc). A host ter-pointing=$HOST_A_POINTED. Jalankan menu fixcert untuk mengulang."
            fi
        else
            CERT_OK=0
            echo "Kredensial Cloudflare tidak dikirim saat update ini; A host/sertifikat tidak diubah."
            echo "Bila sertifikat gagal karena A menunjuk IP lama, jalankan menu fixcert dan isi kredensial Cloudflare di sana."
        fi
    fi
fi

# --- 7) Web portal: listening + firewall + verifikasi lokal -------------
# Sertifikat valid tidak menjamin web bisa dibuka: HAProxy/nginx/
# portal harus listen dan firewall harus mengizinkan 80/443.
WEB_OK=""; WEB_HTTP=""; WEB_HTTPS=""; FIREWALL_OK=""; WS_OK=""; WS_PLAIN_PORT=""; WS_TLS_PORT=""
if [[ -z "$ROOT" && "${NS_WEB_SKIP:-0}" != "1" && -x "$SBIN/fixweb" ]]; then
    echo "-- Web portal: fixweb (config + firewall + restart + verifikasi) --"
    NS_WEB_PAYLOAD="$STAGE_DIR" bash "$SBIN/fixweb" | tee /root/fixweb.log
    _web_rc="${PIPESTATUS[0]}"
    WEB_OK="$(grep '^WEB_OK=' /root/fixweb.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    WEB_HTTP="$(grep '^WEB_HTTP=' /root/fixweb.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    WEB_HTTPS="$(grep '^WEB_HTTPS=' /root/fixweb.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    FIREWALL_OK="$(grep '^FIREWALL_OK=' /root/fixweb.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    WS_OK="$(grep '^WS_OK=' /root/fixweb.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    WS_PLAIN_PORT="$(grep '^WS_PLAIN_PORT=' /root/fixweb.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    WS_TLS_PORT="$(grep '^WS_TLS_PORT=' /root/fixweb.log 2>/dev/null | tail -n1 | cut -d= -f2)"
    if [[ "$WEB_OK" != "1" ]]; then
        fail_add "web portal belum menjawab lokal (WEB_OK=${WEB_OK:-?}, lihat /root/fixweb.log; jalankan menu fixweb)"
    elif [[ "$WS_OK" != "1" ]]; then
        fail_add "WebSocket belum upgrade 101 (WS_OK=${WS_OK:-?}, lihat /root/fixweb.log; cek systemctl status xray nginx)"
    else
        ok "Web portal + WebSocket menjawab lokal (http=$WEB_HTTP https=$WEB_HTTPS, WS polos port publik ${WS_PLAIN_PORT:-80}, WS TLS port publik ${WS_TLS_PORT:-443})"
    fi
elif [[ -n "$ROOT" ]]; then
    echo "-- Mode uji (NS_UPDATE_ROOT): fixweb dilewati --"
fi

echo ""
if [[ -z "$ROOT" && -s /etc/nsdns/nsdomain ]]; then
    printf 'NSDNS_NS=%s\n' "$(head -n1 /etc/nsdns/nsdomain | tr -d '[:space:]')"
    [[ -s /etc/nsdns/server.pub ]] && printf 'NSDNS_PUBKEY=%s\n' "$(head -n1 /etc/nsdns/server.pub | tr -d '[:space:]')"
    printf 'NSDNS_POINTED=%s\n' "${NSDNS_POINTED:-0}"
    echo "Akun SlowDNS/SSH lama langsung bisa memakai NS NSDNS di atas (tipe HC)."
    if [[ "${NSDNS_POINTED:-0}" != "1" && "$NSDNS_SKIPPED" != "1" ]]; then
        echo "Delegasi NS NSDNS belum terkonfirmasi ter-pointing dari server:"
        echo "  bila NS Installer sudah membuat record NS-nya, tidak ada yang perlu dilakukan;"
        echo "  bila belum, jalankan menu [05] opsi 15 (auto-pointing) atau buat record NS manual."
    fi
fi
# NSDNS_CORE selalu dicetak: dari log install, binary aktif, atau payload.
if [[ -z "${NSDNS_CORE:-}" && -z "$ROOT" && -x /opt/nsdns/nsdns-server ]]; then
    NSDNS_CORE="$(/opt/nsdns/nsdns-server -version 2>/dev/null || echo unknown)"
fi
if [[ -z "${NSDNS_CORE:-}" && -x "$STAGE_DIR/nsdns/nsdns-server" ]]; then
    NSDNS_CORE="$("$STAGE_DIR/nsdns/nsdns-server" -version 2>/dev/null || echo unknown)"
fi
printf 'ONERING_BUG=%s\n' "${ONERING_BUG_EFF:-(default: host-domain)}"
printf 'NSDNS_CORE=%s\n' "${NSDNS_CORE:-unknown}"
[[ -n "${NSDNS_LISTEN:-}" ]] && printf 'NSDNS_LISTEN=%s\n' "$NSDNS_LISTEN"
[[ -n "${NSDNS_BACKEND_OK:-}" ]] && printf 'NSDNS_BACKEND_OK=%s\n' "$NSDNS_BACKEND_OK"
[[ -n "${NSDNS_ZONE:-}" ]] && printf 'NSDNS_ZONE=%s\n' "$NSDNS_ZONE"
[[ -n "${NSDNS_MATERIAL_FRESH:-}" ]] && printf 'NSDNS_MATERIAL_FRESH=%s\n' "$NSDNS_MATERIAL_FRESH"
[[ -n "${NSDNS_AUTH_COMPAT:-}" ]] && printf 'NSDNS_AUTH_COMPAT=%s\n' "$NSDNS_AUTH_COMPAT"
[[ -n "$CERT_OK" ]] && printf 'CERT_OK=%s\nCERT_METHOD=%s\nHOST_A_POINTED=%s\n' "$CERT_OK" "${CERT_METHOD:-}" "${HOST_A_POINTED:-0}"
[[ -n "$WEB_OK" ]] && printf 'WEB_OK=%s\nWEB_HTTP=%s\nWEB_HTTPS=%s\nFIREWALL_OK=%s\n' "$WEB_OK" "${WEB_HTTP:-000}" "${WEB_HTTPS:-000}" "${FIREWALL_OK:-0}"
[[ -n "$WS_OK" ]] && printf 'WS_OK=%s\nWS_PLAIN_PORT=%s\nWS_TLS_PORT=%s\n' "$WS_OK" "${WS_PLAIN_PORT:-80}" "${WS_TLS_PORT:-443}"
[[ -n "${SLOWDNS_RULES_OK:-}" ]] && printf 'SLOWDNS_RULES_OK=%s\n' "$SLOWDNS_RULES_OK"
[[ -n "${SLOWDNS_PROBE_OK:-}" ]] && printf 'SLOWDNS_PROBE_OK=%s\n' "$SLOWDNS_PROBE_OK"
[[ -n "${NSDNS_PROBE_OK:-}" ]] && printf 'NSDNS_PROBE_OK=%s\n' "$NSDNS_PROBE_OK"
[[ -n "${SLOWDNS_DEMUX_OK:-}" ]] && printf 'SLOWDNS_DEMUX_OK=%s\n' "$SLOWDNS_DEMUX_OK"
[[ "${SLOWDNS_PROBE_NAT_SKIP:-0}" == "1" ]] && printf 'SLOWDNS_PROBE_NAT_SKIP=1\n'
if [[ -n "$FAILED" ]]; then
    echo "[SELESAI DENGAN PERINGATAN] Gagal:$FAILED"
    echo "File lama ada di $BACKUP_DIR untuk rollback manual."
    exit 1
fi
echo "[SUKSES] Update v81 selesai. Akun & konfigurasi lama tidak disentuh."
echo "Backup lama: $BACKUP_DIR"
