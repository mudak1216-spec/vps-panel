#!/bin/bash
# install-nsdns.sh -- pasang NSDNS (SlowDNS gaya HC, root sendiri) di
# samping SlowDNS merged yang sudah ada (panel v81).
#   dnstt merged tetap :5300, nsdns-server :15354, SATU DNAT UDP 53
#   -> ns-dns-demux 127.0.0.1:5353 (routing per paket QNAME: apex
#   NOERROR inline, nsinject- -> NSDNS :15354 saat engine legacy
#   (default) atau slowdns-dark :5302 Dark VPN Only saat engine
#   dark1f, HC -> :5300, 1FTunnel/Xray -> :5301). Demux
#   dipasang+enable TANPA SYARAT di awal skrip ini, terpisah dari
#   material NSDNS, supaya kegagalan NSDNS tidak pernah meninggalkan
#   DNAT ke port kosong (blackhole UDP53 VPS fresh p9kp di v80).
#   Material NSDNS yang belum ada dibuat FRESH di VPS ini oleh
#   nsdns/nsdns-keygen.py (stdlib python3); paket zip tidak membawa
#   secret apa pun. Material lama yang sudah terpasang dipertahankan.
# Backend stream = multiplexer lama 127.0.0.1:10053 (SSH + Xray),
# jadi akun SSH/SlowDNS yang sama langsung bisa dipakai.
#
# Pakai:  bash install-nsdns.sh [domain-ns]   (default: nsinject-XXXX.<domain VPS>)
#         bash install-nsdns.sh uninstall
#
# Kontrak NS Installer (auto-pointing end-to-end, v62):
#   Domain : argumen > env SLOWDNS_NSDNS_DOMAIN (alias NSDNS_DOMAIN,
#            NS_INSTALLER_NS_NSDNS) > NSDNS_RANDOMIZE=1 (input kosong
#            dari menu: nsinject-xx.<zona> acak pendek BARU) >
#            /etc/nsdns/nsdomain lama (update internal, idempotent) >
#            nsinject-xx.<zona> acak. Nama WAJIB label pertama
#            nsinject-XXXX; APK yang membuat record NS sendiri harus
#            mengirim nama yang sama persis lewat env di atas.
#   Cloudflare (server yang pointing): CF_API_TOKEN, atau CF_EMAIL +
#            CF_API_KEY (alias CLOUDFLARE_*; CF_AUTH_MODE=token|key
#            opsional). Tanpa kredensial + tanpa terminal, delegasi
#            manual; NSDNS_NO_CF_PROMPT=1 melarang prompt kredensial
#            (dipakai setup.sh: auto-point merged sesudahnya yang
#            menanyakan kredensial sekali untuk semua domain).
#   Keluaran mesin di akhir: NSDNS_NS= / NSDNS_PUBKEY= / NSDNS_POINTED=0|1
#            / NSDNS_ACTIVE=0|1 / NSDNS_CORE= / NSDNS_LISTEN=0|1 /
#            NSDNS_BACKEND_OK=0|1 (v77: poll frame valid ke 127.0.0.1:15354
#            dijawab NOERROR) / NSDNS_ZONE=0|1 (v73). Exit non-zero bila
#            service/routing/backend gagal; kegagalan mencetak
#            journalctl -u nsdns + unit (tanpa secret) untuk diagnosis.
set -euo pipefail

VIP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Bila dijalankan sebagai /usr/local/sbin/ns-nsdns-setup (pasangdomain/
# menu), payload TIDAK ada di /usr/local/sbin/nsdns -- pakai staging
# panel-vip. Tanpa ini: "payload tidak lengkap: /usr/local/sbin/nsdns/
# nsdns-server tidak ada".
if [[ ! -s "$VIP_DIR/nsdns/nsdns.service" && -s /usr/local/lib/ns-tunneling/panel-vip/nsdns/nsdns.service ]]; then
    VIP_DIR=/usr/local/lib/ns-tunneling/panel-vip
fi
SRC="$VIP_DIR/nsdns"
ETC_NSDNS=/etc/nsdns
OPT_NSDNS=/opt/nsdns
NSDNS_PORT=15354

say() { printf '%s\n' "$*"; }
die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

[[ "$(id -u)" == "0" ]] || die "jalankan sebagai root"

if [[ "${1:-}" == "uninstall" ]]; then
    systemctl disable --now nsdns.service 2>/dev/null || true
    rm -f /etc/systemd/system/nsdns.service
    systemctl daemon-reload 2>/dev/null || true
    # Hapus penanda domain supaya rules-apply tidak memasang aturan NSDNS,
    # lalu terapkan ulang aturan lama (DNAT 53 -> 127.0.0.1:5300 saja).
    rm -f "$ETC_NSDNS/nsdomain"
    if [[ -x /usr/local/sbin/ns-slowdns-rules-apply ]]; then
        /usr/local/sbin/ns-slowdns-rules-apply apply || true
    fi
    say "NSDNS dilepas (aturan zone/routing NSDNS ikut dibersihkan rules-apply). SlowDNS lama tidak diubah. Material di $OPT_NSDNS dan sysctl 99-ns-slowdns.conf dibiarkan (sysctl juga menguntungkan SlowDNS standar; hapus manual bila mau)."
    exit 0
fi

# v85: binary server NSDNS core v4 dari paket nsdns-full pemilik,
# dipilih sesuai arsitektur (amd64/arm64).
case "$(uname -m)" in
    x86_64|amd64) NSDNS_BIN="nsdns-server" ;;
    aarch64|arm64) NSDNS_BIN="nsdns-server-arm64" ;;
    *) die "arsitektur $(uname -m) tidak didukung NSDNS" ;;
esac
# Payload hilang (staging kosong/rusak): unduh dari repo vps-panel
# ke staging, jangan langsung die. Binary terpasang di /opt/nsdns
# juga dipakai bila unduhan gagal.
for f in "$NSDNS_BIN" nsdns.service nsdns-keygen.py; do
    if [[ ! -s "$SRC/$f" ]]; then
        install -d -o root -g root -m 0700 /usr/local/lib/ns-tunneling/panel-vip/nsdns 2>/dev/null || true
        curl -fsSL --max-time 120 \
            "https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/nsdns/$f" \
            -o "/usr/local/lib/ns-tunneling/panel-vip/nsdns/$f" 2>/dev/null || true
        if [[ -s "/usr/local/lib/ns-tunneling/panel-vip/nsdns/$f" ]]; then
            VIP_DIR=/usr/local/lib/ns-tunneling/panel-vip
            SRC="$VIP_DIR/nsdns"
        fi
    fi
done
if [[ ! -s "$SRC/$NSDNS_BIN" && -s /opt/nsdns/nsdns-server ]]; then
    install -d -o root -g root -m 0700 /usr/local/lib/ns-tunneling/panel-vip/nsdns 2>/dev/null || true
    install -o root -g root -m 0755 /opt/nsdns/nsdns-server \
        "/usr/local/lib/ns-tunneling/panel-vip/nsdns/$NSDNS_BIN" 2>/dev/null || true
    [[ -s "/usr/local/lib/ns-tunneling/panel-vip/nsdns/$NSDNS_BIN" ]] && { VIP_DIR=/usr/local/lib/ns-tunneling/panel-vip; SRC="$VIP_DIR/nsdns"; }
fi
for f in "$NSDNS_BIN" nsdns.service; do
    [[ -s "$SRC/$f" ]] || die "payload tidak lengkap: $SRC/$f tidak ada (unduh dari repo gagal; jalankan Update Script dari menu Extras lalu ulangi)"
done

# --- v81: demux dipasang+enable TANPA SYARAT, sebelum material -------
# Akar blackhole p9kp v80: skrip ini die di cek material SEBELUM blok
# pasang demux, lalu rules-apply tetap DNAT UDP53 -> :5353 kosong.
# Sekarang demux dipasang pertama, apa pun hasil NSDNS sesudahnya.
NSDNS_DEMUX_OK=0
udp_listen_port() {
    python3 - "$1" <<'PYEOF' 2>/dev/null
import sys
port = "%04X" % int(sys.argv[1])
for path in ("/proc/net/udp", "/proc/net/udp6"):
    try:
        lines = open(path).read().splitlines()[1:]
    except OSError:
        continue
    for line in lines:
        f = line.split()
        if len(f) > 3 and f[1].rsplit(":", 1)[-1] == port and f[3] == "07":
            sys.exit(0)
sys.exit(1)
PYEOF
}
install_demux_now() {
    local _arch="" _cand _src_bin="" _src_unit=""
    case "$(uname -m)" in
        x86_64|amd64) _arch=amd64 ;;
        aarch64|arm64) _arch=arm64 ;;
        *) say "[GAGAL] arsitektur $(uname -m) tidak punya binary ns-dns-demux."; return 1 ;;
    esac
    for _cand in "$VIP_DIR/media" /usr/local/lib/ns-tunneling/panel-vip/media; do
        if [[ -s "$_cand/ns-dns-demux-linux-$_arch" && -s "$_cand/ns-dns-demux.service" ]]; then
            _src_bin="$_cand/ns-dns-demux-linux-$_arch"
            _src_unit="$_cand/ns-dns-demux.service"
            break
        fi
    done
    if [[ -n "$_src_bin" ]]; then
        install -o root -g root -m 0755 "$_src_bin" /usr/local/sbin/ns-dns-demux || return 1
        install -o root -g root -m 0644 "$_src_unit" /etc/systemd/system/ns-dns-demux.service || return 1
    elif [[ ! -x /usr/local/sbin/ns-dns-demux || ! -f /etc/systemd/system/ns-dns-demux.service ]]; then
        say "[GAGAL] payload ns-dns-demux tidak ditemukan di $VIP_DIR/media maupun staging; demux tidak bisa dipasang."
        return 1
    fi
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable ns-dns-demux.service >/dev/null 2>&1 || true
    systemctl restart ns-dns-demux.service >/dev/null 2>&1 \
        || systemctl start ns-dns-demux.service >/dev/null 2>&1 || true
    systemctl disable --now ns-dns-apex.service >/dev/null 2>&1 || true
    local _i
    for _i in 1 2 3 4 5; do
        if udp_listen_port 5353; then
            NSDNS_DEMUX_OK=1
            say "[OK] ns-dns-demux aktif + listen UDP :5353 (dipasang tanpa syarat, terpisah dari NSDNS)"
            return 0
        fi
        sleep 1
    done
    NSDNS_DEMUX_OK=0
    say "[GAGAL] ns-dns-demux tidak listen UDP :5353; cek: systemctl status ns-dns-demux; journalctl -u ns-dns-demux -n 50"
    return 1
}
install_demux_now || die "ns-dns-demux gagal dipasang/dijalankan; NSDNS dibatalkan supaya DNAT UDP53 tidak blackhole"

# --- v81: material NSDNS -------------------------------------------------
# Paket v81 tidak membawa secret. Urutan: material payload (paket lama)
# > material terpasang di $OPT_NSDNS (dipertahankan apa adanya) >
# keygen fresh di VPS ini (nsdns-keygen.py, stdlib). Material fresh =
# root baru; client-material pasangannya disimpan 0600 di $OPT_NSDNS.
# APK sekarang membawa client material root lama, jadi NSDNS_AUTH_COMPAT
# dilaporkan apa adanya (1 hanya bila root_pub material = root lama).
NSDNS_LEGACY_ROOT_PUB="c5dd079c13650bcb0a1c60ec479d9ec47ae3c3de4dedb186db1e469b9dfc0365"
NSDNS_MATERIAL_FRESH=0
find_keygen() {
    local _cand
    for _cand in "$SRC/nsdns-keygen.py" "$VIP_DIR/nsdns/nsdns-keygen.py" \
                 /usr/local/lib/ns-tunneling/panel-vip/nsdns/nsdns-keygen.py \
                 /usr/local/sbin/nsdns-keygen.py; do
        [[ -s "$_cand" ]] && { printf '%s' "$_cand"; return 0; }
    done
    return 1
}
run_keygen() { # argumen diteruskan ke nsdns-keygen.py
    local _kg
    _kg="$(find_keygen)" || die "nsdns-keygen.py tidak ditemukan di payload/staging; material fresh tidak bisa dibuat"
    install -d -o root -g root -m 0700 "$OPT_NSDNS" "$ETC_NSDNS"
    python3 "$_kg" --out-dir "$OPT_NSDNS" "$@" \
        || die "keygen material NSDNS fresh gagal (lihat pesan di atas)"
}
NSDNS_MATERIAL_SRC=""
if [[ -s "$SRC/server-material.json" && -s "$SRC/server-noise.key" ]]; then
    NSDNS_MATERIAL_SRC="$SRC"
    say "[OK] material NSDNS dari payload dipakai (paket instal lama)"
elif [[ -s "$OPT_NSDNS/server-material.json" && -s "$OPT_NSDNS/server-noise.key" ]]; then
    NSDNS_MATERIAL_SRC="$OPT_NSDNS"
    say "[OK] material NSDNS lama dipertahankan (paket v81 tanpa secret, akun/pubkey tidak berubah)"
elif [[ ! -s "$OPT_NSDNS/server-material.json" && ! -s "$OPT_NSDNS/server-noise.key" ]]; then
    say "[INFO] material NSDNS belum ada di VPS ini; membuat material FRESH di VPS (keygen lokal, tanpa secret dari zip)..."
    run_keygen
    NSDNS_MATERIAL_FRESH=1
    NSDNS_MATERIAL_SRC="$OPT_NSDNS"
elif [[ -s "$OPT_NSDNS/server-material.json" ]]; then
    say "PERINGATAN: server-material.json ada tetapi server-noise.key hilang; membuat Noise keypair fresh (pubkey NSDNS BERUBAH, akun lama harus memakai pubkey baru)."
    run_keygen --noise-only
    NSDNS_MATERIAL_SRC="$OPT_NSDNS"
else
    say "PERINGATAN: server-noise.key ada tetapi server-material.json hilang; membuat material fresh (root baru, pubkey Noise dipertahankan)."
    run_keygen --material-only
    NSDNS_MATERIAL_FRESH=1
    NSDNS_MATERIAL_SRC="$OPT_NSDNS"
fi
[[ -s "$OPT_NSDNS/server-material.json" || -s "$NSDNS_MATERIAL_SRC/server-material.json" ]] \
    || die "material NSDNS tetap tidak ada sesudah keygen"
NSDNS_ROOT_PUB="$(grep -oE '"root_pub"[[:space:]]*:[[:space:]]*"[0-9a-fA-F]+"' "$NSDNS_MATERIAL_SRC/server-material.json" 2>/dev/null | head -n1 | grep -oE '[0-9a-fA-F]{64}' | tr '[:upper:]' '[:lower:]')"
NSDNS_AUTH_COMPAT=0
[[ "$NSDNS_ROOT_PUB" == "$NSDNS_LEGACY_ROOT_PUB" ]] && NSDNS_AUTH_COMPAT=1
if [[ "$NSDNS_MATERIAL_FRESH" == "1" ]]; then
    say "PERINGATAN: material NSDNS FRESH (root baru) dibuat di VPS ini. Apex+poll akan NOERROR, tetapi APK NS Inject/Tunnel Pro sekarang membawa client material root lama sehingga auth HC NSDNS dari APK sekarang TIDAK cocok dengan root fresh ini (NSDNS_AUTH_COMPAT=0). Client material pasangan root fresh ada di $OPT_NSDNS/client-material.json (0600, rahasia). Agar APK sekarang langsung bisa HC, salin material lama root lama ke $OPT_NSDNS dari VPS lama lalu jalankan ulang installer ini."
fi

# Domain NS: argumen > env NS Installer > NSDNS_RANDOMIZE=1 (kosong
# dari menu = acak pendek baru) > file lama (update internal) > baru.
NS_DOMAIN="${1:-}"
[[ -z "$NS_DOMAIN" ]] && NS_DOMAIN="${SLOWDNS_NSDNS_DOMAIN:-${NSDNS_DOMAIN:-${NS_INSTALLER_NS_NSDNS:-}}}"
NS_DOMAIN="$(printf '%s' "$NS_DOMAIN" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
NS_DOMAIN="${NS_DOMAIN%.}"
_OLD_NSDNS=""
[[ -s "$ETC_NSDNS/nsdomain" ]] && _OLD_NSDNS="$(head -n1 "$ETC_NSDNS/nsdomain" | tr -d '[:space:]')"
if [[ -z "$NS_DOMAIN" && "${NSDNS_RANDOMIZE:-0}" != "1" && -n "$_OLD_NSDNS" ]]; then
    NS_DOMAIN="$_OLD_NSDNS"
fi
if [[ -z "$NS_DOMAIN" ]]; then
    ZONE=""
    [[ -s /etc/xray/domain ]] && ZONE="$(head -n1 /etc/xray/domain | tr -d '[:space:]')"
    # Zona dari host (buang label host) atau dari nama lama bersarang
    # nsinject-xx.<host>.<zona> bila host belum ada.
    if [[ -n "$ZONE" && "$ZONE" == *.* ]]; then
        ZONE="${ZONE#*.}"
    elif [[ -n "$_OLD_NSDNS" && "$_OLD_NSDNS" == *.*.* ]]; then
        ZONE="${_OLD_NSDNS#*.}"
        [[ "$ZONE" == *.*.* ]] && ZONE="${ZONE#*.}"
    fi
    [[ -n "$ZONE" ]] || die "domain VPS tidak ditemukan di /etc/xray/domain; beri argumen: bash install-nsdns.sh nsinject-xx.domainmu"
    # NS langsung di bawah zona, suffix 2 -- total panjang minimal.
    # Acak ulang sampai beda dari nama lama.
    for _try in 1 2 3 4 5 6 7 8 9 10; do
        SUFFIX="$(tr -dc 'a-z0-9' </dev/urandom | head -c2 || true)"
        [[ -n "$SUFFIX" ]] || SUFFIX="n$_try"
        NS_DOMAIN="nsinject-${SUFFIX}.${ZONE}"
        [[ "$NS_DOMAIN" != "$_OLD_NSDNS" ]] && break
    done
    say "[INFO] NS NSDNS acak pendek baru: $NS_DOMAIN (lama: ${_OLD_NSDNS:-tidak ada})"
fi
if [[ ! "$NS_DOMAIN" =~ ^nsinject-[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]]; then
    die "domain NS harus hostname berlabel pertama nsinject-XXXX (untuk routing demux per suffix NS), contoh: nsinject-ab12.domainmu"
fi
# NS NSDNS wajib terpisah dari NS 1FTunnel/HC/Xray/Host: satu NS tidak
# bisa melayani dua handshake (query DNS antar-mesin sama persis,
# server hanya bisa membedakan dari suffix NS sebelum handshake).
for _other in "1FTunnel:/etc/slowdns/nsdomain" "HC:/etc/slowdns/hc-domain" \
              "Xray:/etc/slowdns/xray-domain" "Host:/etc/xray/domain"; do
    _role="${_other%%:*}"; _file="${_other#*:}"
    _name=""
    [[ -s "$_file" ]] && _name="$(head -n1 "$_file" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
    if [[ -n "$_name" && "$_name" == "$NS_DOMAIN" ]]; then
        die "NS NSDNS sama dengan NS $_role ($NS_DOMAIN). Satu NS tidak bisa melayani dua handshake/mesin; buat NS NSDNS terpisah (menu SlowDNS opsi 21, kosongkan = acak pendek baru)."
    fi
done

# --- v73: sysctl buffer UDP + conntrack ---------------------------------
# NSDNS menerima burst query resolver (poll+ACK+data, ratusan qps) di
# satu socket UDP tanpa SetReadBuffer di binary, jadi buffer kernel
# bawaan (rmem_default ~208KB) mudah overflow dan query dibuang diam-
# diam -> retransmit KCP -> antre/reconnect. SlowDNS standar terbantu
# record-queue 2048 di binary-nya; NSDNS tidak punya itu. Naikkan
# (raise-only, tidak pernah menurunkan nilai VPS yang sudah lebih
# besar) buffer UDP + batas conntrack + somaxconn, persist di
# sysctl.d dan terapkan sekarang. Socket baru mewarisi rmem_default,
# jadi perubahan sysctl menandai NSDNS perlu restart sekali.
SYSCTL_FILE=/etc/sysctl.d/99-ns-slowdns.conf
SYSCTL_CHANGED=0
apply_sysctl() {
    local tmp cur key want
    tmp="$(mktemp)" || return 0
    {
        printf '# NS SlowDNS/NSDNS (panel v74): buffer UDP burst resolver + conntrack.\n'
        for spec in "net.core.rmem_max 4194304" "net.core.wmem_max 4194304" \
                    "net.core.rmem_default 1048576" "net.core.wmem_default 1048576" \
                    "net.core.somaxconn 4096" \
                    "net.netfilter.nf_conntrack_max 262144" \
                    "net.ipv4.conf.all.route_localnet 1"; do
            key="${spec% *}"; want="${spec#* }"
            cur="$(sysctl -n "$key" 2>/dev/null || echo '')"
            [[ "$cur" =~ ^[0-9]+$ ]] || continue
            (( cur > want )) && want="$cur"
            printf '%s = %s\n' "$key" "$want"
        done
    } > "$tmp"
    if [[ -f "$SYSCTL_FILE" ]] && cmp -s "$tmp" "$SYSCTL_FILE"; then
        rm -f "$tmp"
    else
        install -d -o root -g root -m 0755 /etc/sysctl.d 2>/dev/null || true
        if install -o root -g root -m 0644 "$tmp" "$SYSCTL_FILE" 2>/dev/null; then
            SYSCTL_CHANGED=1
            say "[OK] sysctl SlowDNS/NSDNS ditulis ke $SYSCTL_FILE (buffer UDP + conntrack, raise-only)"
        else
            say "PERINGATAN: gagal menulis $SYSCTL_FILE; buffer UDP tetap bawaan kernel."
        fi
        rm -f "$tmp"
    fi
    # Terapkan sekarang juga (per-key, kegagalan satu key tidak fatal).
    if [[ -f "$SYSCTL_FILE" ]]; then
        while IFS='=' read -r _k _v; do
            _k="$(printf '%s' "$_k" | tr -d '[:space:]')"
            _v="$(printf '%s' "$_v" | tr -d '[:space:]')"
            [[ "$_k" == net.* && "$_v" =~ ^[0-9]+$ ]] || continue
            sysctl -w "$_k=$_v" >/dev/null 2>&1 || true
        done < "$SYSCTL_FILE"
    fi
}
apply_sysctl

mkdir -p "$OPT_NSDNS" "$ETC_NSDNS"
# v73: deteksi perubahan SEBELUM menimpa, supaya restart hanya terjadi
# bila binary/material/unit/sysctl benar-benar berubah (restart mux/
# nsdns memutus semua sesi SlowDNS yang sedang jalan; update ulang
# tanpa perubahan tidak boleh memutus sesi pengguna).
NSDNS_CHANGED=0
[[ "$SYSCTL_CHANGED" == "1" ]] && NSDNS_CHANGED=1
cmp -s "$SRC/$NSDNS_BIN" "$OPT_NSDNS/nsdns-server" 2>/dev/null || NSDNS_CHANGED=1
if [[ "$NSDNS_MATERIAL_SRC" != "$OPT_NSDNS" ]]; then
    cmp -s "$NSDNS_MATERIAL_SRC/server-material.json" "$OPT_NSDNS/server-material.json" 2>/dev/null || NSDNS_CHANGED=1
    cmp -s "$NSDNS_MATERIAL_SRC/server-noise.key" "$OPT_NSDNS/server-noise.key" 2>/dev/null || NSDNS_CHANGED=1
fi
_UNIT_TMP="$(mktemp)"
_NS_HOST=""
[[ -s /etc/xray/domain ]] && _NS_HOST="$(head -n1 /etc/xray/domain | tr -d '[:space:]')"
[[ "$_NS_HOST" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]] || _NS_HOST="$NS_DOMAIN"
sed -e "s|__NSDNS_DOMAIN__|$NS_DOMAIN|g" -e "s|__NSDNS_HOST__|$_NS_HOST|g" "$SRC/nsdns.service" > "$_UNIT_TMP"
cmp -s "$_UNIT_TMP" /etc/systemd/system/nsdns.service 2>/dev/null || NSDNS_CHANGED=1
install -o root -g root -m 0755 "$SRC/$NSDNS_BIN" "$OPT_NSDNS/nsdns-server"
if [[ "$NSDNS_MATERIAL_SRC" != "$OPT_NSDNS" ]]; then
    install -o root -g root -m 0600 "$NSDNS_MATERIAL_SRC/server-material.json" "$OPT_NSDNS/server-material.json"
    install -o root -g root -m 0600 "$NSDNS_MATERIAL_SRC/server-noise.key" "$OPT_NSDNS/server-noise.key"
fi
chmod 0600 "$OPT_NSDNS/server-material.json" "$OPT_NSDNS/server-noise.key" 2>/dev/null || true
if [[ -s "$OPT_NSDNS/server-pubkey.txt" ]]; then
    install -o root -g root -m 0644 "$OPT_NSDNS/server-pubkey.txt" "$ETC_NSDNS/server.pub"
elif [[ -s "$SRC/server-pubkey.txt" ]]; then
    install -o root -g root -m 0644 "$SRC/server-pubkey.txt" "$ETC_NSDNS/server.pub"
elif [[ ! -s "$ETC_NSDNS/server.pub" ]]; then
    # Turunkan pubkey dari Noise private key yang terpasang (keygen
    # --pubkey-from-noise); pubkey bukan secret, private tidak dicetak.
    _kg="$(find_keygen)" || die "pubkey NSDNS tidak ada dan nsdns-keygen.py tidak ditemukan untuk menurunkannya"
    python3 "$_kg" --pubkey-from-noise "$OPT_NSDNS/server-noise.key" > "$ETC_NSDNS/server.pub" \
        || die "gagal menurunkan pubkey NSDNS dari server-noise.key"
    chmod 0644 "$ETC_NSDNS/server.pub"
fi
printf '%s\n' "$NS_DOMAIN" > "$ETC_NSDNS/nsdomain"
chmod 0644 "$ETC_NSDNS/nsdomain" "$ETC_NSDNS/server.pub"

install -o root -g root -m 0644 "$_UNIT_TMP" /etc/systemd/system/nsdns.service
rm -f "$_UNIT_TMP"

# Pasang rules-apply + display helper versi baru (mengenal NSDNS) bila ada
# di pohon vip ini; versi lama di VPS tidak ditimpa bila file tidak ada.
if [[ -f "$VIP_DIR/slowdns-merged/ns-slowdns-rules-apply" ]]; then
    install -o root -g root -m 0755 "$VIP_DIR/slowdns-merged/ns-slowdns-rules-apply" /usr/local/sbin/ns-slowdns-rules-apply
fi
# v76/v77: probe DNS nyata (v77: poll NSDNS valid) + dns53-apply ikut terpasang supaya
# jalur update NSDNS-saja tidak meninggalkan OUTPUT UDP redirect lama.
if [[ -f "$VIP_DIR/media/ns-slowdns-probe" ]]; then
    install -o root -g root -m 0755 "$VIP_DIR/media/ns-slowdns-probe" /usr/local/sbin/ns-slowdns-probe
fi
if [[ -f "$VIP_DIR/media/ns-dns53-apply" ]]; then
    install -o root -g root -m 0755 "$VIP_DIR/media/ns-dns53-apply" /usr/local/sbin/ns-dns53-apply
fi
# v81: demux sudah dipasang+enable tanpa syarat di awal skrip
# (install_demux_now sebelum cek material). Di sini hanya pastikan
# masih listen sebelum rules-apply memasang DNAT ke :5353.
if ! udp_listen_port 5353; then
    install_demux_now || die "ns-dns-demux tidak listen :5353; DNAT UDP53 dibatalkan supaya tidak blackhole"
fi
if [[ -f "$VIP_DIR/menu/ns-slowdns-display" ]]; then
    install -o root -g root -m 0755 "$VIP_DIR/menu/ns-slowdns-display" /usr/local/sbin/ns-slowdns-display
fi
# Simpan payload di VPS supaya menu [05] opsi 21 / update berikutnya bisa
# memasang ulang NSDNS tanpa zip panel. Folder 0700: berisi material server.
STAGE_DIR=/usr/local/lib/ns-tunneling/panel-vip
if [[ "$VIP_DIR" != "$STAGE_DIR" ]]; then
    install -d -o root -g root -m 0700 "$STAGE_DIR" "$STAGE_DIR/nsdns" \
        "$STAGE_DIR/slowdns-merged" "$STAGE_DIR/menu" "$STAGE_DIR/slowdns" 2>/dev/null || true
    [[ -f "$VIP_DIR/slowdns/multiplexer.py" ]] && install -o root -g root -m 0644 "$VIP_DIR/slowdns/multiplexer.py" "$STAGE_DIR/slowdns/multiplexer.py" 2>/dev/null || true
    [[ -f "$VIP_DIR/slowdns/slowdns-mux.service" ]] && install -o root -g root -m 0644 "$VIP_DIR/slowdns/slowdns-mux.service" "$STAGE_DIR/slowdns/slowdns-mux.service" 2>/dev/null || true
    for f in nsdns-server nsdns-server-arm64 nsdns-keygen nsdns.service; do
        [[ -f "$SRC/$f" ]] && install -o root -g root -m 0600 "$SRC/$f" "$STAGE_DIR/nsdns/$f" 2>/dev/null || true
    done
    [[ -s "$SRC/nsdns-keygen.py" ]] && install -o root -g root -m 0755 "$SRC/nsdns-keygen.py" "$STAGE_DIR/nsdns/nsdns-keygen.py" 2>/dev/null || true
    # Material staging hanya dari yang sudah terpasang (0700), supaya
    # menu/update berikutnya tetap bisa jalan tanpa secret di zip.
    for f in server-material.json server-noise.key; do
        install -o root -g root -m 0600 "$OPT_NSDNS/$f" "$STAGE_DIR/nsdns/$f" 2>/dev/null || true
    done
    [[ -s "$ETC_NSDNS/server.pub" ]] && install -o root -g root -m 0600 "$ETC_NSDNS/server.pub" "$STAGE_DIR/nsdns/server-pubkey.txt" 2>/dev/null || true
    chmod 0755 "$STAGE_DIR/nsdns/nsdns-server" 2>/dev/null || true
    [[ -f "$VIP_DIR/install-nsdns.sh" ]] && install -o root -g root -m 0750 "$VIP_DIR/install-nsdns.sh" "$STAGE_DIR/install-nsdns.sh" 2>/dev/null || true
    [[ -f "$VIP_DIR/slowdns-merged/cf-lib.sh" ]] && install -o root -g root -m 0644 "$VIP_DIR/slowdns-merged/cf-lib.sh" "$STAGE_DIR/slowdns-merged/cf-lib.sh" 2>/dev/null || true
    [[ -f "$VIP_DIR/slowdns-merged/ns-slowdns-rules-apply" ]] && install -o root -g root -m 0755 "$VIP_DIR/slowdns-merged/ns-slowdns-rules-apply" "$STAGE_DIR/slowdns-merged/ns-slowdns-rules-apply" 2>/dev/null || true
    install -d -o root -g root -m 0700 "$STAGE_DIR/media" 2>/dev/null || true
    [[ -f "$VIP_DIR/media/ns-slowdns-probe" ]] && install -o root -g root -m 0755 "$VIP_DIR/media/ns-slowdns-probe" "$STAGE_DIR/media/ns-slowdns-probe" 2>/dev/null || true
    [[ -f "$VIP_DIR/media/ns-dns53-apply" ]] && install -o root -g root -m 0755 "$VIP_DIR/media/ns-dns53-apply" "$STAGE_DIR/media/ns-dns53-apply" 2>/dev/null || true
    for _f in ns-dns-demux-linux-amd64 ns-dns-demux-linux-arm64 ns-dns-demux.service ns-dns-demux.go; do
        [[ -f "$VIP_DIR/media/$_f" ]] && install -o root -g root -m 0755 "$VIP_DIR/media/$_f" "$STAGE_DIR/media/$_f" 2>/dev/null || true
    done
    [[ -f "$VIP_DIR/menu/ns-slowdns-display" ]] && install -o root -g root -m 0755 "$VIP_DIR/menu/ns-slowdns-display" "$STAGE_DIR/menu/ns-slowdns-display" 2>/dev/null || true
fi
if [[ -f "$VIP_DIR/install-nsdns.sh" ]]; then
    install -o root -g root -m 0750 "$VIP_DIR/install-nsdns.sh" /usr/local/sbin/ns-nsdns-setup 2>/dev/null || true
fi
[[ -s "$SRC/nsdns-keygen.py" ]] && install -o root -g root -m 0755 "$SRC/nsdns-keygen.py" /usr/local/sbin/nsdns-keygen.py 2>/dev/null || true
# Backend multiplexer (127.0.0.1:10053) WAJIB ada: NSDNS meneruskan
# stream ke mux ini (SSH Dropbear + Xray nginx). Di VPS yang SlowDNS
# merged-nya belum pernah dikonfigurasi, slowdns-mux.service belum ada
# sama sekali -- dulu keadaan itu hanya diperingatkan di sini lalu
# update-v62 menggagalkan instalasi (exit 1) padahal NSDNS aktif.
# Sekarang mux dipasang + dijalankan dari payload bila belum ada.
ensure_mux() {
    local src_py="" src_unit="" cand
    for cand in "$VIP_DIR/slowdns" "$STAGE_DIR/slowdns" \
                /usr/local/lib/ns-tunneling/slowdns; do
        if [[ -s "$cand/multiplexer.py" && -s "$cand/slowdns-mux.service" ]]; then
            src_py="$cand/multiplexer.py"; src_unit="$cand/slowdns-mux.service"; break
        fi
    done
    local mux_changed=0
    if [[ -n "$src_py" ]]; then
        cmp -s "$src_py" /etc/slowdns/multiplexer.py 2>/dev/null || mux_changed=1
        cmp -s "$src_unit" /etc/systemd/system/slowdns-mux.service 2>/dev/null || mux_changed=1
        install -d -o root -g root -m 0755 /etc/slowdns /usr/local/lib/ns-tunneling/slowdns
        install -o root -g root -m 0755 "$src_py" /etc/slowdns/multiplexer.py
        install -o root -g root -m 0644 "$src_py" /usr/local/lib/ns-tunneling/slowdns/multiplexer.py
        install -o root -g root -m 0644 "$src_unit" /etc/systemd/system/slowdns-mux.service
        install -o root -g root -m 0644 "$src_unit" /usr/local/lib/ns-tunneling/slowdns/slowdns-mux.service
    fi
    if [[ ! -f /etc/systemd/system/slowdns-mux.service || ! -s /etc/slowdns/multiplexer.py ]]; then
        say "[GAGAL] payload multiplexer (slowdns/multiplexer.py) tidak ditemukan; backend NSDNS tidak bisa dibuat."
        return 1
    fi
    systemctl daemon-reload 2>/dev/null || true
    systemctl enable slowdns-mux.service >/dev/null 2>&1 || true
    # v73: restart HANYA bila multiplexer/unit berubah atau service
    # tidak sehat. Dulu setiap install/update me-restart mux dan
    # memutus SEMUA sesi SlowDNS standar + NSDNS yang sedang jalan.
    mux_probe() {
        systemctl is-active --quiet slowdns-mux.service \
        && python3 -c 'import socket,sys; s=socket.socket(); s.settimeout(2); sys.exit(0 if s.connect_ex(("127.0.0.1",10053))==0 else 1)' 2>/dev/null
    }
    if [[ "$mux_changed" == "0" ]] && mux_probe; then
        say "[OK] backend multiplexer slowdns-mux aktif, tidak berubah (tidak di-restart, sesi pengguna aman)"
        return 0
    fi
    systemctl restart slowdns-mux.service >/dev/null 2>&1 || true
    local i
    for i in 1 2 3 4 5; do
        if mux_probe; then
            say "[OK] backend multiplexer slowdns-mux aktif (127.0.0.1:10053)"
            return 0
        fi
        sleep 1
    done
    say "[GAGAL] slowdns-mux tidak aktif / port 10053 tidak menjawab; cek: journalctl -u slowdns-mux -n 50"
    return 1
}
NSDNS_MUX_OK=0
ensure_mux && NSDNS_MUX_OK=1

# Terapkan aturan v80: satu DNAT UDP 53 -> demux :5353.
# v73: rules-apply juga memasang conntrack zone NSDNS dan mencetak
# NSDNS_ZONE=0|1; tangkap untuk keluaran akhir.
NSDNS_RULES_OK=0
NSDNS_ZONE=0
if [[ -x /usr/local/sbin/ns-slowdns-rules-apply ]]; then
    _rules_log="$(mktemp)"
    /usr/local/sbin/ns-slowdns-rules-apply apply | tee "$_rules_log"
    _rules_rc="${PIPESTATUS[0]}"
    if [[ "$_rules_rc" == "0" ]] && grep -q '^SLOWDNS_RULES_OK=1' "$_rules_log"; then NSDNS_RULES_OK=1; fi
    NSDNS_ZONE="$(grep '^NSDNS_ZONE=' "$_rules_log" 2>/dev/null | tail -n1 | cut -d= -f2)"
    [[ "$NSDNS_ZONE" == "1" ]] || NSDNS_ZONE=0
    rm -f "$_rules_log"
else
    say "PERINGATAN: ns-slowdns-rules-apply tidak ditemukan; aturan routing NSDNS belum terpasang."
fi
iptables -C INPUT -p udp --dport "$NSDNS_PORT" -j ACCEPT 2>/dev/null \
    || iptables -I INPUT -p udp --dport "$NSDNS_PORT" -j ACCEPT 2>/dev/null || true
# Persistensi boot: slowdns-rules.service memasang ulang aturan saat
# boot; dulu install-nsdns tidak pernah meng-enable-nya, jadi instalasi
# NSDNS-saja kehilangan routing sesudah reboot. (Unit nsdns v73 juga
# punya ExecStartPre rules-apply sebagai lapis kedua.)
if [[ -f /etc/systemd/system/slowdns-rules.service ]]; then
    systemctl enable slowdns-rules.service >/dev/null 2>&1 || true
fi

# v77: probe backend NSDNS dengan poll frame VALID (clientID 8 +
# opcode 0xe8 + pad 8, base32 lowercase, type61) langsung ke
# 127.0.0.1:15354; wajib NOERROR. Probe v76 memakai x.<domain> yang
# bukan frame valid dan dibuang diam-diam server lama, sehingga
# backend sehat terbaca timeout. Poll valid membuktikan jalur asli
# bahkan dengan binary lama.
nsdns_backend_probe() {
    python3 - "$NS_DOMAIN" "$NSDNS_PORT" <<'PYEOF' 2>/dev/null
import base64, secrets, socket, struct, sys
domain, port = sys.argv[1], int(sys.argv[2])
frame = secrets.token_bytes(8) + bytes([0xE8]) + secrets.token_bytes(8)
enc = base64.b32encode(frame).decode("ascii").rstrip("=").lower()
labels = [enc[i:i+63] for i in range(0, len(enc), 63)] + domain.split(".")
qname = b"".join(bytes([len(x)]) + x.encode() for x in labels) + b"\x00"
qid = secrets.randbelow(65536)
pkt = struct.pack(">HHHHHH", qid, 0x0100, 1, 0, 0, 0) + qname \
    + struct.pack(">HH", 61, 1)
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.settimeout(3)
try:
    sock.connect(("127.0.0.1", port))
    sock.send(pkt)
    while True:
        data = sock.recv(65535)
        if len(data) >= 12 \
                and struct.unpack(">H", data[:2])[0] == qid \
                and struct.unpack(">H", data[2:4])[0] & 0x8000:
            sys.exit(0 if struct.unpack(">H", data[2:4])[0] & 0xF == 0 else 1)
except OSError:
    sys.exit(1)
PYEOF
}

systemctl daemon-reload
systemctl enable nsdns.service >/dev/null 2>&1 || true
# v70: restart (bukan enable --now) bila binary berubah, supaya binary
# baru benar-benar melayani. v73: restart hanya bila ada perubahan
# (binary/material/unit/sysctl), service tidak aktif, atau proses
# yang jalan masih memakai binary lama yang sudah tertimpa (deleted).
NSDNS_NEED_RESTART=0
[[ "$NSDNS_CHANGED" == "1" ]] && NSDNS_NEED_RESTART=1
systemctl is-active --quiet nsdns.service || NSDNS_NEED_RESTART=1
_main_pid="$(systemctl show -p MainPID --value nsdns.service 2>/dev/null || echo 0)"
if [[ "$_main_pid" =~ ^[0-9]+$ && "$_main_pid" != "0" ]]; then
    case "$(readlink "/proc/$_main_pid/exe" 2>/dev/null || true)" in
        *"(deleted)") NSDNS_NEED_RESTART=1 ;;
    esac
fi
# v77: tidak berubah + aktif saja tidak cukup. Bila probe backend
# poll-valid gagal (proses lama macet/domain unit basi/binary lama
# tidak menjawab), paksa restart sekali. Restart juga wajib bila
# binary/unit/domain berubah (NSDNS_CHANGED di atas).
if [[ "$NSDNS_NEED_RESTART" == "0" ]] && ! nsdns_backend_probe; then
    NSDNS_NEED_RESTART=1
    say "[INFO] probe backend NSDNS (poll valid 127.0.0.1:$NSDNS_PORT) gagal pada proses lama; restart paksa nsdns."
fi
if [[ "$NSDNS_NEED_RESTART" == "1" ]]; then
    systemctl restart nsdns.service
    say "[OK] service nsdns di-restart (binary/unit/domain/sysctl berubah, service belum sehat, atau probe backend gagal)"
else
    say "[OK] service nsdns sudah aktif, tidak berubah, probe backend OK (tidak di-restart, sesi pengguna aman)"
fi
# Bukti binary yang terpasang adalah core terbaru (v79-apex, panel v79):
# binary lama tidak kenal -version dan akan gagal di sini.
NSDNS_CORE="$("$OPT_NSDNS/nsdns-server" -version 2>/dev/null || echo unknown)"
say "[OK] binary nsdns-server terpasang: $NSDNS_CORE"
sleep 1
NSDNS_ACTIVE=0
if systemctl is-active --quiet nsdns.service; then
    NSDNS_ACTIVE=1
    say "[OK] service nsdns aktif (UDP :$NSDNS_PORT, backend mux 127.0.0.1:10053)"
else
    say "[GAGAL] service nsdns tidak aktif; cek: journalctl -u nsdns -n 50"
fi
# v73 verifikasi nyata, bukan hanya is-active: socket UDP :15354
# benar-benar listening dan chain NAT berisi redirect NSDNS.
NSDNS_LISTEN=0
for _i in 1 2 3 4 5; do
    if python3 - "$NSDNS_PORT" <<'PYEOF' 2>/dev/null
import sys
port = "%04X" % int(sys.argv[1])
for path in ("/proc/net/udp", "/proc/net/udp6"):
    try:
        lines = open(path).read().splitlines()[1:]
    except OSError:
        continue
    for line in lines:
        f = line.split()
        if len(f) > 3 and f[1].rsplit(":", 1)[-1] == port and f[3] == "07":
            sys.exit(0)
sys.exit(1)
PYEOF
    then NSDNS_LISTEN=1; break; fi
    sleep 1
done
if [[ "$NSDNS_LISTEN" == "1" ]]; then
    say "[OK] nsdns-server listening UDP :$NSDNS_PORT"
else
    say "[GAGAL] nsdns-server tidak listening UDP :$NSDNS_PORT; cek: journalctl -u nsdns -n 50; ss -ulnp | grep $NSDNS_PORT"
fi
# v77 verifikasi kesehatan penuh: domain ExecStart unit harus sama
# persis dengan /etc/nsdns/nsdomain, material/pubkey ada, listener
# terlihat di ss, dan backend menjawab poll valid NOERROR.
NSDNS_UNIT_OK=0
_unit_domain="$(sed -n 's/.*ExecStart=.*-domain[= ]\([^ ]*\).*/\1/p' /etc/systemd/system/nsdns.service 2>/dev/null | head -n1)"
_file_domain="$(head -n1 "$ETC_NSDNS/nsdomain" 2>/dev/null | tr -d '[:space:]')"
if [[ -n "$_unit_domain" && "$_unit_domain" == "$_file_domain" && "$_unit_domain" == "$NS_DOMAIN" ]]; then
    NSDNS_UNIT_OK=1
    say "[OK] unit nsdns ExecStart -domain $_unit_domain == $ETC_NSDNS/nsdomain"
else
    say "[GAGAL] domain unit nsdns ('${_unit_domain:-?}') != $ETC_NSDNS/nsdomain ('${_file_domain:-?}')"
fi
NSDNS_MATERIAL_OK=0
if [[ -s "$OPT_NSDNS/server-material.json" && -s "$OPT_NSDNS/server-noise.key" \
      && -s "$ETC_NSDNS/server.pub" && -s "$ETC_NSDNS/nsdomain" ]]; then
    NSDNS_MATERIAL_OK=1
    say "[OK] material NSDNS + pubkey ada ($OPT_NSDNS/server-material.json, $ETC_NSDNS/server.pub)"
else
    say "[GAGAL] material/pubkey NSDNS tidak lengkap di $OPT_NSDNS / $ETC_NSDNS"
fi
if command -v ss >/dev/null 2>&1; then
    _ss_line="$(ss -ulnp 2>/dev/null | grep -E ":$NSDNS_PORT([[:space:]]|$)" | head -n1 || true)"
    if [[ -n "$_ss_line" ]]; then
        NSDNS_LISTEN=1
        say "[OK] ss listener NSDNS: $_ss_line"
    else
        say "[INFO] ss tidak menunjukkan listener :$NSDNS_PORT (cek /proc di atas: NSDNS_LISTEN=$NSDNS_LISTEN)"
    fi
fi
NSDNS_BACKEND_OK=0
for _i in 1 2 3 4 5; do
    if nsdns_backend_probe; then NSDNS_BACKEND_OK=1; break; fi
    sleep 1
done
if [[ "$NSDNS_BACKEND_OK" == "1" ]]; then
    say "[OK] backend NSDNS menjawab poll valid NOERROR (127.0.0.1:$NSDNS_PORT type61)"
else
    say "[GAGAL] backend NSDNS tidak menjawab poll valid di 127.0.0.1:$NSDNS_PORT (timeout/bukan NOERROR)"
fi
# v81: cek arsitektur demux, BUKAN DNAT lama per-backend. Wajib:
# chain tepat DNAT 127.0.0.1:5353, tidak ada DNAT langsung ke
# 5300/15354/5354, demux listen :5353, backend NSDNS listen :15354
# (NSDNS_LISTEN di atas) dan backend standar :5300 (dicek di bawah).
NSDNS_DEMUX_OK=0
_chain_dump="$(iptables -t nat -S SLOWDNS_MERGED 2>/dev/null || true)"
if printf '%s\n' "$_chain_dump" | grep -q "DNAT.*127.0.0.1:5353" \
        && ! printf '%s\n' "$_chain_dump" | grep -qE "DNAT.*127\.0\.0\.1:(5300|15354|5354)([^0-9]|$)" \
        && udp_listen_port 5353; then
    NSDNS_DEMUX_OK=1
    say "[OK] arsitektur demux v81: chain DNAT 127.0.0.1:5353 saja, demux listen :5353, backend NSDNS :$NSDNS_PORT listen=$NSDNS_LISTEN"
else
    say "[GAGAL] arsitektur demux v81 belum benar: chain harus DNAT 127.0.0.1:5353 saja (tanpa DNAT 5300/15354/5354) dan demux listen :5353. Chain sekarang:"
    printf '%s\n' "${_chain_dump:-(chain kosong/tidak terbaca)}"
    NSDNS_RULES_OK=0
fi
say "[INFO] conntrack zone NSDNS: NSDNS_ZONE=$NSDNS_ZONE (v75: zone v73 dicabut, 0=routing terbukti pra-v73)"
# v75: SlowDNS standar harus ikut sehat sesudah update. Bila merged
# terkonfigurasi, dnstt :5300 wajib listening dan chain wajib berisi
# DNAT 127.0.0.1:5300; bila tidak, restart slowdns sekali (ExecStartPre-nya
# memasang ulang aturan) lalu cek lagi. Kegagalan dilaporkan, bukan diam.
SLOWDNS_LISTEN=1
if [[ -s /etc/slowdns/nsdomain || -f /etc/slowdns/merged ]]; then
    _udp_listen() {
        python3 - "$1" <<'PYEOF' 2>/dev/null
import sys
port = "%04X" % int(sys.argv[1])
for path in ("/proc/net/udp", "/proc/net/udp6"):
    try: lines = open(path).read().splitlines()[1:]
    except OSError: continue
    for line in lines:
        f = line.split()
        if len(f) > 3 and f[1].rsplit(":",1)[-1] == port and f[3] == "07":
            sys.exit(0)
sys.exit(1)
PYEOF
    }
    if ! _udp_listen 5300 || ! _udp_listen 5353 || ! iptables -t nat -S SLOWDNS_MERGED 2>/dev/null | grep -q "DNAT.*127.0.0.1:5353"; then
        say "[INFO] SlowDNS standar :5300/demux/aturan belum sehat; restart demux+slowdns sekali."
        install_demux_now >/dev/null 2>&1 || true
        systemctl restart slowdns >/dev/null 2>&1 || true
        sleep 2
        /usr/local/sbin/ns-slowdns-rules-apply apply >/dev/null 2>&1 || true
    fi
    if _udp_listen 5300 && _udp_listen 5353 && iptables -t nat -S SLOWDNS_MERGED 2>/dev/null | grep -q "DNAT.*127.0.0.1:5353"; then
        SLOWDNS_LISTEN=1; say "[OK] SlowDNS standar listening UDP :5300 + demux :5353 + DNAT chain 127.0.0.1:5353 ada"
    else
        SLOWDNS_LISTEN=0; say "[GAGAL] SlowDNS standar tidak listening :5300, demux tidak listen :5353, atau DNAT chain 5353 hilang; cek: systemctl status slowdns ns-dns-demux; iptables -t nat -S SLOWDNS_MERGED"
    fi
fi


# --- Auto-pointing Cloudflare (opsional, bila kredensial tersedia) ---
# Membuat record A Host VPS + NS domain NSDNS -> Host otomatis (tanpa
# record A di nama delegasi NSDNS). Tanpa kredensial, delegasi manual.
NSDNS_POINTED=0
CF_LIB=""
for _cand in "$VIP_DIR/slowdns-merged/cf-lib.sh" \
             /usr/local/lib/ns-tunneling/panel-vip/slowdns-merged/cf-lib.sh \
             /usr/local/lib/ns-tunneling/slowdns-merged/cf-lib.sh; do
    [[ -f "$_cand" ]] && { CF_LIB="$_cand"; break; }
done
if [[ -n "$CF_LIB" ]]; then
    warn() { say "PERINGATAN: $*"; }
    # shellcheck disable=SC1090
    source "$CF_LIB"
    if ! cf_have_creds && [[ -t 0 && "${NSDNS_NO_CF_PROMPT:-0}" != "1" ]]; then
        say "Pointing DNS NSDNS: masukkan kredensial Cloudflare untuk membuat record NS otomatis,"
        say "atau tekan Enter kosong untuk delegasi manual."
        cf_prompt_creds || true
    fi
    if cf_have_creds; then
        HOST_DOMAIN="$(dom_host)"
        CF_ZONE_ID=""
        ZONE_CAND="${NS_DOMAIN#*.}"
        while [[ "$ZONE_CAND" == *.* ]]; do
            if cf_zone_lookup_for "$ZONE_CAND"; then break; fi
            ZONE_CAND="${ZONE_CAND#*.}"
        done
        if [[ -n "${CF_ZONE_ID:-}" && -n "$HOST_DOMAIN" ]]; then
            cf_upsert_rec() {
                local rtype="$1" name="$2" content="$3" body id data attempt=0
                while (( attempt < 3 )); do
                    attempt=$((attempt+1))
                    body="$(cf_api GET "/zones/$CF_ZONE_ID/dns_records?type=$rtype&name=$name&per_page=100" || true)"
                    id="$(grep -oE '"id"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$body" | sed -E 's/.*"id"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/' || true)"
                    if [[ "$rtype" == "A" ]]; then
                        data="{\"type\":\"A\",\"name\":\"$name\",\"content\":\"$content\",\"ttl\":1,\"proxied\":false}"
                    else
                        data="{\"type\":\"NS\",\"name\":\"$name\",\"content\":\"$content\",\"ttl\":1}"
                    fi
                    if [[ -n "$id" ]]; then
                        local _all_ok=1 _one_id
                        while IFS= read -r _one_id; do
                            [[ -n "$_one_id" ]] || continue
                            body="$(cf_api PUT "/zones/$CF_ZONE_ID/dns_records/$_one_id" "$data" || true)"
                            cf_json_success "$body" || _all_ok=0
                        done <<< "$id"
                        [[ "$_all_ok" == "1" ]] && return 0
                    else
                        body="$(cf_api POST "/zones/$CF_ZONE_ID/dns_records" "$data" || true)"
                        cf_json_success "$body" && return 0
                    fi
                    CF_LAST_ERROR="$(cf_json_errors "$body" | head -n1 || true)"
                    sleep 2
                done
                return 1
            }
            _ip="$(pub_ip)"
            _a_ok=0
            if [[ "$_ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] && cf_upsert_rec A "$HOST_DOMAIN" "$_ip"; then
                _a_ok=1
                say "[OK] record A $HOST_DOMAIN -> $_ip di Cloudflare."
            else
                say "PERINGATAN: record A Host $HOST_DOMAIN gagal dibuat/dicek${CF_LAST_ERROR:+ — $CF_LAST_ERROR}; NS NSDNS tetap dicoba."
            fi
            if cf_upsert_rec NS "$NS_DOMAIN" "$HOST_DOMAIN"; then
                [[ "$_a_ok" == "1" ]] && NSDNS_POINTED=1
                say "[OK] record NS $NS_DOMAIN -> $HOST_DOMAIN dibuat otomatis di Cloudflare."
            else
                say "PERINGATAN: auto-pointing gagal${CF_LAST_ERROR:+ — $CF_LAST_ERROR}; buat record NS manual."
            fi
        else
            say "PERINGATAN: zona Cloudflare untuk $NS_DOMAIN tidak ditemukan; delegasi manual."
        fi
    fi
fi

# Konfirmasi delegasi dari luar: NSDNS_POINTED=0 dari jalur kredensial
# belum tentu berarti record NS belum ada -- NS Installer bisa sudah
# membuat record-nya sendiri lewat API Cloudflare di HP. Query rekursif
# biasa tidak bisa membuktikannya (authoritative-nya server dnstt yang
# menjawab SERVFAIL/NXDOMAIN untuk query NS), jadi tanya langsung
# authoritative zona induk: referral-nya memuat record NS delegasi.
if [[ "$NSDNS_POINTED" != "1" ]]; then
    for _try in 1 2 3; do
        if python3 - "$NS_DOMAIN" <<'PYEOF' 2>/dev/null
import json, socket, struct, sys, urllib.request
name = sys.argv[1].rstrip(".")
def doh(n, t):
    for base in ("https://dns.google/resolve", "https://cloudflare-dns.com/dns-query"):
        try:
            req = urllib.request.Request("%s?name=%s&type=%s" % (base, n, t),
                                         headers={"accept": "application/dns-json"})
            d = json.load(urllib.request.urlopen(req, timeout=8))
            if d.get("Answer"):
                return d["Answer"]
        except Exception:
            pass
    return []
# Jawaban rekursif langsung (bila resolver kebetulan menjawab).
if doh(name, "NS"):
    sys.exit(0)
def qname(n):
    return b"".join(bytes([len(x)]) + x.encode() for x in n.split(".")) + b"\x00"
def parse_name(msg, off):
    labels, jumped, end = [], False, off
    while True:
        l = msg[off]
        if l == 0:
            if not jumped: end = off + 1
            break
        if l & 0xC0 == 0xC0:
            if not jumped: end = off + 2
            off = struct.unpack(">H", msg[off:off+2])[0] & 0x3FFF
            jumped = True
            continue
        labels.append(msg[off+1:off+1+l].decode()); off += 1 + l
    return ".".join(labels), end
labels = name.split(".")
for i in range(1, len(labels) - 1):
    zone = ".".join(labels[i:])
    ans = doh(zone, "NS")
    if not ans:
        continue
    ns_host = ans[0]["data"].rstrip(".")
    a = doh(ns_host, "A")
    if not a:
        sys.exit(1)
    pkt = struct.pack(">HHHHHH", 0x4E53, 0x0100, 1, 0, 0, 0) \
        + qname(name) + struct.pack(">HH", 2, 1)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(5)
    try:
        sock.sendto(pkt, (a[0]["data"], 53))
        msg, _ = sock.recvfrom(4096)
    except Exception:
        sys.exit(1)
    qd, an, ns, ar = struct.unpack(">HHHH", msg[4:12])
    off = 12
    for _ in range(qd):
        _, off = parse_name(msg, off); off += 4
    for _ in range(an + ns + ar):
        nm, off = parse_name(msg, off)
        typ, rdlen = struct.unpack(">HH", msg[off:off+4])[0], \
            struct.unpack(">H", msg[off+8:off+10])[0]
        off += 10
        if typ == 2 and nm.lower() == name.lower():
            sys.exit(0)
        off += rdlen
    sys.exit(1)
sys.exit(1)
PYEOF
        then
            NSDNS_POINTED=1
            say "[OK] delegasi NS $NS_DOMAIN terkonfirmasi dari luar (record NS ada di zona induk)."
            break
        fi
        [[ "$_try" != "3" ]] && sleep 5
    done
fi

# v77: kegagalan kesehatan apa pun mencetak diagnostik langsung
# (journal + unit + ss; unit hanya berisi path/flag, tanpa secret)
# supaya log update cukup untuk diagnosis tanpa SSH manual.
if [[ "$NSDNS_ACTIVE" != "1" || "${NSDNS_LISTEN:-0}" != "1" \
      || "${NSDNS_BACKEND_OK:-0}" != "1" || "${NSDNS_UNIT_OK:-0}" != "1" \
      || "${NSDNS_MATERIAL_OK:-0}" != "1" ]]; then
    say "--- diagnostik nsdns: journalctl -u nsdns (50 baris terakhir) ---"
    journalctl -u nsdns -n 50 --no-pager 2>/dev/null | tail -n 50 || true
    say "--- diagnostik nsdns: unit nsdns.service ---"
    systemctl cat nsdns.service 2>/dev/null \
        || cat /etc/systemd/system/nsdns.service 2>/dev/null || true
    say "--- diagnostik nsdns: ss -ulnp :$NSDNS_PORT ---"
    ss -ulnp 2>/dev/null | grep -E ":$NSDNS_PORT" \
        || say "(tidak ada listener UDP :$NSDNS_PORT)"
fi

# v85 engine nsinject: domain bisa berubah di sini. Bila engine
# dark1f, unit slowdns-dark wajib dirender ulang + diverifikasi
# dengan domain baru; gagal = engine dipaksa legacy (fail-closed,
# NSDNS :15354 routing lagi). Bila legacy, Dark diverifikasi
# siap-switch tanpa mengubah routing (bila helper+payload ada).
ENGINE_NOW="legacy"
[[ "$(head -n1 /etc/slowdns/engine 2>/dev/null | tr -d '[:space:]')" == "dark1f" ]] && ENGINE_NOW="dark1f"
DARK_OK=0
if [[ -x /usr/local/sbin/ns-slowdns-setup && -s /etc/slowdns/server.key ]]; then
    if /usr/local/sbin/ns-slowdns-setup dark-verify; then
        DARK_OK=1
    else
        DARK_OK=0
        ENGINE_NOW="legacy"
    fi
else
    say "[INFO] DARK_OK=0 (helper/kunci SlowDNS belum ada; engine=$ENGINE_NOW)"
    if [[ "$ENGINE_NOW" == "dark1f" ]]; then
        printf 'legacy\n' > /etc/slowdns/engine 2>/dev/null || true
        ENGINE_NOW="legacy"
        say "[PERINGATAN] engine dipaksa legacy: Dark tidak bisa diverifikasi sesudah NSDNS dipasang."
    fi
fi
say "ENGINE=$ENGINE_NOW"
say "DARK_OK=$DARK_OK"

PUB="$(head -n1 "$ETC_NSDNS/server.pub" | tr -d '[:space:]')"
if [[ "$ENGINE_NOW" == "dark1f" && "$DARK_OK" == "1" ]]; then
    DARK_PUB="$(head -n1 /etc/slowdns/server.pub 2>/dev/null | tr -d '[:space:]')"
    cat <<EOF

Dark VPN Only aktif (engine dark1f) berdampingan dengan SlowDNS lama.
  NS Dark VPN Only: $NS_DOMAIN
  PubKey          : $DARK_PUB
  Tipe            : SlowDNS Dark VPN Only (app-lock dark, tanpa material)
  Resolver        : DNS operator / otomatis
  Rollback        : ns-slowdns-setup engine legacy (NSDNS :15354)
EOF
else
    cat <<EOF

NSDNS terpasang berdampingan dengan SlowDNS lama.
  NS NS Inject : $NS_DOMAIN
  PubKey       : $PUB
  Tipe         : HC (toggle SlowDNS HC di NS Inject Pro)
  Resolver     : DNS operator / otomatis
EOF
fi
cat <<EOF

Delegasi DNS: bila auto-pointing di atas berhasil, tidak ada yang perlu
dibuat manual; tunggu propagasi 1-5 menit. Bila belum, buat record:
  $NS_DOMAIN  NS  <hostname VPS yang punya record A ke IP VPS ini>

Akun: pakai akun SSH/SlowDNS yang sudah ada (username/password sama).
Info NSDNS di atas juga tampil otomatis saat membuat akun SlowDNS.
Material server di $OPT_NSDNS bersifat rahasia, jangan dibagikan.
EOF
printf 'NSDNS_NS=%s\nNSDNS_PUBKEY=%s\nNSDNS_POINTED=%s\nNSDNS_ACTIVE=%s\nNSDNS_CORE=%s\nNSDNS_LISTEN=%s\nNSDNS_BACKEND_OK=%s\nNSDNS_ZONE=%s\nSLOWDNS_LISTEN=%s\nNSDNS_DEMUX_OK=%s\nSLOWDNS_DEMUX_OK=%s\nNSDNS_MATERIAL_FRESH=%s\nNSDNS_AUTH_COMPAT=%s\nENGINE=%s\nDARK_OK=%s\n' \
    "$NS_DOMAIN" "$PUB" "$NSDNS_POINTED" "$NSDNS_ACTIVE" "${NSDNS_CORE:-unknown}" \
    "${NSDNS_LISTEN:-0}" "${NSDNS_BACKEND_OK:-0}" "${NSDNS_ZONE:-0}" "${SLOWDNS_LISTEN:-1}" \
    "${NSDNS_DEMUX_OK:-0}" "${NSDNS_DEMUX_OK:-0}" "${NSDNS_MATERIAL_FRESH:-0}" "${NSDNS_AUTH_COMPAT:-0}" \
    "${ENGINE_NOW:-legacy}" "${DARK_OK:-0}"
if [[ "$NSDNS_ACTIVE" != "1" || "$NSDNS_RULES_OK" != "1" || "$NSDNS_MUX_OK" != "1" || "${NSDNS_LISTEN:-0}" != "1" || "${NSDNS_BACKEND_OK:-0}" != "1" || "${NSDNS_UNIT_OK:-0}" != "1" || "${NSDNS_MATERIAL_OK:-0}" != "1" || "${SLOWDNS_LISTEN:-1}" != "1" || "${NSDNS_DEMUX_OK:-0}" != "1" ]]; then
    say "[GAGAL] NSDNS belum siap (service aktif=$NSDNS_ACTIVE, listening=${NSDNS_LISTEN:-0}, backend=${NSDNS_BACKEND_OK:-0}, unit=${NSDNS_UNIT_OK:-0}, material=${NSDNS_MATERIAL_OK:-0}, routing=$NSDNS_RULES_OK, demux=${NSDNS_DEMUX_OK:-0}, mux=$NSDNS_MUX_OK). Diagnostik journal/unit di atas; periksa juga journalctl -u slowdns-mux ns-dns-demux."
    exit 1
fi
