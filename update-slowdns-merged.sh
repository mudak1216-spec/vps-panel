#!/usr/bin/env bash
# update-slowdns-merged.sh -- update VPS panel v58.2+v11 ke SlowDNS MERGED v58.5.
#
# Dijalankan DI VPS (sebagai root) dari hasil ekstrak zip update ATAU dari
# folder vip/ hasil ekstrak zip panel v58.5 penuh:
#   bash update-slowdns-merged.sh
#
# Yang dilakukan (TANPA instal ulang penuh, TANPA menghapus akun):
#   1. Backup semua file SlowDNS lama ke /root/slowdns-merge-backup-<waktu>/
#      (kunci, domain, unit, binary, menu, helper).
#   2. Tentukan keempat nama domain (prioritas):
#      a. kontrak NS Installer /root/ns-installer-domains (bila ada),
#      b. discovery Cloudflare (record A + NS yang sudah menunjuk ke IP VPS),
#      c. tunnel-domain lama /etc/dnstt-1ftunnel/tunnel-domain (bila ada),
#      d. prompt manual (default = nama random baru di bawah zona Host).
#      TIDAK ADA lagi turunan nsx.<parent>/slow.<parent>.
#   3. Hentikan + hapus jalur v11 (dispatcher :53, dnstt-1ftunnel :5300
#      loopback, dnstt lama :53, net-hook NOTRACK) -- file dicadangkan dulu.
#   4. Pasang payload merged (binary sc-fast25, unit, aturan iptables,
#      menu baru, helper baru) lalu jalankan ns-slowdns-setup install.
#   5. KUNCI dnstt LAMA (/etc/slowdns/server.key) DIPAKAI ULANG -- akun yang
#      sudah dibuat (mis. "tes") tetap jalan TANPA ganti pubkey. Kunci HC
#      relay lama dipakai ulang bila ada, bila belum dibuat baru.
#   6. Verifikasi (ss + systemctl) + cetak info koneksi baru.
#
# Catatan: NS lama (mis. slow-oj3d...) PENSIUN -- setelah merge, NS tunnel
# adalah ns-xxxx (nama baru). Akun tetap sama (user/pass/pubkey sama),
# hanya NS di aplikasi 1FTunnel/HTTP Custom yang perlu diganti ke nama baru.
# Kredensial Cloudflare (bila dipakai discovery) ditanya saat jalan dan
# TIDAK disimpan.
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
# Payload: direktori script ini (zip update) ATAU subdir vip/ (zip panel penuh).
PAYLOAD=""
if [[ -d "$SCRIPT_DIR/slowdns-merged" ]]; then PAYLOAD="$SCRIPT_DIR";
elif [[ -d "$SCRIPT_DIR/vip/slowdns-merged" ]]; then PAYLOAD="$SCRIPT_DIR/vip";
else
    echo "Update gagal: folder slowdns-merged tidak ditemukan di $SCRIPT_DIR" >&2
    exit 1
fi
MENU_PAYLOAD="$PAYLOAD/menu"
HELPER_SRC="$PAYLOAD/web-portal/create-account"
DNS53_SRC="$PAYLOAD/media/ns-dns53-apply"

say()  { printf '%s\n' "$*"; }
warn() { printf 'PERINGATAN: %s\n' "$*" >&2; }
fail() { printf 'Update gagal: %s\n' "$1" >&2; exit "${2:-1}"; }
# shellcheck disable=SC1091
source "$PAYLOAD/slowdns-merged/cf-lib.sh"

[[ "${EUID}" -eq 0 ]] || fail 'Jalankan sebagai root.'
command -v systemctl >/dev/null 2>&1 || fail 'systemctl tidak ditemukan.'
command -v curl >/dev/null 2>&1 || fail 'curl tidak ditemukan.'
command -v jq >/dev/null 2>&1 || { say 'jq belum ada -- menginstal...'; apt-get install -y jq >/dev/null 2>&1 || fail 'jq tidak bisa diinstal.'; }

# --- 0. Guard: panel + SlowDNS lama/v11 harus ada ---------------------------
if [[ ! -s /etc/xray/domain && ! -d /root/vip ]]; then
    fail 'Panel NS TUNNELING VIP tidak terdeteksi (/etc/xray/domain kosong dan /root/vip tidak ada). Pasang panel dulu lewat setup.sh.'
fi
HAVE_OLD_KEY=0; HAVE_V11=0
[[ -s /etc/slowdns/server.key && -s /etc/slowdns/server.pub ]] && HAVE_OLD_KEY=1
[[ -d /etc/dnstt-1ftunnel || -f /etc/systemd/system/dnstt-1ftunnel.service || -f /etc/systemd/system/slowdns-dispatch.service ]] && HAVE_V11=1
if [[ "$HAVE_OLD_KEY" == "0" && "$HAVE_V11" == "0" && ! -s /etc/slowdns/nsdomain ]]; then
    fail 'SlowDNS lama tidak terdeteksi (tidak ada kunci /etc/slowdns/server.key maupun instalasi v11). Tidak ada yang di-upgrade.'
fi
say "Terdeteksi: kunci lama=$([ "$HAVE_OLD_KEY" == 1 ] && echo ya || echo tidak), v11=$([ "$HAVE_V11" == 1 ] && echo ya || echo tidak)."
OLD_PUB="$(head -n1 /etc/slowdns/server.pub 2>/dev/null | tr -d '[:space:]' || true)"
[[ -n "$OLD_PUB" ]] && say "Pubkey lama (akan dipakai ulang): $OLD_PUB"

# --- 1. Backup ---------------------------------------------------------------
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="/root/slowdns-merge-backup-$STAMP"
mkdir -p "$BACKUP"
say "Backup ke $BACKUP ..."
for f in /etc/slowdns/server.key /etc/slowdns/server.pub /etc/slowdns/nsdomain \
         /etc/slowdns/dnstt-server /etc/slowdns/multiplexer.py \
         /etc/slowdns-hc/server.key /etc/slowdns-hc/server.pub \
         /etc/xray/domain /etc/xray/dns /root/domain /root/nsdomain; do
    [[ -e "$f" ]] && cp -a --parents "$f" "$BACKUP/" 2>/dev/null || true
done
[[ -d /etc/dnstt-1ftunnel ]] && cp -a /etc/dnstt-1ftunnel "$BACKUP/" 2>/dev/null || true
for u in slowdns.service dnstt-1ftunnel.service slowdns-dispatch.service slowdns-hc.service slowdns-mux.service; do
    [[ -f "/etc/systemd/system/$u" ]] && cp -a "/etc/systemd/system/$u" "$BACKUP/" 2>/dev/null || true
done
for m in m-slowdns m-slowdns-1ftunnel addssh addslowdns trialslowdns trialws trialvless trialss trialtr cekakun addvless addws addtr menu pasangdomain update-menu ns-slowdns-display; do
    [[ -f "/usr/local/sbin/$m" ]] && cp -a "/usr/local/sbin/$m" "$BACKUP/" 2>/dev/null || true
done
[[ -f /usr/local/sbin/ns-tunneling-create-user ]] && cp -a /usr/local/sbin/ns-tunneling-create-user "$BACKUP/" 2>/dev/null || true
[[ -f /usr/local/sbin/ns-1ftunnel-slowdns-setup ]] && cp -a /usr/local/sbin/ns-1ftunnel-slowdns-setup "$BACKUP/" 2>/dev/null || true
[[ -f /usr/local/sbin/ns-dns53-apply ]] && cp -a /usr/local/sbin/ns-dns53-apply "$BACKUP/" 2>/dev/null || true
[[ -f /usr/local/bin/dnstt-1ftunnel ]] && cp -a /usr/local/bin/dnstt-1ftunnel "$BACKUP/" 2>/dev/null || true
[[ -d /usr/local/lib/ns-tunneling/slowdns-1ftunnel ]] && cp -a /usr/local/lib/ns-tunneling/slowdns-1ftunnel "$BACKUP/" 2>/dev/null || true
say 'Backup selesai.'

# --- 2. Tentukan keempat nama domain -----------------------------------------
HOST="$(head -n1 /etc/xray/domain 2>/dev/null | tr -d '[:space:]' || true)"
[[ -n "$HOST" ]] || fail 'Host VPS kosong (/etc/xray/domain). Isi dulu lewat menu PASANG DOMAIN.'
VPS_IP="$(pub_ip)"
[[ "$VPS_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail 'Tidak bisa menentukan IP publik VPS.'
say "Host VPS: $HOST (IP $VPS_IP)"
NS_TUNNEL=""; NS_HC=""; NS_XRAY=""

# 2a. Kontrak NS Installer (/root/ns-installer-domains, format KEY=VALUE).
CONTRACT="/root/ns-installer-domains"
if [[ -s "$CONTRACT" ]]; then
    say "Kontrak NS Installer ditemukan: $CONTRACT"
    # shellcheck disable=SC1090
    set -a; . "$CONTRACT" 2>/dev/null || true; set +a
    [[ -n "${HOST:-}" ]] && HOST="$HOST"
    NS_TUNNEL="${NS_TUNNEL:-}"; NS_HC="${NS_HC:-}"; NS_XRAY="${NS_XRAY:-}"
    # Nama kontrak bisa juga memakai prefix NS_INSTALLER_.
    [[ -z "$NS_TUNNEL" ]] && NS_TUNNEL="${NS_INSTALLER_NS_TUNNEL:-}"
    [[ -z "$NS_HC" ]] && NS_HC="${NS_INSTALLER_NS_HC:-}"
    [[ -z "$NS_XRAY" ]] && NS_XRAY="${NS_INSTALLER_NS_XRAY:-}"
    [[ -n "$NS_TUNNEL" ]] && say "  NS tunnel (kontrak): $NS_TUNNEL"
    [[ -n "$NS_HC" ]] && say "  NS HC (kontrak): $NS_HC"
    [[ -n "$NS_XRAY" ]] && say "  NS Xray (kontrak): $NS_XRAY"
fi

# 2b. Discovery Cloudflare (bila ada nama yang masih kosong).
if [[ -z "$NS_TUNNEL" || -z "$NS_HC" || -z "$NS_XRAY" ]]; then
    say 'Nama dari kontrak belum lengkap -- coba discovery dari Cloudflare.'
    say 'Kredensial ditanya saat jalan dan TIDAK disimpan.'
    if cf_have_creds || cf_prompt_creds; then
        ZONES=""; LZ_RC=0
        ZONES="$(cf_list_zones 2>/dev/null)"; LZ_RC=$?
        if [[ "$LZ_RC" == "0" && -n "$ZONES" ]]; then
            # Cari di tiap zona: A record Host VPS -> IP VPS, lalu NS record
            # yang menunjuk ke Host itu (klasifikasi by prefix). Hanya Host
            # dari /etc/xray/domain yang dipakai -- jangan campur host lain.
            while IFS= read -r zone; do
                [[ -z "$zone" ]] && continue
                cf_zone_lookup_for "$zone" || continue
                zid="$CF_ZONE_ID"
                host_ok=0
                while IFS=$'\t' read -r aname acontent; do
                    [[ "$aname" == "$HOST" && "$acontent" == "$VPS_IP" ]] && host_ok=1
                done < <(cf_list_records "$zid" A 2>/dev/null || true)
                [[ "$host_ok" == "1" ]] || continue
                while IFS=$'\t' read -r nsname nscontent; do
                    [[ "$nscontent" == "$HOST" ]] || continue
                    case "$nsname" in
                        ns-*)  [[ -z "$NS_TUNNEL" ]] && NS_TUNNEL="$nsname" ;;
                        slow-*) [[ -z "$NS_HC" ]] && NS_HC="$nsname" ;;
                        nsx-*) [[ -z "$NS_XRAY" ]] && NS_XRAY="$nsname" ;;
                    esac
                done < <(cf_list_records "$zid" NS 2>/dev/null || true)
                [[ -n "$NS_TUNNEL" || -n "$NS_HC" || -n "$NS_XRAY" ]] && break
            done <<< "$ZONES"
            [[ -n "$NS_TUNNEL" ]] && say "  NS tunnel (Cloudflare): $NS_TUNNEL"
            [[ -n "$NS_HC" ]] && say "  NS HC (Cloudflare): $NS_HC"
            [[ -n "$NS_XRAY" ]] && say "  NS Xray (Cloudflare): $NS_XRAY"
        else
            warn "Discovery Cloudflare gagal (${CF_LAST_ERROR:-tidak ada zona}). Lanjut ke fallback."
        fi
    else
        warn 'Kredensial Cloudflare tidak dimasukkan. Lanjut ke fallback.'
    fi
fi

# 2c. Fallback: tunnel-domain lama (bila pernah dipasang v11).
if [[ -z "$NS_TUNNEL" ]]; then
    old_tun="$(head -n1 /etc/dnstt-1ftunnel/tunnel-domain 2>/dev/null | tr -d '[:space:]' || true)"
    if [[ -n "$old_tun" ]]; then
        NS_TUNNEL="$old_tun"
        say "  NS tunnel (lama v11): $NS_TUNNEL"
    fi
fi

# 2d. Prompt manual untuk yang masih kosong (default = nama random baru).
ZONE="$(derive_zone "$HOST")"
if [[ -z "$NS_TUNNEL" ]]; then
    sug="ns-$(random_suffix).$ZONE"
    printf '  NS tunnel 1FTunnel [%s]: ' "$sug"
    read -r ans || true
    ans="$(trim_ws "$ans")"
    NS_TUNNEL="${ans:-$sug}"
fi
if [[ -z "$NS_HC" ]]; then
    sug="slow-$(random_suffix).$ZONE"
    printf '  NS HC (HTTP Custom) [%s]: ' "$sug"
    read -r ans || true
    ans="$(trim_ws "$ans")"
    NS_HC="${ans:-$sug}"
fi
if [[ -z "$NS_XRAY" ]]; then
    sug="nsx-$(random_suffix).$ZONE"
    printf '  NS Xray [%s]: ' "$sug"
    read -r ans || true
    ans="$(trim_ws "$ans")"
    NS_XRAY="${ans:-$sug}"
fi
for d in "$NS_TUNNEL" "$NS_HC" "$NS_XRAY"; do
    [[ "$d" =~ ^[A-Za-z0-9.-]+$ && "$d" == *.* && "$d" != .* && "$d" != *. && "$d" != *..* ]] \
        || fail "Nama domain tidak valid: $d"
done
say ''
say 'Domain yang akan dipakai:'
say "  Host      : $HOST"
say "  NS tunnel : $NS_TUNNEL"
say "  NS HC     : $NS_HC"
say "  NS Xray   : $NS_XRAY"
say ''

# --- 3. Hentikan + hapus jalur lama ------------------------------------------
say 'Menghentikan service SlowDNS lama...'
for svc in slowdns dnstt-1ftunnel slowdns-dispatch slowdns-hc; do
    systemctl stop "$svc" 2>/dev/null || true
done
# Net-hook NOTRACK (unit lama) harus dilepas dulu -- kalau tidak, REDIRECT
# :53 -> :5300 tidak pernah terpakai (NOTRACK melewati conntrack).
if [[ -x /etc/slowdns/slowdns-net-hook ]]; then
    PUBIP_OLD="$(head -n1 /etc/slowdns/dispatch-bind 2>/dev/null | tr -d '[:space:]' || true)"
    [[ -z "$PUBIP_OLD" ]] && PUBIP_OLD="$VPS_IP"
    /bin/bash /etc/slowdns/slowdns-net-hook stop "$PUBIP_OLD" 2>/dev/null || true
    say 'Aturan net-hook lama dilepas.'
fi
for svc in dnstt-1ftunnel slowdns-dispatch; do
    systemctl disable "$svc" 2>/dev/null || true
    rm -f "/etc/systemd/system/$svc.service"
done
rm -f /usr/local/bin/dnstt-1ftunnel /usr/local/sbin/ns-1ftunnel-slowdns-setup
rm -rf /etc/dnstt-1ftunnel /usr/local/lib/ns-tunneling/slowdns-1ftunnel
# Binary + unit lama (sudah dicadangkan) dihapus dari tempat terpasang.
rm -f /etc/slowdns/dnstt-server
systemctl daemon-reload
say 'Jalur v11/lama dihapus (cadangan ada di $BACKUP).'

# --- 4. Pasang payload merged -------------------------------------------------
say 'Memasang payload merged...'
install -d -o root -g root -m 0755 /usr/local/lib/ns-tunneling/slowdns-merged
cp -a "$PAYLOAD/slowdns-merged/." /usr/local/lib/ns-tunneling/slowdns-merged/
chmod 0755 /usr/local/lib/ns-tunneling/slowdns-merged/install-slowdns-merged
chmod 0755 /usr/local/lib/ns-tunneling/slowdns-merged/dnstt-server-linux-amd64 \
           /usr/local/lib/ns-tunneling/slowdns-merged/dnstt-server-linux-arm64 \
           /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-1ft-linux-amd64 \
           /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-1ft-linux-arm64 \
           /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-dark-linux-amd64 \
           /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-dark-linux-arm64 \
           /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-hc
chmod 0644 /usr/local/lib/ns-tunneling/slowdns-merged/SHA256SUMS \
           /usr/local/lib/ns-tunneling/slowdns-merged/BINARIES-README.txt \
           /usr/local/lib/ns-tunneling/slowdns-merged/cf-lib.sh \
           /usr/local/lib/ns-tunneling/slowdns-merged/slowdns.service \
           /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-1ft.service \
           /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-dark.service \
           /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-hc.service \
           /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-rules.service
install -o root -g root -m 0750 /usr/local/lib/ns-tunneling/slowdns-merged/install-slowdns-merged /usr/local/sbin/ns-slowdns-setup
# Simpan kontrak domain (bila ada) tetap di tempat; tulis juga env-nya ke
# file kontrak bila updater yang menentukan nama (supaya instal ulang
# setup.sh / NS Installer bisa membaca nama final yang sama).
{
    printf 'HOST=%s\n' "$HOST"
    printf 'NS_TUNNEL=%s\n' "$NS_TUNNEL"
    printf 'NS_HC=%s\n' "$NS_HC"
    printf 'NS_XRAY=%s\n' "$NS_XRAY"
} > /root/ns-installer-domains
chmod 0600 /root/ns-installer-domains
say 'Kontrak domain ditulis ke /root/ns-installer-domains (0600).'

# Menu + helper + aturan DNS baru (hanya file yang berubah di v58.5).
say 'Memasang menu + helper baru...'
for m in m-slowdns addssh addslowdns trialslowdns trialws trialvless trialss trialtr cekakun addvless addws addtr menu pasangdomain update-menu ns-slowdns-display; do
    if [[ -f "$MENU_PAYLOAD/$m" ]]; then
        install -o root -g root -m 0755 "$MENU_PAYLOAD/$m" "/usr/local/sbin/$m"
    else
        warn "File menu $m tidak ada di payload -- dilewati (pakai yang lama)."
    fi
done
rm -f /usr/local/sbin/m-slowdns-1ftunnel
if [[ -f "$HELPER_SRC" ]]; then
    install -o root -g root -m 0755 "$HELPER_SRC" /usr/local/sbin/ns-tunneling-create-user
else
    warn "Helper create-account tidak ada di payload -- helper lama dipertahankan (perlu patch manual, lihat MERGE_NOTES.md)."
fi
if [[ -f "$DNS53_SRC" ]]; then
    install -o root -g root -m 0755 "$DNS53_SRC" /usr/local/sbin/ns-dns53-apply
else
    warn "ns-dns53-apply baru tidak ada di payload -- aturan lama dipertahankan (REDIRECT bisa terhapus saat boot; lihat MERGE_NOTES.md)."
fi
systemctl daemon-reload

# --- 5. Jalankan installer merged ---------------------------------------------
say 'Menjalankan installer merged (kunci lama dipakai ulang)...'
export NS_MERGED_TUNNEL="$NS_TUNNEL" NS_MERGED_HC="$NS_HC" NS_MERGED_XRAY="$NS_XRAY"
if ! /usr/local/sbin/ns-slowdns-setup install; then
    fail "Installer merged gagal. Backup ada di $BACKUP. Periksa journalctl -u slowdns.service dan jalankan ulang update ini setelah diperbaiki."
fi

# --- 6. Verifikasi --------------------------------------------------------------
say ''
say 'Verifikasi setelah update:'
ok=1
if systemctl is-active --quiet slowdns.service; then say '  [OK] slowdns.service aktif'; else say '  [GAGAL] slowdns.service tidak aktif'; ok=0; fi
if systemctl is-active --quiet slowdns-hc.service; then say '  [OK] slowdns-hc.service aktif'; else say '  [GAGAL] slowdns-hc.service tidak aktif'; ok=0; fi
if systemctl is-active --quiet slowdns-mux.service; then say '  [OK] slowdns-mux.service aktif'; else say '  [GAGAL] slowdns-mux.service tidak aktif'; ok=0; fi
if ss -H -uln "sport = :5300" 2>/dev/null | grep -q '\(\*\|0\.0\.0\.0\):5300'; then say '  [OK] dnstt mendengarkan *:5300 (semua interface)'; else say '  [GAGAL] dnstt TIDAK mendengarkan *:5300'; ok=0; fi
if ss -H -uln "sport = :5301" 2>/dev/null | grep -q .; then say '  [GAGAL] masih ada listener :5301 (jalur lama belum mati)'; ok=0; else say '  [OK] tidak ada listener :5301'; fi
if [[ -f /etc/systemd/system/dnstt-1ftunnel.service || -f /etc/systemd/system/slowdns-dispatch.service ]]; then say '  [GAGAL] unit v11 masih ada'; ok=0; else say '  [OK] unit v11 sudah dihapus'; fi
# v58.5-fix: REDIRECT tinggal di chain SLOWDNS_MERGED (PREROUTING hanya
# jump ke chain); pola lama tidak pernah cocok di iptables -S.
if iptables -t nat -S SLOWDNS_MERGED 2>/dev/null | grep -qE 'dport 53.*DNAT.*127.0.0.1:5300' && iptables -t nat -S PREROUTING 2>/dev/null | grep -q 'SLOWDNS_MERGED'; then say '  [OK] DNAT :53 -> 127.0.0.1:5300 terpasang'; else say '  [GAGAL] DNAT :53 -> 127.0.0.1:5300 tidak ada'; ok=0; fi
NEW_PUB="$(head -n1 /etc/slowdns/server.pub 2>/dev/null | tr -d '[:space:]' || true)"
if [[ -n "$OLD_PUB" ]]; then
    if [[ "$NEW_PUB" == "$OLD_PUB" ]]; then say '  [OK] pubkey dnstt SAMA dengan sebelum update (akun lama tetap jalan)'; else say '  [GAGAL] pubkey dnstt BERUBAH -- akun lama harus ganti pubkey!'; ok=0; fi
fi
if [[ "$ok" == "0" ]]; then
    fail "Verifikasi menemukan masalah (lihat [GAGAL] di atas). Backup ada di $BACKUP. Jangan reboot dulu sebelum diperbaiki."
fi
say ''
say 'UPDATE SELESAI -- SlowDNS merged v58.5 aktif.'
say "  NS 1FTunnel : $NS_TUNNEL  (pubkey sama seperti sebelumnya)"
say "  NS HC       : $NS_HC"
say "  NS Xray     : $NS_XRAY"
say '  NS lama pensiun -- ganti NS di aplikasi 1FTunnel/HTTP Custom ke nama baru di atas.'
say '  Akun (user/pass) TIDAK berubah. Cek: menu [05] opsi 11 (Cek Akun Slowdns).'
say "  Backup file lama: $BACKUP"
say ''
printf 'Reboot VPS sekarang untuk memastikan semua service naik saat boot? [y/N]: '
ans=""
read -r -t 30 ans || true
if [[ "$ans" == "y" || "$ans" == "Y" ]]; then
    say 'Reboot...'
    sleep 2
    reboot
else
    say 'Tidak reboot. Service sudah jalan; reboot manual bila mau tes boot.'
fi
