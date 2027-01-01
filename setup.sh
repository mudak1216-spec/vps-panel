#!/bin/bash
R="\e[1;31m"
G="\e[92;1m"
Y="\e[33m"
B="\e[34m"
C="\e[36m"
M="\e[35m"
W="\e[37;1m"
NC="\e[0m"
FONT="\033[0m"
GB="\033[42;37m"
RB="\033[41;37m"
OK="${G}--->${FONT}"
ERROR="${R}[ERROR]${FONT}"
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
export APT_LISTCHANGES_FRONTEND=none
export UCF_FORCE_CONFFNEW=1
export DEBCONF_NONINTERACTIVE_SEEN=true
APT_ARGS=(-y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confnew")

if ! command -v sudo >/dev/null 2>&1; then
    sudo() { "$@"; }
fi

configure_noninteractive() {
    mkdir -p /etc/apt/apt.conf.d
    cat >/etc/apt/apt.conf.d/99autoscript-vip-noninteractive <<'EOF'
Dpkg::Options {
   "--force-confdef";
   "--force-confnew";
}
APT::Get::Assume-Yes "true";
APT::Get::force-yes "false";
EOF
    echo iptables-persistent iptables-persistent/autosave_v4 boolean true | debconf-set-selections 2>/dev/null || true
    echo iptables-persistent iptables-persistent/autosave_v6 boolean true | debconf-set-selections 2>/dev/null || true
    echo keyboard-configuration keyboard-configuration/model select "Generic 105-key PC" | debconf-set-selections 2>/dev/null || true
    echo keyboard-configuration keyboard-configuration/layout select "English (US)" | debconf-set-selections 2>/dev/null || true
    echo keyboard-configuration keyboard-configuration/variant select "English (US)" | debconf-set-selections 2>/dev/null || true
    echo keyboard-configuration keyboard-configuration/optionscode string "" | debconf-set-selections 2>/dev/null || true
    echo libc6 libraries/restart-without-asking boolean true | debconf-set-selections 2>/dev/null || true
}

clear
echo -e "${Y}┌──────────────────────────────────────────────────────────────┐${NC}"
echo -e "${Y}│${NC}                      ${W}NS TUNNELING VIP v88${NC}                  ${Y}│${NC}"
echo -e "${Y}└──────────────────────────────────────────────────────────────┘${NC}"

if [ "${EUID}" -ne 0 ]; then
    echo -e "${ERROR} Jalankan sebagai root: sudo -i lalu ulangi instalasi."
    exit 1
fi

# --- Izin IP (v82): hanya IP terdaftar yang boleh install ---
cek_izin_ip() {
    if [[ "${NS_SKIP_IP_CHECK:-}" == "1" && -f /root/.ns-owner ]]; then
        echo -e "${Y} Pemeriksaan izin IP dilewati (mode pemilik).${NC}"
        return 0
    fi
    local ip=""
    ip="$(curl -fsS --max-time 10 https://ifconfig.me 2>/dev/null | tr -d '[:space:]')"
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || ip="$(curl -fsS --max-time 10 https://api.ipify.org 2>/dev/null | tr -d '[:space:]')"
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
    if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo -e "${ERROR} IP publik VPS tidak terdeteksi. Instalasi dihentikan."
        exit 1
    fi
    local daftar
    daftar="$(curl -fsSL --max-time 15 "https://raw.githubusercontent.com/mudak1216-spec/izin-ip/main/izin-ip.txt" 2>/dev/null)"
    if [[ -z "$daftar" ]]; then
        echo -e "${ERROR} Daftar izin IP tidak bisa diambil. Periksa jaringan lalu coba lagi."
        exit 1
    fi
    if printf '%s\n' "$daftar" | sed 's/#.*//' | tr -d ' \r' | grep -qxF "$ip"; then
        echo -e "${G} IP ${ip} terdaftar. Instalasi dilanjutkan.${NC}"
        return 0
    fi
    echo -e "${Y}┌──────────────────────────────────────────────────────────────┐${NC}"
    echo -e "${Y}│${NC}  IP ${ip} belum terdaftar. Hubungi admin untuk izin.  ${Y}│${NC}"
    echo -e "${Y}└──────────────────────────────────────────────────────────────┘${NC}"
    exit 1
}
cek_izin_ip

if [ -r /etc/os-release ]; then
    . /etc/os-release
else
    echo -e "${ERROR} /etc/os-release tidak ditemukan."
    exit 1
fi

os_supported() {
    local vid="${VERSION_ID%%.*}"
    case "${ID}" in
        ubuntu)
            case "${VERSION_ID}" in
                20.04|22.04|24.04|26.04) return 0 ;;
            esac
            ;;
        debian)
            case "${vid}" in
                10|11|12|13) return 0 ;;
            esac
            ;;
    esac
    return 1
}

prepare_debian10_repo() {
    [ "${ID}" = "debian" ] && [ "${VERSION_ID%%.*}" = "10" ] || return 0
    print_install "Debian 10 EOL - beralih ke archive.debian.org"
    mkdir -p /etc/apt/apt.conf.d
    echo 'Acquire::Check-Valid-Until "false";' > /etc/apt/apt.conf.d/99no-valid-until
    rm -f /etc/apt/sources.list.d/buster*.list /etc/apt/sources.list.d/backports.list
    cat > /etc/apt/sources.list <<'EOF'
deb http://archive.debian.org/debian buster main contrib non-free
deb http://archive.debian.org/debian buster-backports main contrib non-free
deb http://archive.debian.org/debian-security buster/updates main contrib non-free
EOF
}

if os_supported; then
    : # OS didukung
else
    echo -e "${ERROR} OS tidak didukung. Didukung: Ubuntu 20.04/22.04/24.04/26.04 dan Debian 10/11/12/13. Terdeteksi: ${PRETTY_NAME:-unknown}"
    exit 1
fi

if [ "$(uname -m)" != "x86_64" ]; then
    echo -e "${ERROR} Arsitektur tidak didukung. Script ini hanya untuk x86_64/amd64."
    exit 1
fi

# v58.2 — Flag instalasi: default AMAN (instal ulang memulihkan akun lama
# dari backup yang baru dibuat), --fresh = instal benar-benar baru.
FRESH_INSTALL=0
NS_RESTORE_BACKUP=""
for _arg in "$@"; do
    case "$_arg" in
        --fresh) FRESH_INSTALL=1 ;;
        -h|--help)
            echo "Penggunaan: $0 [--fresh]"
            echo "  Tanpa flag : instal ulang AMAN, akun lama dipulihkan dari backup."
            echo "  --fresh    : instal benar-benar baru, semua database akun dihapus."
            exit 0
            ;;
        *)
            echo -e "${ERROR} Argumen tidak dikenal: $_arg (yang didukung: --fresh, --help)"
            exit 2
            ;;
    esac
done
unset _arg

configure_noninteractive
NET=$(ip -4 route ls | awk '/default/ {print $5; exit}')
export NET
export IP=$( curl -sS icanhazip.com )

function pasang_domain() {
    mkdir -p /var/lib/kyt /etc/xray /etc/slowdns
    echo "IP=${IP}" > /var/lib/kyt/ipvps.conf
    if [[ -n "${DOMAIN_VIP:-}" ]]; then
        echo "$DOMAIN_VIP" > /etc/xray/domain
        echo "$DOMAIN_VIP" > /root/domain
    fi
    if [[ -n "${NS_TUNNEL:-}" ]]; then
        echo "$NS_TUNNEL" > /etc/xray/dns
        echo "$NS_TUNNEL" > /root/nsdomain
        echo "$NS_TUNNEL" > /etc/slowdns/nsdomain
    fi
    if [[ -n "${NS_HC:-}" ]]; then
        echo "$NS_HC" > /etc/slowdns/hc-domain
    fi
    if [[ -n "${NS_XRAY:-}" ]]; then
        echo "$NS_XRAY" > /etc/slowdns/xray-domain
    fi
    # Kontrak domain untuk NS Installer / updater (0600, root-only).
    # Bila NS dilewati/tidak lengkap, kontrak + file NS lama WAJIB
    # dibersihkan: kontrak basi membuat instalasi berikutnya diam-diam
    # memakai NS lama yang sudah tidak diinginkan.
    if [[ -n "${DOMAIN_VIP:-}" && -n "${NS_TUNNEL:-}" && -n "${NS_HC:-}" && -n "${NS_XRAY:-}" ]]; then
        {
            printf 'HOST=%s\n' "$DOMAIN_VIP"
            printf 'NS_TUNNEL=%s\n' "$NS_TUNNEL"
            printf 'NS_HC=%s\n' "$NS_HC"
            printf 'NS_XRAY=%s\n' "$NS_XRAY"
            # NSDNS (SlowDNS sendiri): nama yang di-pointing NS Installer.
            # Kosong = install-nsdns.sh membuat nsinject-XXXX.<host> dan
            # nama finalnya ditulis balik ke kontrak oleh ssh_slow.
            [[ -n "${NS_NSDNS:-}" ]] && printf 'NS_NSDNS=%s\n' "$NS_NSDNS"
        } > /root/ns-installer-domains
        chmod 0600 /root/ns-installer-domains
    elif [[ -n "${NS_NSDNS:-}" && -n "${DOMAIN_VIP:-}" ]]; then
        # SlowDNS merged dilewati tapi NSDNS diminta eksplisit: kontrak
        # tetap menyimpan Host + NS_NSDNS supaya update berikutnya tahu.
        {
            printf 'HOST=%s\n' "$DOMAIN_VIP"
            printf 'NS_NSDNS=%s\n' "$NS_NSDNS"
        } > /root/ns-installer-domains
        chmod 0600 /root/ns-installer-domains
    else
        rm -f /root/ns-installer-domains
        [[ -n "${NS_TUNNEL:-}" ]] || rm -f /etc/xray/dns /root/nsdomain /etc/slowdns/nsdomain
        [[ -n "${NS_HC:-}" ]] || rm -f /etc/slowdns/hc-domain
        [[ -n "${NS_XRAY:-}" ]] || rm -f /etc/slowdns/xray-domain
    fi
    # Env untuk installer merged (dipakai ssh_slow di bawah).
    export NS_MERGED_TUNNEL="${NS_TUNNEL:-}" NS_MERGED_HC="${NS_HC:-}" NS_MERGED_XRAY="${NS_XRAY:-}"
    export SLOWDNS_NSDNS_DOMAIN="${NS_NSDNS:-}"
}

# Izin config Xray: xray + portal berjalan sebagai www-data, menu/helper
# sebagai root. 0640 root:www-data = www-data bisa baca, user lain tidak.
# (0644 lama membocorkan UUID/password semua akun ke user lokal mana pun.)
# Bila grup www-data tidak ada, jangan kunci 0640 root:root (xray mati):
# jatuh ke 0644 dengan peringatan.
secure_xray_config() {
    [[ -f /etc/xray/config.json ]] || return 0
    if getent group www-data >/dev/null 2>&1; then
        chown root:www-data /etc/xray/config.json 2>/dev/null || true
        chmod 0640 /etc/xray/config.json 2>/dev/null || true
    else
        echo -e "${Y} Grup www-data tidak ditemukan; config.json tetap 0644 agar xray bisa start.${NC}"
        chmod 0644 /etc/xray/config.json 2>/dev/null || true
    fi
}
# DB akun: portal (www-data) membaca .db langsung untuk cek kedaluwarsa,
# jadi 0600 root TIDAK aman (cek itu diam-diam kosong). 0640
# root:www-data memberi baca hanya ke portal, bukan user lokal lain.
secure_account_dbs() {
    local _db
    for _db in /etc/vmess/.vmess.db /etc/vless/.vless.db /etc/trojan/.trojan.db \
               /etc/shadowsocks/.shadowsocks.db /etc/ssh/.ssh.db /etc/hysteria/.hysteria.db; do
        [[ -f "$_db" ]] || continue
        if getent group www-data >/dev/null 2>&1; then
            chown root:www-data "$_db" 2>/dev/null || true
            chmod 0640 "$_db" 2>/dev/null || true
        else
            chmod 0600 "$_db" 2>/dev/null || true
        fi
    done
}

# Kontrak NS Installer: /root/ns-installer-domains (KEY=VALUE, 0600).
# Prioritas nilai domain: env > kontrak > stdin (4 baris) > prompt.
load_installer_domains() {
    local f="/root/ns-installer-domains" _k _v
    [[ -s "$f" ]] || return 0
    while IFS='=' read -r _k _v; do
        _k="$(printf '%s' "$_k" | tr -d '[:space:]')"
        _v="$(printf '%s' "$_v" | tr -d '[:space:]')"
        case "$_k" in
            HOST) [[ -z "${DOMAIN_VIP:-}" ]] && DOMAIN_VIP="$_v" ;;
            NS_TUNNEL) [[ -z "${NS_TUNNEL:-}" ]] && NS_TUNNEL="$_v" ;;
            NS_HC) [[ -z "${NS_HC:-}" ]] && NS_HC="$_v" ;;
            NS_XRAY) [[ -z "${NS_XRAY:-}" ]] && NS_XRAY="$_v" ;;
            NS_INSTALLER_HOST) [[ -z "${DOMAIN_VIP:-}" ]] && DOMAIN_VIP="$_v" ;;
            NS_INSTALLER_NS_TUNNEL) [[ -z "${NS_TUNNEL:-}" ]] && NS_TUNNEL="$_v" ;;
            NS_INSTALLER_NS_HC) [[ -z "${NS_HC:-}" ]] && NS_HC="$_v" ;;
            NS_INSTALLER_NS_XRAY) [[ -z "${NS_XRAY:-}" ]] && NS_XRAY="$_v" ;;
            SLOWDNS_VPS_HOST) [[ -z "${DOMAIN_VIP:-}" ]] && DOMAIN_VIP="$_v" ;;
            SLOWDNS_SSH_DOMAIN) [[ -z "${NS_TUNNEL:-}" ]] && NS_TUNNEL="$_v" ;;
            SLOWDNS_HC_DOMAIN) [[ -z "${NS_HC:-}" ]] && NS_HC="$_v" ;;
            SLOWDNS_XRAY_DOMAIN) [[ -z "${NS_XRAY:-}" ]] && NS_XRAY="$_v" ;;
            NS_NSDNS) [[ -z "${NS_NSDNS:-}" ]] && NS_NSDNS="$_v" ;;
            NS_INSTALLER_NS_NSDNS) [[ -z "${NS_NSDNS:-}" ]] && NS_NSDNS="$_v" ;;
            SLOWDNS_NSDNS_DOMAIN) [[ -z "${NS_NSDNS:-}" ]] && NS_NSDNS="$_v" ;;
            NSDNS_DOMAIN) [[ -z "${NS_NSDNS:-}" ]] && NS_NSDNS="$_v" ;;
        esac
    done < "$f"
}

# --- Auto-pointing Cloudflare di alur domain (v87) ---------------------
# Kredensial Cloudflare diminta tersembunyi dan OPSIONAL: pilihan
# 1) API Token (izin Zone.DNS Edit, disarankan) atau 2) Email +
# Global API Key (akses PENUH akun, ada peringatan di layar).
# Enter/kosong = pointing manual. Kredensial tidak dicetak/di-log dan tidak
# disimpan ke disk, kecuali user menyetujui penyimpanan ke
# /etc/ns-panel/cloudflare.conf (0600). Kegagalan Cloudflare TIDAK
# menggagalkan instalasi: record yang gagal dilaporkan + instruksi
# manual ditampilkan, instalasi lanjut.
CF_API_BASE="${CF_API_BASE:-https://api.cloudflare.com/client/v4}"
CF_LAST_ERROR=""

cf_json_success() {
    if command -v python3 >/dev/null 2>&1; then
        python3 -c 'import json,sys
try: sys.exit(0 if json.load(sys.stdin).get("success") is True else 1)
except Exception: sys.exit(1)' <<<"$1" 2>/dev/null
        return $?
    fi
    grep -qE '"success"[[:space:]]*:[[:space:]]*true' <<<"$1"
}
cf_json_ids() { # semua .result[].id, satu per baris
    if command -v python3 >/dev/null 2>&1; then
        python3 -c 'import json,sys
try:
    for r in json.load(sys.stdin).get("result") or []:
        if isinstance(r, dict) and r.get("id"): print(r["id"])
except Exception: pass' <<<"$1" 2>/dev/null
        return 0
    fi
    if command -v jq >/dev/null 2>&1; then
        jq -r '.result[]? | .id // empty' <<<"$1" 2>/dev/null || true
        return 0
    fi
    grep -oE '"id"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$1" \
        | sed -E 's/.*"id"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/' || true
}
cf_json_error() {
    local out=""
    if command -v python3 >/dev/null 2>&1; then
        out="$(python3 -c 'import json,sys
try:
    errs = json.load(sys.stdin).get("errors") or []
    print(errs[0].get("message","") if errs else "")
except Exception: print("")' <<<"$1" 2>/dev/null || true)"
    fi
    if [[ -z "$out" ]]; then
        out="$(grep -oE '"message"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$1" | head -n1 \
            | sed -E 's/.*"message"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/' || true)"
    fi
    printf '%s' "$out"
}
cf_api() { # $1=method $2=path $3=data-json (opsional); kredensial hanya di header
    local method="$1" path="$2" data="${3:-}"
    local -a hdr=( -H "Content-Type: application/json" )
    if [[ "${CF_AUTH_MODE:-token}" == "key" ]]; then
        hdr+=( -H "X-Auth-Email: $CF_EMAIL" -H "X-Auth-Key: $CF_API_KEY" )
    else
        hdr+=( -H "Authorization: Bearer $CF_API_TOKEN" )
    fi
    if [[ -n "$data" ]]; then
        curl -sS --max-time 30 --retry 1 -X "$method" "${hdr[@]}" \
            --data "$data" "$CF_API_BASE$path" 2>/dev/null
    else
        curl -sS --max-time 30 --retry 1 -X "$method" "${hdr[@]}" \
            "$CF_API_BASE$path" 2>/dev/null
    fi
}
# Zona untuk sebuah nama: coba nama penuh lalu suffix yang makin pendek
# (vip.example.co.id -> example.co.id -> co.id) sampai API menemukan
# zona aktif. Hasil di-cache per nama di array asosiatif pemanggil
# lewat variabel global CF_ZONE_ID_RESULT/CF_ZONE_NAME_RESULT.
cf_zone_for_name() { # $1=nama host
    local cand="${1,,}" orig="${1,,}"
    CF_ZONE_ID_RESULT=""; CF_ZONE_NAME_RESULT=""
    while [[ "$cand" == *.* ]]; do
        if [[ -n "${CF_ZONE_CACHE[$cand]:-}" ]]; then
            CF_ZONE_ID_RESULT="${CF_ZONE_CACHE[$cand]}"
            CF_ZONE_NAME_RESULT="$cand"
            return 0
        fi
        local body zid
        body="$(cf_api GET "/zones?name=$cand&status=active" || true)"
        if [[ -n "$body" ]] && cf_json_success "$body"; then
            zid="$(cf_json_ids "$body" | head -n1)"
            if [[ -n "$zid" ]]; then
                CF_ZONE_CACHE["$cand"]="$zid"
                CF_ZONE_CACHE["$orig"]="$zid"
                CF_ZONE_ID_RESULT="$zid"
                CF_ZONE_NAME_RESULT="$cand"
                return 0
            fi
        elif [[ -n "$body" ]]; then
            CF_LAST_ERROR="$(cf_json_error "$body")"
        else
            CF_LAST_ERROR="tidak ada jawaban dari API Cloudflare (jaringan/timeout)"
        fi
        cand="${cand#*.}"
    done
    return 1
}
cf_upsert_record() { # $1=tipe $2=nama $3=content
    local type="$1" name="${2,,}" content="${3,,}" data body ids id ok=1
    CF_LAST_ERROR=""
    if ! cf_zone_for_name "$name"; then
        [[ -n "$CF_LAST_ERROR" ]] || CF_LAST_ERROR="zona Cloudflare untuk $name tidak ditemukan (token tidak punya akses?)"
        return 1
    fi
    if [[ "$type" == "NS" ]]; then
        data="{\"type\":\"NS\",\"name\":\"$name\",\"content\":\"$content\",\"ttl\":1}"
    else
        data="{\"type\":\"A\",\"name\":\"$name\",\"content\":\"$content\",\"ttl\":1,\"proxied\":false}"
    fi
    body="$(cf_api GET "/zones/$CF_ZONE_ID_RESULT/dns_records?type=$type&name=$name&per_page=100" || true)"
    if [[ -z "$body" ]] || ! cf_json_success "$body"; then
        CF_LAST_ERROR="$(cf_json_error "$body")"
        [[ -n "$CF_LAST_ERROR" ]] || CF_LAST_ERROR="gagal membaca record $type $name dari API"
        return 1
    fi
    ids="$(cf_json_ids "$body")"
    if [[ -n "$ids" ]]; then
        # Semua record sejenis+senama diperbarui (duplikat IP lama
        # membuat resolusi/validasi kadang pergi ke alamat lama).
        while IFS= read -r id; do
            [[ -n "$id" ]] || continue
            body="$(cf_api PUT "/zones/$CF_ZONE_ID_RESULT/dns_records/$id" "$data" || true)"
            if ! cf_json_success "$body"; then
                ok=0
                CF_LAST_ERROR="$(cf_json_error "$body")"
            fi
        done <<<"$ids"
        [[ "$ok" == "1" ]] && return 0
        [[ -n "$CF_LAST_ERROR" ]] || CF_LAST_ERROR="gagal memperbarui record $type $name"
        return 1
    fi
    body="$(cf_api POST "/zones/$CF_ZONE_ID_RESULT/dns_records" "$data" || true)"
    if cf_json_success "$body"; then
        return 0
    fi
    CF_LAST_ERROR="$(cf_json_error "$body")"
    [[ -n "$CF_LAST_ERROR" ]] || CF_LAST_ERROR="gagal membuat record $type $name"
    return 1
}
cf_manual_instructions() { # $1=ip
    echo -e "${Y} Pointing manual di panel DNS (Cloudflare: proxy DNS only / awan abu-abu):${NC}"
    echo "   A   $DOMAIN_VIP -> $1"
    local _ns
    for _ns in "${NS_TUNNEL:-}" "${NS_HC:-}" "${NS_XRAY:-}"; do
        [[ -n "$_ns" ]] || continue
        # Self-NS delegation (bukti Klmpk v2.9.1): A glue di nama NS
        # sendiri -> IP VPS + NS content = nama NS itu sendiri.
        # Tanpa pola ini Cloudflare menjawab NXDOMAIN untuk NS tunnel.
        echo "   A   $_ns -> $1 (glue, DNS only)"
        echo "   NS  $_ns -> $_ns"
    done
    [[ -n "${NS_NSDNS:-}" ]] && echo "   NS  $NS_NSDNS -> $DOMAIN_VIP"
}
cf_json_zones() { # baris "nama<TAB>id" dari .result[]
    if command -v python3 >/dev/null 2>&1; then
        python3 -c 'import json,sys
try:
    for r in json.load(sys.stdin).get("result") or []:
        if isinstance(r, dict) and r.get("name") and r.get("id"):
            print(r["name"] + "\t" + r["id"])
except Exception: pass' <<<"$1" 2>/dev/null
        return 0
    fi
    if command -v jq >/dev/null 2>&1; then
        jq -r '.result[]? | select(.name and .id) | "\(.name)\t\(.id)"' <<<"$1" 2>/dev/null || true
        return 0
    fi
    # Fallback kasar tanpa python3/jq: pasangan "id"/"name" berurutan.
    grep -oE '"(id|name)"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$1" \
        | sed -E 's/"(id|name)"[[:space:]]*:[[:space:]]*"([^"]*)"/\1 \2/' \
        | awk '$1=="id"{id=$2} $1=="name" && id!=""{print $2"\t"id; id=""}' || true
}
cf_json_total_pages() {
    local out=""
    if command -v python3 >/dev/null 2>&1; then
        out="$(python3 -c 'import json,sys
try: print((json.load(sys.stdin).get("result_info") or {}).get("total_pages") or 1)
except Exception: print(1)' <<<"$1" 2>/dev/null || true)"
    fi
    [[ "$out" =~ ^[0-9]+$ ]] || out="$(grep -oE '"total_pages"[[:space:]]*:[[:space:]]*[0-9]+' <<<"$1" | grep -oE '[0-9]+$' | head -n1)"
    [[ "$out" =~ ^[0-9]+$ ]] || out=1
    printf '%s' "$out"
}
# Mode 3 (v87): email + Global API Key DULU, lalu daftar domain akun
# Cloudflare ditampilkan bernomor untuk dipilih, terakhir prefix host
# (default vip) -> DOMAIN_VIP=<prefix>.<zona>. Kredensial diekspor
# agar cloudflare_autopoint() memakai yang sama tanpa prompt kedua.
# Return 1 = gagal (API/kosong/batal); pemanggil fallback ketik manual.
cf_pick_domain_mode3() { # $1 = tty untuk prompt
    local tty_in="${1:-}" email="" apikey="" body="" page=1 total=1
    local -a zone_names=() zone_ids=()
    email="$(printf '%s' "${CF_EMAIL:-${CLOUDFLARE_EMAIL:-}}" | tr -d '[:space:]')"
    apikey="$(printf '%s' "${CF_API_KEY:-${CLOUDFLARE_API_KEY:-}}" | tr -d '[:space:]')"
    if [[ -z "$email" || -z "$apikey" ]] && [[ -r /etc/ns-panel/cloudflare.conf ]]; then
        [[ -z "$email" ]] && email="$(sed -n 's/^CF_EMAIL=//p' /etc/ns-panel/cloudflare.conf | head -n1 | tr -d '[:space:]')"
        [[ -z "$apikey" ]] && apikey="$(sed -n 's/^CF_API_KEY=//p' /etc/ns-panel/cloudflare.conf | head -n1 | tr -d '[:space:]')"
    fi
    echo ""
    echo -e "${G}Cloudflare (mode NS otomatis):${NC}"
    if [[ -z "$email" || -z "$apikey" ]]; then
        echo -e "${Y}  PERINGATAN: Global API Key memberi akses PENUH ke akun Cloudflare Anda.${NC}"
        echo -e "${Y}  Jangan bagikan ke siapa pun. Key tidak ditampilkan dan tidak${NC}"
        echo -e "${Y}  disimpan kecuali Anda menyetujui nanti.${NC}"
        if [[ -t 0 ]]; then
            read -rp "  Email Cloudflare: " email || email=""
            read -rsp "  Global API Key: " apikey || apikey=""
        elif [[ -n "$tty_in" ]]; then
            read -rp "  Email Cloudflare: " email < "$tty_in" || email=""
            read -rsp "  Global API Key: " apikey < "$tty_in" || apikey=""
        else
            return 1
        fi
        echo ""
        email="$(printf '%s' "$email" | tr -d '[:space:]')"
        apikey="$(printf '%s' "$apikey" | tr -d '[:space:]')"
        if [[ -z "$email" || -z "$apikey" ]]; then
            echo -e "${Y} Email/Global API Key kosong; domain diisi manual.${NC}"
            return 1
        fi
        CF_CRED_FROM_PROMPT=1
    else
        echo "  Memakai kredensial Cloudflare yang sudah ada."
    fi
    CF_AUTH_MODE="key"; CF_EMAIL="$email"; CF_API_KEY="$apikey"
    export CF_EMAIL CF_API_KEY CF_AUTH_MODE CF_CRED_FROM_PROMPT
    echo "  Mengambil daftar domain dari Cloudflare..."
    while (( page <= total && page <= 20 )); do
        body="$(cf_api GET "/zones?per_page=50&page=$page&status=active" || true)"
        if [[ -z "$body" ]] || ! cf_json_success "$body"; then
            CF_LAST_ERROR="$(cf_json_error "$body")"
            echo -e "${R} Gagal mengambil daftar domain Cloudflare: ${CF_LAST_ERROR:-tidak ada jawaban dari API (jaringan/timeout)}${NC}"
            echo -e "${Y} Periksa email/Global API Key, atau isi domain manual di bawah.${NC}"
            return 1
        fi
        total="$(cf_json_total_pages "$body")"
        local _n _id
        while IFS=$'\t' read -r _n _id; do
            [[ -n "$_n" && -n "$_id" ]] || continue
            zone_names+=("$_n"); zone_ids+=("$_id")
        done <<<"$(cf_json_zones "$body")"
        page=$((page+1))
    done
    if (( ${#zone_names[@]} == 0 )); then
        echo -e "${Y} Tidak ada domain aktif di akun Cloudflare ini; isi domain manual di bawah.${NC}"
        return 1
    fi
    echo -e "${G}Pilih domain yang mau digunakan:${NC}"
    local i
    for i in "${!zone_names[@]}"; do
        printf '  %2d) %s\n' "$((i+1))" "${zone_names[$i]}"
    done
    local pick="" zone="" prefix=""
    while true; do
        if [[ -t 0 ]]; then
            read -rp "  Nomor domain [1]: " pick || return 1
        else
            read -rp "  Nomor domain [1]: " pick < "$tty_in" || return 1
        fi
        pick="$(printf '%s' "$pick" | tr -d '[:space:]')"
        [[ -z "$pick" ]] && pick=1
        if [[ "$pick" =~ ^[0-9]+$ ]] && (( pick >= 1 && pick <= ${#zone_names[@]} )); then
            zone="${zone_names[$((pick-1))]}"
            CF_PICKED_ZONE_NAME="$zone"
            CF_PICKED_ZONE_ID="${zone_ids[$((pick-1))]}"
            export CF_PICKED_ZONE_NAME CF_PICKED_ZONE_ID
            break
        fi
        echo -e "${R} Pilihan harus nomor 1-${#zone_names[@]}.${NC}"
    done
    while true; do
        if [[ -t 0 ]]; then
            read -rp "  Prefix host [acak]: " prefix || return 1
        else
            read -rp "  Prefix host [acak]: " prefix < "$tty_in" || return 1
        fi
        prefix="$(printf '%s' "$prefix" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
        # Host acak pendek 4 karakter (2 huruf + 2 alnum) supaya
        # total panjang NS SlowDNS minimal (payload QNAME lebih lega).
        [[ -z "$prefix" ]] && prefix="$(tr -dc 'a-z' </dev/urandom | head -c2)$(tr -dc 'a-z0-9' </dev/urandom | head -c2)"
        prefix="${prefix%.}"
        if [[ "$prefix" == *.* ]]; then
            # Ketik nama host lengkap sekalian: pakai apa adanya.
            if [[ "$prefix" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]]; then
                DOMAIN_VIP="$prefix"; break
            fi
        elif [[ "$prefix" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]]; then
            DOMAIN_VIP="$prefix.$zone"; break
        fi
        echo -e "${R} Prefix tidak valid (huruf, angka, '-'), contoh: vip${NC}"
    done
    echo -e "${G} Domain dipilih: $DOMAIN_VIP (zona $zone)${NC}"
    return 0
}

# Tawarkan + jalankan auto-pointing. $1 = tty untuk prompt (boleh kosong).
# Selalu return 0: kegagalan DNS tidak boleh menggagalkan instalasi.
cloudflare_autopoint() {
    local tty_in="${1:-}" token="" email="" apikey="" cred_source="" ip="" save_ans="" choice=""
    [[ -n "${DOMAIN_VIP:-}" ]] || return 0
    ip="$(printf '%s' "${IP:-}" | tr -d '[:space:]')"
    if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        ip="$(curl -4 -fsS --max-time 10 https://ipv4.icanhazip.com 2>/dev/null | tr -d '[:space:]' || true)"
    fi
    if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
    fi
    # Kredensial: env > file tersimpan (persetujuan instalasi
    # sebelumnya) > prompt pilihan metode. Dua metode didukung:
    # token (Bearer) dan email + Global API Key (X-Auth-*).
    token="$(printf '%s' "${CF_API_TOKEN:-${CLOUDFLARE_API_TOKEN:-}}" | tr -d '[:space:]')"
    email="$(printf '%s' "${CF_EMAIL:-${CLOUDFLARE_EMAIL:-}}" | tr -d '[:space:]')"
    apikey="$(printf '%s' "${CF_API_KEY:-${CLOUDFLARE_API_KEY:-}}" | tr -d '[:space:]')"
    if [[ -n "$email" && -n "$apikey" && "${CF_AUTH_MODE:-}" == "key" ]]; then
        cred_source="env"
    elif [[ -n "$token" ]]; then
        CF_AUTH_MODE="token"; cred_source="env"
    elif [[ -n "$email" && -n "$apikey" ]]; then
        CF_AUTH_MODE="key"; cred_source="env"
    fi
    if [[ -z "$cred_source" && -r /etc/ns-panel/cloudflare.conf ]]; then
        token="$(sed -n 's/^CF_API_TOKEN=//p' /etc/ns-panel/cloudflare.conf | head -n1 | tr -d '[:space:]')"
        email="$(sed -n 's/^CF_EMAIL=//p' /etc/ns-panel/cloudflare.conf | head -n1 | tr -d '[:space:]')"
        apikey="$(sed -n 's/^CF_API_KEY=//p' /etc/ns-panel/cloudflare.conf | head -n1 | tr -d '[:space:]')"
        if [[ -n "$email" && -n "$apikey" ]]; then
            CF_AUTH_MODE="key"; cred_source="tersimpan"
        elif [[ -n "$token" ]]; then
            CF_AUTH_MODE="token"; cred_source="tersimpan"
        fi
    fi
    if [[ -z "$cred_source" ]]; then
        if [[ ! -t 0 && -z "$tty_in" ]]; then
            echo -e "${Y} Auto-pointing Cloudflare dilewati (non-interaktif, kredensial tidak ada).${NC}"
            cf_manual_instructions "${ip:-IP-VPS}"
            return 0
        fi
        echo ""
        echo -e "${G}Auto-pointing Cloudflare (opsional):${NC}"
        echo "  1) API Token (izin Zone.DNS Edit, disarankan)"
        echo "  2) Email + Global API Key (akses PENUH akun Cloudflare)"
        echo "  Enter/kosong = pointing manual. Kredensial tidak ditampilkan"
        echo "  dan tidak disimpan kecuali Anda menyetujui."
        if [[ -t 0 ]]; then
            read -rp "  Pilihan metode [Enter=manual]: " choice || choice=""
        else
            read -rp "  Pilihan metode [Enter=manual]: " choice < "$tty_in" || choice=""
        fi
        choice="$(printf '%s' "$choice" | tr -d '[:space:]')"
        case "$choice" in
            1)
                if [[ -t 0 ]]; then
                    read -rsp "  API Token Cloudflare: " token || token=""
                else
                    read -rsp "  API Token Cloudflare: " token < "$tty_in" || token=""
                fi
                echo ""
                token="$(printf '%s' "$token" | tr -d '[:space:]')"
                if [[ -z "$token" ]]; then
                    echo -e "${Y} Token kosong; pointing manual dipilih.${NC}"
                    cf_manual_instructions "${ip:-IP-VPS}"
                    return 0
                fi
                CF_AUTH_MODE="token"; cred_source="prompt"
                ;;
            2)
                echo -e "${Y}  PERINGATAN: Global API Key memberi akses PENUH ke akun Cloudflare Anda.${NC}"
                echo -e "${Y}  Jangan bagikan ke siapa pun. API Token terbatas lebih aman.${NC}"
                if [[ -t 0 ]]; then
                    read -rp "  Email Cloudflare: " email || email=""
                    read -rsp "  Global API Key: " apikey || apikey=""
                else
                    read -rp "  Email Cloudflare: " email < "$tty_in" || email=""
                    read -rsp "  Global API Key: " apikey < "$tty_in" || apikey=""
                fi
                echo ""
                email="$(printf '%s' "$email" | tr -d '[:space:]')"
                apikey="$(printf '%s' "$apikey" | tr -d '[:space:]')"
                if [[ -z "$email" || -z "$apikey" ]]; then
                    echo -e "${Y} Email/Global API Key kosong; pointing manual dipilih.${NC}"
                    cf_manual_instructions "${ip:-IP-VPS}"
                    return 0
                fi
                CF_AUTH_MODE="key"; cred_source="prompt"
                ;;
            *)
                echo -e "${Y} Pointing manual dipilih.${NC}"
                cf_manual_instructions "${ip:-IP-VPS}"
                return 0
                ;;
        esac
    fi
    if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo -e "${Y} IP publik VPS tidak terdeteksi; auto-pointing dilewati.${NC}"
        cf_manual_instructions "IP-VPS"
        return 0
    fi
    # Ekspor agar tahap auto-point SlowDNS/NSDNS di akhir instalasi
    # memakai kredensial yang sama (idempoten) tanpa prompt kedua.
    CF_API_TOKEN="$token"; CF_EMAIL="$email"; CF_API_KEY="$apikey"
    export CF_API_TOKEN CF_EMAIL CF_API_KEY CF_AUTH_MODE
    declare -gA CF_ZONE_CACHE=()
    if [[ -n "${CF_PICKED_ZONE_NAME:-}" && -n "${CF_PICKED_ZONE_ID:-}" ]]; then
        CF_ZONE_CACHE["$CF_PICKED_ZONE_NAME"]="$CF_PICKED_ZONE_ID"
        CF_ZONE_CACHE["$DOMAIN_VIP"]="$CF_PICKED_ZONE_ID"
    fi
    echo -e "${G} Auto-pointing Cloudflare untuk $DOMAIN_VIP -> $ip ...${NC}"
    local ok=0 fail_n=0 _ns
    if cf_upsert_record A "$DOMAIN_VIP" "$ip"; then
        ok=$((ok+1)); echo -e "${G}  [OK] A   $DOMAIN_VIP -> $ip (DNS only)${NC}"
    else
        fail_n=$((fail_n+1)); echo -e "${R}  [GAGAL] A   $DOMAIN_VIP -> $ip: ${CF_LAST_ERROR:-tidak diketahui}${NC}"
    fi
    # Self-NS delegation untuk NS 1FTunnel/HC/Xray (bukti installer
    # Klmpk v2.9.1): record A glue di nama NS itu sendiri -> IP VPS,
    # lalu record NS dengan content = nama NS itu sendiri. Tanpa
    # pola ini Cloudflare menjawab NXDOMAIN dan SlowDNS tidak konek.
    # NSDNS di bawah TETAP pola lama NS -> Host (terbukti konek).
    for _ns in "${NS_TUNNEL:-}" "${NS_HC:-}" "${NS_XRAY:-}"; do
        [[ -n "$_ns" ]] || continue
        if cf_upsert_record A "$_ns" "$ip"; then
            ok=$((ok+1)); echo -e "${G}  [OK] A   $_ns -> $ip (glue, DNS only)${NC}"
        else
            fail_n=$((fail_n+1)); echo -e "${R}  [GAGAL] A   $_ns -> $ip: ${CF_LAST_ERROR:-tidak diketahui}${NC}"
        fi
        if cf_upsert_record NS "$_ns" "$_ns"; then
            ok=$((ok+1)); echo -e "${G}  [OK] NS  $_ns -> $_ns${NC}"
        else
            fail_n=$((fail_n+1)); echo -e "${R}  [GAGAL] NS  $_ns -> $_ns: ${CF_LAST_ERROR:-tidak diketahui}${NC}"
        fi
    done
    if [[ -n "${NS_NSDNS:-}" ]]; then
        if cf_upsert_record NS "$NS_NSDNS" "$DOMAIN_VIP"; then
            ok=$((ok+1)); echo -e "${G}  [OK] NS  $NS_NSDNS -> $DOMAIN_VIP${NC}"
        else
            fail_n=$((fail_n+1)); echo -e "${R}  [GAGAL] NS  $NS_NSDNS -> $DOMAIN_VIP: ${CF_LAST_ERROR:-tidak diketahui}${NC}"
        fi
    fi
    echo " Auto-pointing selesai: $ok berhasil, $fail_n gagal."
    if (( fail_n > 0 )); then
        echo -e "${Y} Instalasi tetap dilanjutkan. Buat/perbaiki record yang gagal secara manual:${NC}"
        cf_manual_instructions "$ip"
    else
        echo -e "${G} Semua record dibuat. Tunggu propagasi DNS 1-5 menit.${NC}"
    fi
    # Simpan kredensial hanya atas persetujuan eksplisit (untuk update nanti).
    if { [[ "$cred_source" == "prompt" ]] || [[ -n "${CF_CRED_FROM_PROMPT:-}" ]]; } && { [[ -t 0 ]] || [[ -n "$tty_in" ]]; }; then
        if [[ -t 0 ]]; then
            read -rp "  Simpan kredensial ke /etc/ns-panel/cloudflare.conf (0600) untuk update berikutnya? [y/N]: " save_ans || save_ans=""
        else
            read -rp "  Simpan kredensial ke /etc/ns-panel/cloudflare.conf (0600) untuk update berikutnya? [y/N]: " save_ans < "$tty_in" || save_ans=""
        fi
        save_ans="$(printf '%s' "$save_ans" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
        if [[ "$save_ans" == "y" || "$save_ans" == "ya" ]]; then
            if install -d -o root -g root -m 0700 /etc/ns-panel 2>/dev/null \
                && ( umask 077; { printf 'CF_AUTH_MODE=%s\n' "$CF_AUTH_MODE"; \
                        [[ "$CF_AUTH_MODE" == "key" ]] && printf 'CF_EMAIL=%s\nCF_API_KEY=%s\n' "$email" "$apikey"; \
                        [[ "$CF_AUTH_MODE" == "token" ]] && printf 'CF_API_TOKEN=%s\n' "$token"; \
                    } > /etc/ns-panel/cloudflare.conf ) \
                && chmod 0600 /etc/ns-panel/cloudflare.conf; then
                echo -e "${G} Kredensial tersimpan (0600, root saja).${NC}"
            else
                echo -e "${Y} Kredensial gagal disimpan; instalasi tetap dilanjutkan.${NC}"
            fi
        else
            echo " Kredensial tidak disimpan."
        fi
    fi
    unset token apikey
    return 0
}

input_domain_ns() {
    clear
    echo -e "${Y}┌──────────────────────────────────────────┐${NC}"
    echo -e "${Y}│${NC}          ${G}INPUT DOMAIN & NS SLOWDNS${NC}        ${Y}│${NC}"
    echo -e "${Y}└──────────────────────────────────────────┘${NC}"
    echo ""
    # Validasi hostname ketat: domain/NS disubstitusi ke sed (s/xxx/.../),
    # ditulis ke config, dan dipakai sebagai CN sertifikat. Karakter seperti
    # '/', '&' atau '\' akan merusak config (dulu hanya dicek mengandung '.').
    # Catatan: pola harus \. (satu backslash); \\. menolak semua domain valid.
    local host_re='^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$'
    # Env (dipakai NS Installer): NS_INSTALLER_* + legacy DOMAIN_VIP/NS_VIP
    # (NS_VIP lama = nama NS HC).
    [[ -z "${DOMAIN_VIP:-}" ]] && DOMAIN_VIP="${NS_INSTALLER_HOST:-}"
    [[ -z "${NS_TUNNEL:-}" ]] && NS_TUNNEL="${NS_INSTALLER_NS_TUNNEL:-}"
    [[ -z "${NS_HC:-}" ]] && NS_HC="${NS_VIP:-}"
    [[ -z "${NS_HC:-}" ]] && NS_HC="${NS_INSTALLER_NS_HC:-}"
    [[ -z "${NS_XRAY:-}" ]] && NS_XRAY="${NS_INSTALLER_NS_XRAY:-}"
    # Alias env NS Installer (mode SlowDNS): SLOWDNS_*_DOMAIN.
    [[ -z "${DOMAIN_VIP:-}" ]] && DOMAIN_VIP="${SLOWDNS_VPS_HOST:-}"
    [[ -z "${NS_TUNNEL:-}" ]] && NS_TUNNEL="${SLOWDNS_SSH_DOMAIN:-}"
    [[ -z "${NS_HC:-}" ]] && NS_HC="${SLOWDNS_HC_DOMAIN:-}"
    [[ -z "${NS_XRAY:-}" ]] && NS_XRAY="${SLOWDNS_XRAY_DOMAIN:-}"
    # NSDNS (SlowDNS sendiri, label nsinject-XXXX): nama yang sudah /
    # akan di-pointing NS Installer. Kosong = dibuat otomatis saat
    # install (nsinject-XXXX.<host>) lalu di-pointing server bila
    # kredensial Cloudflare env diberikan.
    [[ -z "${NS_NSDNS:-}" ]] && NS_NSDNS="${SLOWDNS_NSDNS_DOMAIN:-}"
    [[ -z "${NS_NSDNS:-}" ]] && NS_NSDNS="${NSDNS_DOMAIN:-}"
    [[ -z "${NS_NSDNS:-}" ]] && NS_NSDNS="${NS_INSTALLER_NS_NSDNS:-}"
    load_installer_domains
    NS_NSDNS="$(printf '%s' "${NS_NSDNS:-}" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
    NS_NSDNS="${NS_NSDNS%.}"
    local from_stdin=0 shown_prompt=0
    # stdin pipa (NS Installer memberi makan 4 baris: Host, NS tunnel,
    # NS HC, NS Xray; baris ke-5 opsional: NS NSDNS nsinject-XXXX).
    # Installer lama hanya 2 baris: Host + NS HC.
    # JUMLAH BARIS DIHITUNG DULU sebelum memetakan: pemetaan lama
    # menaruh baris 2 ke NS_TUNNEL lalu memeriksa NS_TUNNEL kosong,
    # yang tidak akan pernah benar, sehingga NS HC lama salah jalur.
    # stdin hanya dibaca bila masih ada field kosong (env/kontrak
    # lengkap = stdin tidak disentuh, sisa input milik langkah lain).
    if [[ ! -t 0 ]] && { [[ -z "${DOMAIN_VIP:-}" ]] || [[ -z "${NS_TUNNEL:-}" ]] || [[ -z "${NS_HC:-}" ]] || [[ -z "${NS_XRAY:-}" ]]; }; then
        local -a _lines=()
        local _line=""
        while (( ${#_lines[@]} < 5 )); do
            if IFS= read -r _line; then
                _lines+=("$(printf '%s' "$_line" | tr -d '[:space:]')")
            elif [[ -n "$_line" ]]; then
                # Baris terakhir tanpa newline penutup tetap dihitung.
                _lines+=("$(printf '%s' "$_line" | tr -d '[:space:]')")
                break
            else
                break
            fi
        done
        if (( ${#_lines[@]} > 0 )) && [[ -n "${_lines[0]}" ]]; then
            from_stdin=1
            [[ -z "${DOMAIN_VIP:-}" ]] && DOMAIN_VIP="${_lines[0]}"
            if (( ${#_lines[@]} == 2 )); then
                # Legacy 2 baris: baris 2 = NS HC (bukan NS tunnel).
                [[ -z "${NS_HC:-}" ]] && NS_HC="${_lines[1]}"
            else
                (( ${#_lines[@]} >= 2 )) && [[ -z "${NS_TUNNEL:-}" ]] && NS_TUNNEL="${_lines[1]}"
                (( ${#_lines[@]} >= 3 )) && [[ -z "${NS_HC:-}" ]] && NS_HC="${_lines[2]}"
                (( ${#_lines[@]} >= 4 )) && [[ -z "${NS_XRAY:-}" ]] && NS_XRAY="${_lines[3]}"
                (( ${#_lines[@]} >= 5 )) && [[ -z "${NS_NSDNS:-}" ]] && NS_NSDNS="${_lines[4],,}"
                NS_NSDNS="${NS_NSDNS%.}"
            fi
        fi
    fi
    # Prompt interaktif untuk field yang masih kosong (stdin terminal).
    # Bila stdin pipa dan field kurang, coba /dev/tty; bila tidak ada,
    # gagal dengan pesan jelas (jangan menebak nama diam-diam).
    local tty_in=""
    # -r /dev/tty bisa benar walau tidak ada terminal pengendali
    # (buka gagal "No such device"); uji buka sungguhan di subshell.
    if (exec 3</dev/tty) 2>/dev/null; then tty_in="/dev/tty"; fi
    prompt_one() { # $1=var $2=label $3=boleh-kosong(0/1)
        local var="$1" label="$2" allow_empty="$3" val=""
        while true; do
            if [[ -t 0 ]]; then
                read -rp "  $label : " val || return 1
            elif [[ -n "$tty_in" ]]; then
                read -rp "  $label : " val < "$tty_in" || return 1
            else
                return 1
            fi
            val="$(printf '%s' "$val" | tr -d '[:space:]')"
            if [[ -z "$val" ]]; then
                [[ "$allow_empty" == "1" ]] && { printf -v "$var" '%s' ""; return 0; }
                echo -e "${R} $label wajib diisi.${NC}"
                continue
            fi
            [[ "$val" =~ $host_re ]] || { echo -e "${R} Masukkan nama domain yang valid (huruf, angka, '-', '.'), contoh: vip.example.com${NC}"; continue; }
            printf -v "$var" '%s' "$val"
            return 0
        done
    }
    # Validasi akhir untuk SEMUA jalur (env/kontrak/stdin/prompt):
    # dulu hanya prompt yang divalidasi, nilai env/stdin yang rusak
    # lolos ke sed/config/sertifikat. Ketiga NS juga wajib berbeda
    # satu sama lain (merged installer memakai 3 jalur terpisah).
    validate_domains() {
        local _name _val
        for _name in DOMAIN_VIP NS_TUNNEL NS_HC NS_XRAY NS_NSDNS; do
            _val="${!_name:-}"
            [[ -z "$_val" ]] && continue
            if [[ ! "$_val" =~ $host_re ]]; then
                echo -e "${R} $_name tidak valid: '$_val' (harus hostname, contoh: vip.example.com).${NC}"
                return 1
            fi
        done
        local _a="${NS_TUNNEL,,}" _b="${NS_HC,,}" _c="${NS_XRAY,,}" _d="${NS_NSDNS,,}"
        if [[ -n "$_a" && -n "$_b" && "$_a" == "$_b" ]] || \
           [[ -n "$_a" && -n "$_c" && "$_a" == "$_c" ]] || \
           [[ -n "$_b" && -n "$_c" && "$_b" == "$_c" ]] || \
           [[ -n "$_d" && ( "$_d" == "$_a" || "$_d" == "$_b" || "$_d" == "$_c" ) ]]; then
            echo -e "${R} NS 1FTunnel, NS HC, NS Xray, dan NS NSDNS harus nama yang berbeda-beda.${NC}"
            return 1
        fi
        # Label pertama NSDNS wajib nsinject-XXXX (routing iptables).
        if [[ -n "$_d" && ! "$_d" =~ ^nsinject-[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]]; then
            echo -e "${R} NS_NSDNS tidak valid: '$_d' (harus nsinject-XXXX.<zona>, contoh: nsinject-ab12.example.com).${NC}"
            return 1
        fi
        return 0
    }
    # Menu pilihan mode domain (hanya interaktif & domain belum preset).
    local domain_mode=""
    if [[ -z "${DOMAIN_VIP:-}" && "$from_stdin" == "0" ]] && { [[ -t 0 ]] || [[ -n "$tty_in" ]]; }; then
        echo -e "${G}Pilih mode domain:${NC}"
        echo "  1) Domain utama saja (tanpa NS, SlowDNS dilewati, bisa diatur nanti dari menu)"
        echo "  2) Domain utama + NS SlowDNS (isi NS 1FTunnel, NS HC, NS Xray, NS NSDNS opsional)"
        echo "  3) Cloudflare: masuk email + Global API Key, pilih domain, NS acak otomatis (ns-xxxx)"
        local _choice=""
        while true; do
            if [[ -t 0 ]]; then
                read -rp "  Pilihan [1]: " _choice || { echo "Dibatalkan (input tertutup)."; exit 1; }
            else
                read -rp "  Pilihan [1]: " _choice < "$tty_in" || { echo "Dibatalkan (input tertutup)."; exit 1; }
            fi
            _choice="$(printf '%s' "$_choice" | tr -d '[:space:]')"
            [[ -z "$_choice" ]] && _choice=1
            case "$_choice" in 1|2|3) domain_mode="$_choice"; break ;;
                *) echo -e "${R} Pilihan harus 1, 2, atau 3.${NC}" ;;
            esac
        done
        echo ""
    fi
    if [[ "$domain_mode" == "3" && -z "${DOMAIN_VIP:-}" ]]; then
        shown_prompt=1
        # Email + Global API Key dulu, pilih domain dari akun, prefix
        # host; gagal = fallback ketik domain manual di bawah.
        cf_pick_domain_mode3 "$tty_in" || true
    fi
    if [[ -z "${DOMAIN_VIP:-}" ]]; then
        shown_prompt=1
        prompt_one DOMAIN_VIP "Masukan Domain      " 0 || { echo -e "${R} Domain VPS wajib diisi.${NC}"; exit 1; }
    fi
    if [[ "$domain_mode" == "1" ]]; then
        validate_domains || exit 1
        NS_SKIP_SETUP=1
        echo -e "${Y} Mode domain utama saja: SlowDNS dilewati, bisa diatur nanti dari menu [05].${NC}"
        cloudflare_autopoint "$tty_in"
        pasang_domain
        return 0
    fi
    if [[ "$domain_mode" == "3" ]]; then
        local _labels
        _labels="$(awk -F. '{print NF}' <<<"$DOMAIN_VIP")"
        if (( _labels < 2 )); then
            echo -e "${R} Domain harus punya minimal 2 bagian (contoh: example.com) untuk NS otomatis.${NC}"
            exit 1
        fi
        # Nama NS acak PENDEK: label 4 karakter langsung di bawah
        # ZONA (bukan bersarang di bawah host, tanpa awalan ns-),
        # contoh ab12.nsstore.qzz.io -- total panjang NS minimal
        # supaya payload SlowDNS di QNAME tidak terpotong resolver.
        local _zone="${CF_PICKED_ZONE_NAME:-}"
        if [[ -z "$_zone" ]]; then
            if (( _labels >= 3 )); then _zone="${DOMAIN_VIP#*.}"; else _zone="$DOMAIN_VIP"; fi
        fi
        local _rand_ns=() _cand _taken
        while (( ${#_rand_ns[@]} < 3 )); do
            _cand="$(tr -dc 'a-z' </dev/urandom | head -c2)$(tr -dc 'a-z0-9' </dev/urandom | head -c2).$_zone"
            [[ "$_cand" =~ ^[a-z]{2}[a-z0-9]{2}\. ]] || continue
            _taken=0
            for _x in "${_rand_ns[@]}" "${DOMAIN_VIP:-}" "${NS_NSDNS:-}"; do
                [[ "${_cand,,}" == "${_x,,}" ]] && _taken=1
            done
            (( _taken == 0 )) && _rand_ns+=("$_cand")
        done
        NS_TUNNEL="${_rand_ns[0]}"
        NS_HC="${_rand_ns[1]}"
        NS_XRAY="${_rand_ns[2]}"
        echo -e "${Y} NS acak otomatis: $NS_TUNNEL, $NS_HC, $NS_XRAY${NC}"
        echo -e "${Y} Record A/NS ketiga NS acak itu bisa dibuat otomatis lewat Cloudflare di langkah berikutnya, atau manual di DNS provider mengarah ke IP VPS ini (${IP:-IP VPS}).${NC}"
    fi
    # NS: ketiga-tiganya wajib bila SlowDNS dipasang; ketiganya kosong =
    # lewati SlowDNS (atur nanti lewat menu [05] opsi 10).
    if [[ -z "${NS_TUNNEL:-}" || -z "${NS_HC:-}" || -z "${NS_XRAY:-}" ]]; then
        if [[ "$from_stdin" == "1" && -z "$tty_in" && ! -t 0 ]]; then
            echo -e "${R} Nama domain terowongan belum lengkap (butuh 4 nama: Host, NS tunnel, NS HC, NS Xray; baris ke-5 opsional NS NSDNS).${NC}"
            echo -e "${R} NS Installer lama hanya mengirim 2 nama -- update NS Installer ke versi baru, atau jalankan setup.sh manual dan isi keempat nama.${NC}"
            exit 1
        fi
        shown_prompt=1
        if [[ -z "${NS_TUNNEL:-}" && -z "${NS_HC:-}" && -z "${NS_XRAY:-}" ]]; then
            echo -e "${Y} NS SlowDNS (kosongkan ketiganya = atur nanti dari menu [05]).${NC}"
        fi
        prompt_one NS_TUNNEL "Masukan NS 1FTunnel " 1 || { echo -e "${R} NS 1FTunnel wajib diisi (atau kosongkan ketiganya).${NC}"; exit 1; }
        prompt_one NS_HC "Masukan NS HC       " 1 || { echo -e "${R} NS HC wajib diisi (atau kosongkan ketiganya).${NC}"; exit 1; }
        prompt_one NS_XRAY "Masukan NS Xray     " 1 || { echo -e "${R} NS Xray wajib diisi (atau kosongkan ketiganya).${NC}"; exit 1; }
        if [[ -z "${NS_NSDNS:-}" ]]; then
            echo -e "${Y} NS NSDNS (SlowDNS sendiri) kosongkan = otomatis nsinject-XXXX.${DOMAIN_VIP:-<host>}.${NC}"
            prompt_one NS_NSDNS "Masukan NS NSDNS    " 1 || { echo -e "${R} NS NSDNS tidak valid (atau kosongkan untuk otomatis).${NC}"; exit 1; }
            NS_NSDNS="${NS_NSDNS,,}"; NS_NSDNS="${NS_NSDNS%.}"
        fi
        if [[ -z "${NS_TUNNEL:-}" && -z "${NS_HC:-}" && -z "${NS_XRAY:-}" ]]; then
            validate_domains || exit 1
            NS_SKIP_SETUP=1
            if [[ -n "${NS_NSDNS:-}" ]]; then
                echo -e "${Y} NS SlowDNS merged dilewati; NSDNS ($NS_NSDNS) tetap dipasang.${NC}"
            else
                echo -e "${Y} NS SlowDNS dilewati. Anda dapat mengaturnya nanti melalui menu [05].${NC}"
            fi
            cloudflare_autopoint "$tty_in"
            pasang_domain
            return 0
        fi
        if [[ -z "${NS_TUNNEL:-}" || -z "${NS_HC:-}" || -z "${NS_XRAY:-}" ]]; then
            echo -e "${R} Ketiga NS harus diisi semua (atau kosongkan ketiganya).${NC}"
            exit 1
        fi
    fi
    validate_domains || exit 1
    NS_SKIP_SETUP=0
    # Ringkasan + konfirmasi (hanya bila ada prompt yang ditampilkan).
    if [[ "$shown_prompt" == "1" ]]; then
        echo ""
        echo -e "${G}Ringkasan:${NC}"
        echo "  Host VPS    : $DOMAIN_VIP"
        echo "  NS 1FTunnel : $NS_TUNNEL"
        echo "  NS HC       : $NS_HC"
        echo "  NS Xray     : $NS_XRAY"
        echo "  NS NSDNS    : ${NS_NSDNS:-otomatis nsinject-XXXX.$DOMAIN_VIP}"
        echo "  IP VPS      : ${IP:-?}"
        local confirm=""
        if [[ -t 0 ]]; then
            read -rp "  Lanjutkan instalasi? [Y/n]: " confirm || { echo "Dibatalkan (input tertutup)."; exit 1; }
        elif [[ -n "$tty_in" ]]; then
            read -rp "  Lanjutkan instalasi? [Y/n]: " confirm < "$tty_in" || { echo "Dibatalkan (input tertutup)."; exit 1; }
        fi
        confirm="$(printf '%s' "$confirm" | tr -d '[:space:]')"
        if [[ "$confirm" == "n" || "$confirm" == "N" ]]; then
            echo "Dibatalkan. Tidak ada yang diubah."
            exit 1
        fi
    fi
    echo ""
    cloudflare_autopoint "$tty_in"
    pasang_domain
}
input_domain_ns

clear
echo -e "${Y}----------------------------------------------------------${NC}"
echo -e " Dev > Script ${Y}(${NC}${G} Stable Edition ${NC}${Y})${NC}"
echo -e " This Will Quick Setup VPN Server On Your Server"
echo -e "${Y}----------------------------------------------------------${NC}"
echo ""
sleep 1

if [[ $( uname -m | awk '{print $1}' ) == "x86_64" ]]; then
    echo -e "${OK} Your Architecture Is Supported ( ${G}$( uname -m )${NC} )"
else
    echo -e "${ERROR} Your Architecture Is Not Supported ( ${G}$( uname -m )${NC} )"
    exit 1
fi

if [[ $( cat /etc/os-release | grep -w ID | head -n1 | sed 's/=//g' | sed 's/"//g' | sed 's/ID//g' ) == "ubuntu" ]]; then
    echo -e "${OK} Your OS Is Supported ( ${G}$( cat /etc/os-release | grep -w PRETTY_NAME | head -n1 | sed 's/=//g' | sed 's/"//g' | sed 's/PRETTY_NAME//g' )${NC} )"
elif [[ $( cat /etc/os-release | grep -w ID | head -n1 | sed 's/=//g' | sed 's/"//g' | sed 's/ID//g' ) == "debian" ]]; then
    echo -e "${OK} Your OS Is Supported ( ${G}$( cat /etc/os-release | grep -w PRETTY_NAME | head -n1 | sed 's/=//g' | sed 's/"//g' | sed 's/PRETTY_NAME//g' )${NC} )"
else
    echo -e "${ERROR} Your OS Is Not Supported ( ${Y}$( cat /etc/os-release | grep -w PRETTY_NAME | head -n1 | sed 's/=//g' | sed 's/"//g' | sed 's/PRETTY_NAME//g' )${NC} )"
    exit 1
fi

if [[ $IP == "" ]]; then
    echo -e "${ERROR} IP Address ( ${Y}Not Detected${NC} )"
else
    echo -e "${OK} IP Address ( ${G}$IP${NC} )"
fi

echo -e "${OK} Memulai instalasi tanpa prompt tambahan."
clear
if [ "${EUID}" -ne 0 ]; then
		echo "You need to run this script as root"
		exit 1
fi
if [ "$(systemd-detect-virt)" == "openvz" ]; then
		echo "OpenVZ is not supported"
		exit 1
fi
MYIP=$(curl -sS ipv4.icanhazip.com)
echo -e "\e[32mloading...\e[0m"
clear

apt-get install "${APT_ARGS[@]}" ruby
gem install lolcat
apt-get install "${APT_ARGS[@]}" wondershaper || true
clear
REPO="${REPO:-https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/}"
case "$REPO" in https://*) ;; *) echo "REPO harus HTTPS"; exit 1;; esac
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

fetch_file() {
    local rel="$1"
    local dst="$2"
    mkdir -p "$(dirname "$dst")"
    # Tulis ke file sementara lalu mv: menimpa binary yang sedang jalan
    # gagal "Text file busy" saat install ulang.
    local _tmp="${dst}.tmp.$$"
    if [ -f "${SCRIPT_DIR}/${rel}" ]; then
        cp -f "${SCRIPT_DIR}/${rel}" "$_tmp" || { rm -f "$_tmp"; return 1; }
    elif [ -n "${REPO:-}" ]; then
        wget -q -O "$_tmp" "${REPO}${rel}" || curl -fsSL "${REPO}${rel}" -o "$_tmp" || { rm -f "$_tmp"; return 1; }
    else
        echo "Error: ${rel} not found locally" >&2
        return 1
    fi
    [[ -s "$_tmp" ]] || { rm -f "$_tmp"; return 1; }
    chmod --reference="$dst" "$_tmp" 2>/dev/null || true
    mv -f "$_tmp" "$dst" || { rm -f "$_tmp"; return 1; }
}

run_file() {
    local rel="$1"
    local tmp="/tmp/$(basename "$rel")"
    fetch_file "$rel" "$tmp"
    chmod +x "$tmp"
    bash "$tmp"
}

if [ -f "${SCRIPT_DIR}/media/srcbuild" ]; then
    source "${SCRIPT_DIR}/media/srcbuild"
fi

unify_versions() {
    clear
    print_install "Menyamakan versi service dari source resmi"
    if ! declare -F sb_nginx >/dev/null 2>&1; then
        echo -e "${Y} Modul srcbuild tidak ditemukan, versi mengikuti repo OS${NC}"
        sleep 2
        return 0
    fi
    local b
    for b in sb_nginx sb_haproxy sb_openvpn sb_dropbear; do
        if "$b"; then
            echo -e "${G} [OK]${NC} $b"
        else
            echo -e "${Y} [SKIP]${NC} $b gagal build, pakai binary repo OS"
        fi
    done
    if command -v nginx >/dev/null 2>&1 && ! nginx -t >/dev/null 2>&1; then
        [ -f /usr/sbin/nginx.repo ] && cp -f /usr/sbin/nginx.repo /usr/sbin/nginx
        echo -e "${Y} nginx hasil build menolak config, kembali ke versi repo${NC}"
    fi
    if command -v haproxy >/dev/null 2>&1 && ! haproxy -f /etc/haproxy/haproxy.cfg -c -q >/dev/null 2>&1; then
        if [ -f /usr/sbin/haproxy.repo ]; then
            cp -f /usr/sbin/haproxy.repo /usr/sbin/haproxy
            echo -e "${Y} haproxy hasil build menolak config, kembali ke versi repo${NC}"
        fi
    fi
    for s in nginx haproxy dropbear openvpn-server@server-tcp openvpn-server@server-udp; do
        systemctl restart "$s" >/dev/null 2>&1 || true
    done
    sb_report
    print_success "Versi service seragam"
}

restart_enable() {
    systemctl daemon-reload >/dev/null 2>&1 || true
    for svc in "$@"; do
        systemctl enable --now "$svc" >/dev/null 2>&1 || systemctl restart "$svc" >/dev/null 2>&1 || true
    done
}

start=$(date +%s)
secs_to_human() {
    echo "Installation time : $((${1} / 3600)) hours $(((${1} / 60) % 60)) minute's $((${1} % 60)) seconds"
}
function print_ok() {
    echo -e "${OK} ${C} $1 ${FONT}"
}
function print_install() {
	echo -e "${G} =============================== ${FONT}"
    echo -e "${Y} # $1 ${FONT}"
	echo -e "${G} =============================== ${FONT}"
    sleep 1
}

function print_error() {
    echo -e "${ERROR} ${RB} $1 ${FONT}"
}

function print_success() {
    if [[ 0 -eq $? ]]; then
		echo -e "${G} =============================== ${FONT}"
        echo -e "${G} # $1 berhasil dipasang"
		echo -e "${G} =============================== ${FONT}"
        sleep 2
    fi
}

function is_root() {
    if [[ 0 == "$UID" ]]; then
        print_ok "Root user Start installation process"
    else
        print_error "The current user is not the root user, please switch to the root user and run the script again"
    fi

}

print_install "Membuat direktori xray"
    mkdir -p /etc/xray
    curl -s ifconfig.me > /etc/xray/ipvps
    touch /etc/xray/domain
    mkdir -p /var/log/xray
    chown www-data.www-data /var/log/xray
    chmod +x /var/log/xray
    touch /var/log/xray/access.log
    touch /var/log/xray/error.log
    mkdir -p /var/lib/kyt >/dev/null 2>&1
    while IFS=":" read -r a b; do
    case $a in
        "MemTotal") ((mem_used+=${b/kB})); mem_total="${b/kB}" ;;
        "Shmem") ((mem_used+=${b/kB}))  ;;
        "MemFree" | "Buffers" | "Cached" | "SReclaimable")
        mem_used="$((mem_used-=${b/kB}))"
    ;;
    esac
    done < /proc/meminfo
    Ram_Usage="$((mem_used / 1024))"
    Ram_Total="$((mem_total / 1024))"
    export tanggal=`date -d "0 days" +"%d-%m-%Y - %X" `
    export OS_Name=$( cat /etc/os-release | grep -w PRETTY_NAME | head -n1 | sed 's/PRETTY_NAME//g' | sed 's/=//g' | sed 's/"//g' )
    export Kernel=$( uname -r )
    export Arch=$( uname -m )
    export IP=$( curl -s https://ipinfo.io/ip/ )

function first_setup(){
    timedatectl set-timezone Asia/Jakarta || true
    configure_noninteractive
    print_success "Directory Xray"
    echo "Setup Dependencies ${PRETTY_NAME}"
    prepare_debian10_repo
    apt-get update -y
    if [[ "${ID}" == "debian" && ("${VERSION_ID%%.*}" == "12" || "${VERSION_ID%%.*}" == "13") ]]; then
        if ! grep -q "backports" /etc/apt/sources.list /etc/apt/sources.list.d/*.list 2>/dev/null; then
            echo "deb http://deb.debian.org/debian ${VERSION_CODENAME}-backports main" > /etc/apt/sources.list.d/backports.list
            apt-get update -y >/dev/null 2>&1 || true
        fi
        apt-get install "${APT_ARGS[@]}" --no-install-recommends ca-certificates curl wget gnupg lsb-release debconf-utils apt-transport-https
    else
        apt-get install "${APT_ARGS[@]}" --no-install-recommends software-properties-common ca-certificates curl wget gnupg lsb-release debconf-utils apt-transport-https
    fi
    apt-get install "${APT_ARGS[@]}" haproxy
    systemctl enable haproxy >/dev/null 2>&1 || true
}

clear
function nginx_install() {
    if [[ $(cat /etc/os-release | grep -w ID | head -n1 | sed 's/=//g' | sed 's/"//g' | sed 's/ID//g') == "ubuntu" ]]; then
        print_install "Setup nginx For OS Is $(cat /etc/os-release | grep -w PRETTY_NAME | head -n1 | sed 's/=//g' | sed 's/"//g' | sed 's/PRETTY_NAME//g')"
        apt-get install "${APT_ARGS[@]}" nginx 
    elif [[ $(cat /etc/os-release | grep -w ID | head -n1 | sed 's/=//g' | sed 's/"//g' | sed 's/ID//g') == "debian" ]]; then
        print_install "Setup nginx For OS Is $(cat /etc/os-release | grep -w PRETTY_NAME | head -n1 | sed 's/=//g' | sed 's/"//g' | sed 's/PRETTY_NAME//g')"
        apt-get install "${APT_ARGS[@]}" nginx 
    else
        echo -e " Your OS Is Not Supported ( ${Y}$(cat /etc/os-release | grep -w PRETTY_NAME | head -n1 | sed 's/=//g' | sed 's/"//g' | sed 's/PRETTY_NAME//g')${FONT} )"
    fi
}

function base_package() {
    clear
    print_install "Menginstall Packet Yang Dibutuhkan"
    apt-get install "${APT_ARGS[@]}" zip pwgen openssl netcat-openbsd socat cron bash-completion openssh-server at
    systemctl enable atd >/dev/null 2>&1 || true
    systemctl start atd >/dev/null 2>&1 || true
    apt-get install "${APT_ARGS[@]}" figlet
    apt-get update -y
    apt-get upgrade "${APT_ARGS[@]}"
    apt-get dist-upgrade "${APT_ARGS[@]}"
    systemctl enable chronyd >/dev/null 2>&1 || true
    systemctl restart chronyd >/dev/null 2>&1 || true
    systemctl enable chrony >/dev/null 2>&1 || true
    systemctl restart chrony >/dev/null 2>&1 || true
    chronyc sourcestats -v
    chronyc tracking -v
    apt-get install "${APT_ARGS[@]}" ntpdate >/dev/null 2>&1 || true
    ntpdate pool.ntp.org >/dev/null 2>&1 || true
    apt-get install "${APT_ARGS[@]}" sudo
    apt-get clean
    apt-get autoremove "${APT_ARGS[@]}"
    apt-get install "${APT_ARGS[@]}" debconf-utils
    apt-get remove --purge "${APT_ARGS[@]}" exim4 || true
    # v82: jangan bongkar firewall yang sudah ada (ufw/firewalld dipertahankan)
    apt-get install "${APT_ARGS[@]}" --no-install-recommends software-properties-common >/dev/null 2>&1 || true
    echo iptables-persistent iptables-persistent/autosave_v4 boolean true | debconf-set-selections
    echo iptables-persistent iptables-persistent/autosave_v6 boolean true | debconf-set-selections
    COMMON_PKGS="vnstat libnss3-dev libnspr4-dev pkg-config libpam0g-dev libcap-ng-dev libcap-ng-utils libselinux1-dev libcurl4-nss-dev flex bison make libnss3-tools libevent-dev bc rsyslog dos2unix zlib1g-dev libssl-dev libsqlite3-dev sed dirmngr libxml-parser-perl build-essential gcc g++ python3 python3-pip htop lsof tar wget curl ruby zip unzip p7zip-full libc6 util-linux msmtp-mta ca-certificates bsd-mailx iptables iptables-persistent netfilter-persistent net-tools openssl gnupg gnupg2 lsb-release cmake git screen socat xz-utils apt-transport-https dnsutils cron bash-completion ntpdate chrony jq openvpn easy-rsa python-is-python3"
    local skip=""
    for pkg in $COMMON_PKGS; do
        apt-get install "${APT_ARGS[@]}" "$pkg" >/dev/null 2>&1 || skip="$skip $pkg"
    done
    [[ -n "$skip" ]] && echo -e "${Y} Paket tidak tersedia di OS ini, dilewati:${NC}$skip"
    print_success "Packet Yang Dibutuhkan"
    
}
clear
function install_speedtest_ookla() {
    clear
    print_install "Menginstall Speedtest by Ookla"
    export DEBIAN_FRONTEND=noninteractive
    # v58.3 — repo packagecloud Ookla TIDAK punya paket untuk Ubuntu 24.04
    # (noble): apt-get update mengembalikan 404 dan `apt-get install
    # speedtest` tidak akan pernah berhasil di VPS ini. Pasang dari arsip
    # resmi Ookla (tarball, teruji di Ubuntu 24.04) dan hapus file repo
    # mati supaya apt-get update tidak lagi error 404.
    rm -f /etc/apt/sources.list.d/ookla_speedtest-cli.list
    apt-get remove --purge "${APT_ARGS[@]}" speedtest-cli >/dev/null 2>&1 || true
    apt-get install "${APT_ARGS[@]}" curl ca-certificates tar >/dev/null 2>&1 || true
    if ! /usr/local/bin/speedtest --version 2>&1 | grep -qi "Ookla" && ! /usr/bin/speedtest --version 2>&1 | grep -qi "Ookla"; then
        _arch="x86_64"; [ "$(uname -m)" = "aarch64" ] && _arch="aarch64"
        _tgz="/tmp/ookla-speedtest-1.2.0-linux-${_arch}.tgz"
        if timeout 60 curl --connect-timeout 10 --max-time 60 -fsSL "https://install.speedtest.net/app/cli/ookla-speedtest-1.2.0-linux-${_arch}.tgz" -o "$_tgz" 2>/dev/null; then
            rm -rf /tmp/ookla-speedtest && mkdir -p /tmp/ookla-speedtest
            if tar -xzf "$_tgz" -C /tmp/ookla-speedtest speedtest 2>/dev/null && [ -x /tmp/ookla-speedtest/speedtest ]; then
                install -m 0755 /tmp/ookla-speedtest/speedtest /usr/local/bin/speedtest
            fi
            rm -rf /tmp/ookla-speedtest "$_tgz"
        fi
    fi
    if /usr/local/bin/speedtest --version 2>&1 | grep -qi "Ookla" || /usr/bin/speedtest --version 2>&1 | grep -qi "Ookla"; then
        print_success "Speedtest by Ookla"
    else
        echo -e "${Y} Speedtest by Ookla belum terpasang. Menu speedtest akan mencoba memasang ulang saat dipilih.${NC}"
        sleep 2
    fi
}
clear
restart_system(){
    clear
    domain=$(cat /etc/xray/domain 2>/dev/null || true)
    echo -e "${OK} Instalasi selesai untuk domain: ${domain}"
}

password_default(){
    return 0
}
clear
function pasang_ssl() {
clear
print_install "Memasang SSL Pada Domain"
    domain=$(cat /root/domain 2>/dev/null || true)
    if [[ -z "$domain" ]]; then
        echo -e "${ERROR} Domain belum diatur (/root/domain kosong); SSL tidak bisa dipasang."
        return 1
    fi
    # Auto-pointing A host ke IP VPS ini SEBELUM sertifikat + DNS-01
    # Cloudflare bila kredensial env NS Installer tersedia, fallback
    # standalone. Dulu langsung standalone sebelum auto-pointing
    # ssh_slow: A yang masih menunjuk IP VPS lama membuat validasi
    # timeout di IP lama (kasus ogn5 -> 222.167.203.251).
    # Sertifikat lama TIDAK dihapus sebelum yang baru terbit.
    if fetch_file "menu/ns-cert-lib" "/usr/local/sbin/ns-cert-lib"; then
        chmod 0644 /usr/local/sbin/ns-cert-lib
        # shellcheck disable=SC1091
        source /usr/local/sbin/ns-cert-lib
        if ns_cert_issue "$domain" && ns_cert_install "$domain"; then
            echo -e "${G}SSL Let's Encrypt terpasang untuk $domain (metode: ${NS_CERT_METHOD:-?}).${NC}"
            print_success "SSL Certificate"
            return 0
        fi
        echo -e "${Y}SSL Let's Encrypt gagal/tertunda (lihat pesan di atas).${NC}"
    else
        echo -e "${Y}Helper ns-cert-lib gagal dipasang; SSL Let's Encrypt dilewati.${NC}"
    fi
    if [[ ! -s /etc/xray/xray.crt || ! -s /etc/xray/xray.key ]]; then
        echo -e "${Y}Membuat self-signed certificate sementara; perbaiki A record lalu jalankan menu fixcert.${NC}"
        mkdir -p /etc/xray
        openssl req -x509 -nodes -newkey ec:<(openssl ecparam -name prime256v1) -keyout /etc/xray/xray.key -out /etc/xray/xray.crt -days 3650 -subj "/CN=$domain" >/dev/null 2>&1 || openssl req -x509 -nodes -newkey rsa:2048 -keyout /etc/xray/xray.key -out /etc/xray/xray.crt -days 3650 -subj "/CN=$domain" >/dev/null 2>&1
    fi
    if [[ -s /etc/xray/xray.key ]]; then
        chown root:www-data /etc/xray/xray.key 2>/dev/null || true
        chmod 0640 /etc/xray/xray.key
    fi
    [[ -f /etc/xray/xray.crt ]] && chmod 0644 /etc/xray/xray.crt
    print_success "SSL Certificate"
}

function make_folder_xray() {
    # v58.2 — Instalasi ulang sebelumnya menghapus SEMUA akun tanpa jejak
    # (DB + config xray). Cadangkan dulu, lalu PULIHKAN OTOMATIS bila ini
    # bukan instalasi --fresh. config.json dipulihkan belakangan di akhir
    # install_xray (fetch_file di sana menimpanya dengan template).
    local bk="/root/ns-tunneling-db-backup-$(date +%Y%m%d-%H%M%S)-$$" _db _base
    mkdir -p "$bk" 2>/dev/null || true
    for _db in /etc/vmess/.vmess.db /etc/vless/.vless.db /etc/trojan/.trojan.db /etc/shadowsocks/.shadowsocks.db /etc/ssh/.ssh.db /etc/xray/config.json /etc/hysteria/config.yaml /etc/hysteria/.hysteria.db /etc/ns-tunneling/portal.json /etc/ns-tunneling/portal-credentials.txt; do
        [[ -s "$_db" ]] && cp -a "$_db" "$bk/" 2>/dev/null || true
    done
    NS_RESTORE_BACKUP="$bk"
    echo "Backup akun: $bk"
    if [[ "$FRESH_INSTALL" == "1" ]]; then
        echo "Mode --fresh: semua database akun dihapus (instal baru)."
        rm -rf /etc/vmess/.vmess.db
        rm -rf /etc/vless/.vless.db
        rm -rf /etc/trojan/.trojan.db
        rm -rf /etc/shadowsocks/.shadowsocks.db
        rm -rf /etc/ssh/.ssh.db
    fi
    rm -rf /etc/user-create/user.log
    mkdir -p /etc/xray
    mkdir -p /etc/vmess
    mkdir -p /etc/vless
    mkdir -p /etc/trojan
    mkdir -p /etc/shadowsocks
    mkdir -p /etc/ssh
    mkdir -p /usr/bin/xray/
    mkdir -p /var/log/xray/
    mkdir -p /var/www/html
    mkdir -p /etc/kyt/limit/vmess/ip
    mkdir -p /etc/kyt/limit/vless/ip
    mkdir -p /etc/kyt/limit/trojan/ip
    mkdir -p /etc/kyt/limit/ssh/ip
    mkdir -p /etc/kyt/limit/shadowsocks/ip
    mkdir -p /etc/kyt/limit/hysteria/ip
    mkdir -p /etc/limit/vmess
    mkdir -p /etc/limit/vless
    mkdir -p /etc/limit/trojan
    mkdir -p /etc/limit/ssh
    mkdir -p /etc/limit/shadowsocks
    mkdir -p /etc/limit/hysteria
    mkdir -p /etc/user-create
    chmod +x /var/log/xray
    touch /etc/xray/domain
    touch /var/log/xray/access.log
    touch /var/log/xray/error.log
    # v58.2 — bila bukan --fresh, DB lama dipertahankan (jangan dihapus,
    # jangan ditambah header lagi). Bila --fresh atau file belum ada,
    # buat baru + header seperti dulu.
    for _db in /etc/vmess/.vmess.db /etc/vless/.vless.db /etc/trojan/.trojan.db /etc/shadowsocks/.shadowsocks.db /etc/ssh/.ssh.db; do
        if [[ "$FRESH_INSTALL" == "1" || ! -s "$_db" ]]; then
            : > "$_db"
            echo "& plughin Account" >>"$_db"
        fi
    done
    # v58.2 — pulihkan DB akun dari backup (bukan --fresh). Tidak ada langkah
    # sesudahnya yang menghapus .db, jadi restore di sini aman.
    if [[ "$FRESH_INSTALL" != "1" ]]; then
        for _db in /etc/vmess/.vmess.db /etc/vless/.vless.db /etc/trojan/.trojan.db /etc/shadowsocks/.shadowsocks.db /etc/ssh/.ssh.db; do
            _base="$(basename "$_db")"
            if [[ -s "$NS_RESTORE_BACKUP/$_base" ]]; then
                cp -a "$NS_RESTORE_BACKUP/$_base" "$_db"
                echo "Akun dipulihkan: $_db"
            fi
        done
    fi
    secure_account_dbs
    echo "echo -e 'Vps Config User Account'" >> /etc/user-create/user.log
    }

# v58.2 — kembalikan /etc/xray/config.json dari backup instalasi ulang.
# Dipanggil di akhir install_xray, setelah fetch_file menimpa template.
function restore_xray_config() {
    if [[ "$FRESH_INSTALL" != "1" && -n "$NS_RESTORE_BACKUP" && -s "$NS_RESTORE_BACKUP/config.json" ]]; then
        cp -a "$NS_RESTORE_BACKUP/config.json" /etc/xray/config.json
        secure_xray_config
        echo "Config Xray lama dipulihkan dari backup."
    fi
}
haproxy_cfg_file() {
    local v maj
    v=$(haproxy -v 2>/dev/null | head -n1 | awk '{print $3}')
    maj="${v%%.*}"
    if [[ "$maj" =~ ^[0-9]+$ ]] && [ "$maj" -lt 2 ]; then
        echo "media/haproxy-1.8.cfg"
    else
        echo "media/haproxy.cfg"
    fi
}

function install_xray() {
clear
    print_install "Core Xray Latest Version"
    domainSock_dir="/run/xray";! [ -d $domainSock_dir ] && mkdir  $domainSock_dir
    chown www-data.www-data $domainSock_dir
    
    local installer_script="/tmp/ns-tunneling-xray-install-release.sh"
    rm -f "$installer_script"
    if ! curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 180 \
        "https://github.com/XTLS/Xray-install/raw/main/install-release.sh" -o "$installer_script"; then
        rm -f "$installer_script"
        echo -e "${R} Gagal mengunduh installer resmi Xray. Periksa koneksi lalu jalankan ulang installer.${NC}"
        return 1
    fi
    if [[ ! -s "$installer_script" ]] || ! bash -n "$installer_script"; then
        rm -f "$installer_script"
        echo -e "${R} Skrip installer Xray yang diunduh kosong atau tidak valid.${NC}"
        return 1
    fi
    if ! bash "$installer_script" install --without-geodata --manually-restart-later; then
        rm -f "$installer_script"
        echo -e "${R} Installer resmi Xray gagal; konfigurasi service tidak diteruskan.${NC}"
        return 1
    fi
    rm -f "$installer_script"
    if [[ ! -f /usr/local/bin/xray ]] || ! chmod 0755 /usr/local/bin/xray || ! /usr/local/bin/xray version >/dev/null 2>&1; then
        echo -e "${R} Biner Xray tidak tersedia/valid di /usr/local/bin/xray setelah instalasi.${NC}"
        return 1
    fi
    systemctl stop xray xray.service xray@.service >/dev/null 2>&1 || true
    systemctl disable xray xray.service xray@.service >/dev/null 2>&1 || true

    mkdir -p /usr/local/share/xray
    wget -q -O /usr/local/share/xray/geosite.dat "https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat" >/dev/null 2>&1 || true
    wget -q -O /usr/local/share/xray/geoip.dat "https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat" >/dev/null 2>&1 || true

    chmod 755 /usr/local/bin/xray 2>/dev/null || true
    chmod -R a+rX /usr/local/share/xray 2>/dev/null || true
    mkdir -p /var/log/xray
    touch /var/log/xray/access.log /var/log/xray/error.log
    chown -R www-data.www-data /var/log/xray 2>/dev/null || true
 
    fetch_file "media/config.json" "/etc/xray/config.json" >/dev/null 2>&1
    # Xray jalan sebagai www-data: config WAJIB bisa dibaca www-data,
    # tapi tidak perlu bisa dibaca semua user (0640 root:www-data).
    secure_xray_config
    # v58.2 — fetch_file di atas baru saja menimpa config dengan template;
    # kembalikan config lama (akun Xray) bila ini instal ulang biasa.
    restore_xray_config
    chmod 0755 /etc/xray 2>/dev/null || true
    fetch_file "media/runn.service" "/etc/systemd/system/runn.service" >/dev/null 2>&1
    domain=$(cat /etc/xray/domain)
    IPVS=$(cat /etc/xray/ipvps)
    print_success "Core Xray Latest Version"
    
    clear
    curl -s ipinfo.io/city >>/etc/xray/city
    curl -s ipinfo.io/org | cut -d " " -f 2-10 >>/etc/xray/isp
    print_install "Memasang Konfigurasi Packet"
    fetch_file "$(haproxy_cfg_file)" "/etc/haproxy/haproxy.cfg" >/dev/null 2>&1
    fetch_file "media/xray.conf" "/etc/nginx/conf.d/xray.conf" >/dev/null 2>&1
    sed -i "s/xxx/${domain}/g" /etc/haproxy/haproxy.cfg
    sed -i "s/xxx/${domain}/g" /etc/nginx/conf.d/xray.conf
    fetch_file "media/nginx.conf" "/etc/nginx/nginx.conf"
    
    if [[ -s /etc/xray/xray.crt && -s /etc/xray/xray.key ]]; then
        (umask 077; cat /etc/xray/xray.crt /etc/xray/xray.key > /etc/haproxy/hap.pem)
        chown root:root /etc/haproxy/hap.pem
        chmod 0600 /etc/haproxy/hap.pem
    fi

    chmod +x /etc/systemd/system/runn.service

    rm -rf /etc/systemd/system/xray.service.d
    cat >/etc/systemd/system/xray.service <<EOF
[Unit]
Description=Xray Service
Documentation=https://github.com
After=network.target nss-lookup.target

[Service]
User=www-data
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ExecStart=/usr/local/bin/xray run -config /etc/xray/config.json
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000

[Install]
WantedBy=multi-user.target

EOF
print_success "Konfigurasi Packet"
}

# Hysteria2 (v58): server QUIC/UDP 443, auth userpass, TLS pakai ulang
# sertifikat Xray (/etc/xray/xray.crt + xray.key, dibuat pasang_ssl).
# Bila unduhan binary gagal, instalasi BERHENTI (return 1) — jangan
# lanjut diam-diam tanpa Hysteria2.
function install_hysteria2(){
clear
    print_install "Hysteria2 Server"
    local hy_ver="v2.14.0"
    local hy_url="https://github.com/apernet/hysteria/releases/download/app/${hy_ver}/hysteria-linux-amd64"
    local hy_bin="/usr/local/bin/hysteria"
    local hy_tmp="/tmp/hysteria-linux-amd64"
    rm -f "$hy_tmp"
    if ! curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 180 "$hy_url" -o "$hy_tmp"; then
        rm -f "$hy_tmp"
        echo -e "${R} Gagal mengunduh Hysteria2 ${hy_ver}. Periksa koneksi lalu jalankan ulang installer.${NC}"
        return 1
    fi
    if [[ ! -s "$hy_tmp" ]]; then
        rm -f "$hy_tmp"
        echo -e "${R} Berkas Hysteria2 yang diunduh kosong.${NC}"
        return 1
    fi
    chmod 0755 "$hy_tmp"
    if ! "$hy_tmp" version >/dev/null 2>&1; then
        rm -f "$hy_tmp"
        echo -e "${R} Biner Hysteria2 yang diunduh tidak bisa dijalankan.${NC}"
        return 1
    fi
    mv -f "$hy_tmp" "$hy_bin"
    chmod 0755 "$hy_bin"

    mkdir -p /etc/hysteria
    chmod 0750 /etc/hysteria
    if [[ ! -s /etc/xray/xray.crt || ! -s /etc/xray/xray.key ]]; then
        echo -e "${R} Sertifikat TLS /etc/xray/xray.crt + xray.key tidak ditemukan; Hysteria2 butuh sertifikat Xray.${NC}"
        return 1
    fi
    # v58.2 — config + DB Hysteria2 yang sudah ada TIDAK PERNAH ditimpa
    # (akun Hysteria yang sudah dibuat harus selamat dari instal ulang).
    # Seed user acak (bukan password hardcode): ditulis ke config + DB
    # seperti akun biasa, masa aktif 365 hari sejak instalasi — hanya bila
    # config/DB belum ada.
    local hy_conf="/etc/hysteria/config.yaml" hy_db="/etc/hysteria/.hysteria.db"
    local seed_pass seed_exp
    seed_exp="$(date -d '365 days' +%Y-%m-%d)"
    if [[ -s "$hy_conf" && -s "$hy_db" ]]; then
        echo "Config Hysteria2 sudah ada, dipertahankan."
        echo "Database Hysteria2 sudah ada, dipertahankan."
    elif [[ -s "$hy_conf" && ! -s "$hy_db" ]]; then
        # Hanya config ada: ambil password admin dari config, buatkan DB yang cocok.
        seed_pass="$(grep -E '^[[:space:]]*admin:[[:space:]]' "$hy_conf" | head -n 1 | awk '{print $2}')"
        if [[ -z "$seed_pass" ]]; then
            echo -e "${R} Config Hysteria2 ada tapi password admin tidak ditemukan; hapus config manual bila ingin instal ulang bersih.${NC}"
            return 1
        fi
        echo "### admin ${seed_exp} ${seed_pass}" > "$hy_db"
        chmod 0640 "$hy_db"
        echo "Database Hysteria2 dibuat ulang dari config yang ada."
    else
        # Belum ada keduanya, atau hanya DB ada: buat config dari template.
        # Bila hanya DB ada, pakai password admin dari DB supaya cocok.
        if [[ -s "$hy_db" ]]; then
            seed_pass="$(awk '$1 == "###" && $2 == "admin" {print $4; exit}' "$hy_db")"
            echo "Database Hysteria2 sudah ada, dipertahankan; config dibuat ulang dengan password yang sama."
        else
            seed_pass="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c16)"
            if [[ ${#seed_pass} -ne 16 ]]; then
                echo -e "${R} Gagal membuat password seed Hysteria2.${NC}"
                return 1
            fi
        fi
        if [[ -z "$seed_pass" ]]; then
            echo -e "${R} Password admin Hysteria2 tidak ditemukan di database; hapus database manual bila ingin instal ulang bersih.${NC}"
            return 1
        fi
        if ! fetch_file "media/hysteria-config.yaml" "$hy_conf"; then
            echo -e "${R} Gagal memasang template config Hysteria2 (media/hysteria-config.yaml).${NC}"
            return 1
        fi
        sed -i "s/__HY_SEED_PASSWORD__/${seed_pass}/" "$hy_conf"
        # Secret trafficStats: pakai yang sudah ada, atau buat baru.
        local hy_secret_file="/etc/hysteria/.traffic-secret" hy_secret=""
        if [[ -s "$hy_secret_file" ]]; then
            hy_secret="$(cat "$hy_secret_file")"
        else
            hy_secret="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c32)"
            printf '%s\n' "$hy_secret" > "$hy_secret_file"
            chmod 0600 "$hy_secret_file"
        fi
        sed -i "s/__HY_TRAFFIC_SECRET__/${hy_secret}/" "$hy_conf"
        if grep -q '__HY_SEED_PASSWORD__' "$hy_conf"; then
            echo -e "${R} Seed password Hysteria2 gagal ditulis ke config.${NC}"
            return 1
        fi
        chmod 0640 "$hy_conf"
        if [[ ! -s "$hy_db" ]]; then
            echo "### admin ${seed_exp} ${seed_pass}" > "$hy_db"
            chmod 0640 "$hy_db"
        fi
    fi

    # Config lama (instal ulang): tambahkan trafficStats bila belum ada,
    # supaya penegak kuota hyquota bisa jalan. Secret root-only.
    if [[ -s "$hy_conf" ]] && ! grep -q '^trafficStats:' "$hy_conf"; then
        local hy_secret_file="/etc/hysteria/.traffic-secret" hy_secret=""
        if [[ -s "$hy_secret_file" ]]; then
            hy_secret="$(cat "$hy_secret_file")"
        else
            hy_secret="$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c32)"
            printf '%s\n' "$hy_secret" > "$hy_secret_file"
            chmod 0600 "$hy_secret_file"
        fi
        if [[ -n "$hy_secret" ]]; then
            cat >> "$hy_conf" <<EOF

trafficStats:
  listen: 127.0.0.1:10099
  secret: ${hy_secret}
EOF
        fi
    fi

    cat >/etc/systemd/system/hysteria-server.service <<'EOF'
[Unit]
Description=Hysteria2 Server (NS TUNNELING VIP)
Documentation=https://hysteria.network/
After=network.target nss-lookup.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/hysteria server --config /etc/hysteria/config.yaml
Restart=on-failure
RestartSec=3
LimitNPROC=10000
LimitNOFILE=1000000

[Install]
WantedBy=multi-user.target
EOF
    chmod 0644 /etc/systemd/system/hysteria-server.service
    systemctl daemon-reload
    systemctl enable hysteria-server >/dev/null 2>&1 || true
    if ! systemctl restart hysteria-server; then
        echo -e "${R} hysteria-server gagal start; periksa 'systemctl status hysteria-server' dan /etc/hysteria/config.yaml.${NC}"
        return 1
    fi
    if ! systemctl is-active --quiet hysteria-server; then
        echo -e "${R} hysteria-server tidak aktif setelah restart.${NC}"
        return 1
    fi
    secure_account_dbs
    print_success "Hysteria2 Server"
}

function ssh(){
clear
print_install "Memasang Password SSH"
    fetch_file "media/password" "/etc/pam.d/common-password"
chmod +x /etc/pam.d/common-password

    DEBIAN_FRONTEND=noninteractive dpkg-reconfigure keyboard-configuration
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/altgr select The default for the keyboard layout"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/compose select No compose key"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/ctrl_alt_bksp boolean false"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/layoutcode string de"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/layout select English"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/modelcode string pc105"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/model select Generic 105-key (Intl) PC"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/optionscode string "
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/store_defaults_in_debconf_db boolean true"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/switch select No temporary switch"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/toggle select No toggling"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/unsupported_config_layout boolean true"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/unsupported_config_options boolean true"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/unsupported_layout boolean true"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/unsupported_options boolean true"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/variantcode string "
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/variant select English"
    debconf-set-selections <<<"keyboard-configuration keyboard-configuration/xkb-keymap select "

cd

cat > /etc/systemd/system/rc-local.service <<-END
[Unit]
Description=/etc/rc.local
ConditionPathExists=/etc/rc.local
[Service]
Type=forking
ExecStart=/etc/rc.local start
TimeoutSec=0
StandardOutput=tty
RemainAfterExit=yes
SysVStartPriority=99
[Install]
WantedBy=multi-user.target
END

cat > /etc/rc.local <<-END
#!/bin/sh -e
# rc.local
# By default this script does nothing.
exit 0
END

chmod +x /etc/rc.local

systemctl enable rc-local
systemctl start rc-local.service

echo 1 > /proc/sys/net/ipv6/conf/all/disable_ipv6
sed -i '$ i\echo 1 > /proc/sys/net/ipv6/conf/all/disable_ipv6' /etc/rc.local

ln -fs /usr/share/zoneinfo/Asia/Jakarta /etc/localtime

sed -i 's/AcceptEnv/#AcceptEnv/g' /etc/ssh/sshd_config
print_success "Password SSH"
}

function udp_mini(){
clear
print_install "Memasang Service Limit IP & Quota"
fetch_file "media/limmit" "./limmit" && chmod +x limmit && ./limmit
fetch_file "media/udp-custom.sh" "./udp-custom.sh" && chmod +x udp-custom.sh && ./udp-custom.sh

mkdir -p /usr/local/kyt/
fetch_file "media/udp-mini" "/usr/local/kyt/udp-mini"
chmod +x /usr/local/kyt/udp-mini
fetch_file "media/udp-mini-1.service" "/etc/systemd/system/udp-mini-1.service"
fetch_file "media/udp-mini-2.service" "/etc/systemd/system/udp-mini-2.service"
fetch_file "media/udp-mini-3.service" "/etc/systemd/system/udp-mini-3.service"
fetch_file "media/ns-udpgw" "/usr/local/bin/ns-udpgw"
chmod +x /usr/local/bin/ns-udpgw
for n in 1 2 3; do
  uf=/etc/systemd/system/udp-mini-$n.service
  case $n in 1) uport=7100;; 2) uport=7200;; 3) uport=7300;; esac
  sed -i "s|^ExecStart=.*|ExecStart=/usr/bin/python3 /usr/local/bin/ns-udpgw ${uport}|" "$uf"
done
systemctl disable udp-mini-1
systemctl stop udp-mini-1
systemctl enable udp-mini-1
systemctl start udp-mini-1
systemctl disable udp-mini-2
systemctl stop udp-mini-2
systemctl enable udp-mini-2
systemctl start udp-mini-2
systemctl disable udp-mini-3
systemctl stop udp-mini-3
systemctl enable udp-mini-3
systemctl start udp-mini-3
print_success "Limit IP Service"
}

function dns_fwd(){
clear
print_install "Memasang DNS Forwarder Lokal (port 53)"
fetch_file "media/ns-dnsfwd" "/usr/local/bin/ns-dnsfwd"
chmod +x /usr/local/bin/ns-dnsfwd
# v49: ns-dnsfwd hanya dengar di 127.0.0.1:53 (untuk DNS-over-TCP DarkTunnel
# lewat OUTPUT REDIRECT). IP publik:53 kini milik SlowDNS langsung, dan
# :5353 tidak lagi dipakai karena PREROUTING DNAT sudah dihapus.
cat > /etc/systemd/system/ns-dnsfwd.service <<UNIT
[Unit]
Description=NS TUNNELING VIP DNS Forwarder (port 53 lokal)
After=network-online.target
[Service]
ExecStart=/usr/bin/python3 /usr/local/bin/ns-dnsfwd 127.0.0.1
Restart=on-failure
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable ns-dnsfwd
systemctl start ns-dnsfwd
# v81: demux UDP53 dipasang+enable TANPA SYARAT di jalur fresh,
# terpisah dari NSDNS/material. Akar blackhole p9kp v80: demux hanya
# dipasang install-nsdns.sh sesudah cek material, material tidak ada
# di paket fresh, demux tidak pernah terpasang, DNAT ke :5353 kosong.
case "$(uname -m)" in
    x86_64|amd64) _demux_arch=amd64 ;;
    aarch64|arm64) _demux_arch=arm64 ;;
    *) echo -e "${R} [ERROR] Arsitektur $(uname -m) tidak punya binary ns-dns-demux.${NC}"; return 1 ;;
esac
fetch_file "media/ns-dns-demux-linux-$_demux_arch" "/usr/local/sbin/ns-dns-demux" || { echo -e "${R} [ERROR] Payload ns-dns-demux tidak ada; instalasi dibatalkan supaya UDP53 tidak blackhole.${NC}"; return 1; }
chmod 0755 /usr/local/sbin/ns-dns-demux
fetch_file "media/ns-dns-demux.service" "/etc/systemd/system/ns-dns-demux.service" || { echo -e "${R} [ERROR] Unit ns-dns-demux tidak ada di payload.${NC}"; return 1; }
chmod 0644 /etc/systemd/system/ns-dns-demux.service
systemctl daemon-reload
systemctl enable ns-dns-demux >/dev/null 2>&1 || true
systemctl restart ns-dns-demux >/dev/null 2>&1 || systemctl start ns-dns-demux >/dev/null 2>&1 || true
systemctl disable --now ns-dns-apex >/dev/null 2>&1 || true
_demux_ok=0
for _i in 1 2 3 4 5; do
    if python3 -c 'import sys; port="%04X"%5353; sys.exit(0 if any(len(f)>3 and f[1].rsplit(":",1)[-1]==port and f[3]=="07" for path in ("/proc/net/udp","/proc/net/udp6") for f in [l.split() for l in open(path).read().splitlines()[1:]] if True) else 1)' 2>/dev/null; then
        _demux_ok=1; break
    fi
    sleep 1
done
if [[ "$_demux_ok" != "1" ]]; then
    echo -e "${R} [ERROR] ns-dns-demux tidak listen UDP :5353; instalasi dibatalkan supaya DNAT UDP53 tidak blackhole. Cek: journalctl -u ns-dns-demux -n 50${NC}"
    echo "SLOWDNS_DEMUX_OK=0"
    return 1
fi
echo "SLOWDNS_DEMUX_OK=1 (ns-dns-demux listen UDP :5353)"
fetch_file "media/ns-dns53-apply" "/usr/local/sbin/ns-dns53-apply"
chmod +x /usr/local/sbin/ns-dns53-apply
fetch_file "media/ns-slowdns-probe" "/usr/local/sbin/ns-slowdns-probe"
chmod +x /usr/local/sbin/ns-slowdns-probe
cat > /etc/systemd/system/ns-dns53-split.service <<SVCEOF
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
SVCEOF
systemctl daemon-reload
systemctl enable ns-dns53-split
/usr/local/sbin/ns-dns53-apply
print_success "DNS Forwarder Lokal"
}

# --- NSDNS (SlowDNS sendiri) di instalasi baru ---------------------------
# Dulu setup.sh TIDAK pernah menjalankan install-nsdns.sh: NSDNS hanya
# terpasang bila dijalankan manual sesudah setup, sehingga auto-pointing
# NS Installer tidak pernah mencakup NSDNS. Sekarang payload di-stage ke
# /usr/local/lib/ns-tunneling/panel-vip (0700, berisi material server)
# dan installer-nya dijalankan dari ssh_slow dengan nama dari env
# SLOWDNS_NSDNS_DOMAIN/NS_NSDNS (atau otomatis nsinject-XXXX.<host>).
NSDNS_STAGE="/usr/local/lib/ns-tunneling/panel-vip"
stage_nsdns_payload() {
    install -d -o root -g root -m 0700 "$NSDNS_STAGE" "$NSDNS_STAGE/nsdns" \
        "$NSDNS_STAGE/slowdns-merged" "$NSDNS_STAGE/menu" "$NSDNS_STAGE/slowdns" \
        "$NSDNS_STAGE/media" || return 1
    fetch_file "media/ns-slowdns-probe" "$NSDNS_STAGE/media/ns-slowdns-probe" || return 1
    fetch_file "media/ns-dns53-apply" "$NSDNS_STAGE/media/ns-dns53-apply" || return 1
    fetch_file "media/ns-dnsfwd" "$NSDNS_STAGE/media/ns-dnsfwd" || return 1
    fetch_file "media/ns-dns-demux-linux-amd64" "$NSDNS_STAGE/media/ns-dns-demux-linux-amd64" || return 1
    fetch_file "media/ns-dns-demux-linux-arm64" "$NSDNS_STAGE/media/ns-dns-demux-linux-arm64" || return 1
    fetch_file "media/ns-dns-demux.service" "$NSDNS_STAGE/media/ns-dns-demux.service" || return 1
    fetch_file "media/ns-dns-demux.go" "$NSDNS_STAGE/media/ns-dns-demux.go" || return 1
    chmod 0755 "$NSDNS_STAGE/media/ns-slowdns-probe" "$NSDNS_STAGE/media/ns-dns53-apply" \
        "$NSDNS_STAGE/media/ns-dnsfwd" || return 1
    install -o root -g root -m 0755 "$NSDNS_STAGE/media/ns-slowdns-probe" /usr/local/sbin/ns-slowdns-probe || return 1
    install -o root -g root -m 0755 "$NSDNS_STAGE/media/ns-dns53-apply" /usr/local/sbin/ns-dns53-apply || return 1
    fetch_file "slowdns/multiplexer.py" "$NSDNS_STAGE/slowdns/multiplexer.py" || return 1
    fetch_file "slowdns/slowdns-mux.service" "$NSDNS_STAGE/slowdns/slowdns-mux.service" || return 1
    fetch_file "install-nsdns.sh" "$NSDNS_STAGE/install-nsdns.sh" || return 1
    local _f
    # v81: material TIDAK ada di paket (tanpa secret) dan tidak wajib:
    # install-nsdns.sh membuat material fresh di VPS via keygen bila
    # belum ada, atau mempertahankan material lama di /opt/nsdns.
    # Dulu material wajib di sini, stage gagal hanya jadi peringatan,
    # NSDNS+demux tidak terpasang, UDP53 blackhole.
    for _f in nsdns-server nsdns-server-arm64 nsdns-keygen nsdns.service nsdns-keygen.py; do
        fetch_file "nsdns/$_f" "$NSDNS_STAGE/nsdns/$_f" || return 1
    done
    for _f in server-material.json server-noise.key server-pubkey.txt; do
        if [[ -s "${SCRIPT_DIR}/nsdns/$_f" ]]; then
            fetch_file "nsdns/$_f" "$NSDNS_STAGE/nsdns/$_f" || return 1
        fi
    done
    fetch_file "slowdns-merged/cf-lib.sh" "$NSDNS_STAGE/slowdns-merged/cf-lib.sh" || return 1
    fetch_file "slowdns-merged/ns-slowdns-rules-apply" "$NSDNS_STAGE/slowdns-merged/ns-slowdns-rules-apply" || return 1
    fetch_file "menu/ns-slowdns-display" "$NSDNS_STAGE/menu/ns-slowdns-display" || return 1
    chmod 0750 "$NSDNS_STAGE/install-nsdns.sh" || return 1
    chmod 0755 "$NSDNS_STAGE/nsdns/nsdns-server" "$NSDNS_STAGE/nsdns/nsdns-server-arm64" "$NSDNS_STAGE/nsdns/nsdns-keygen" "$NSDNS_STAGE/nsdns/nsdns-keygen.py" \
        "$NSDNS_STAGE/slowdns-merged/ns-slowdns-rules-apply" \
        "$NSDNS_STAGE/menu/ns-slowdns-display" || return 1
    chmod 0600 "$NSDNS_STAGE/nsdns/nsdns.service" || return 1
    for _f in server-material.json server-noise.key server-pubkey.txt; do
        [[ -e "$NSDNS_STAGE/nsdns/$_f" ]] && chmod 0600 "$NSDNS_STAGE/nsdns/$_f"
    done
    chmod 0644 "$NSDNS_STAGE/slowdns-merged/cf-lib.sh" || return 1
    install -o root -g root -m 0750 "$NSDNS_STAGE/install-nsdns.sh" /usr/local/sbin/ns-nsdns-setup || return 1
    return 0
}
cf_creds_present() {
    [[ -n "${CF_API_TOKEN:-${CLOUDFLARE_API_TOKEN:-}}" ]] && return 0
    [[ -n "${CF_EMAIL:-${CLOUDFLARE_EMAIL:-}}" && -n "${CF_API_KEY:-${CLOUDFLARE_API_KEY:-}}" ]] && return 0
    return 1
}
# Pasang NSDNS sekarang. v81: kegagalan TIDAK ditelan -- instalasi
# berhenti dengan error jelas (demux sudah terpasang tanpa syarat di
# dns_fwd/install-nsdns, jadi UDP53 tidak blackhole; menu [05] opsi
# 21 bisa mengulang pemasangan NSDNS sesudah sebabnya diperbaiki).
install_nsdns_now() {
    NSDNS_INSTALL_OK=0
    NSDNS_SKIPPED=0
    if [[ "${SLOWDNS_NSDNS_SKIP:-${NSDNS_SKIP:-0}}" == "1" ]]; then
        NSDNS_SKIPPED=1
        echo -e "${Y} NSDNS dilewati (SLOWDNS_NSDNS_SKIP=1). Pasang nanti: menu [05] opsi 21.${NC}"
        return 0
    fi
    if [[ "${NS_SKIP_SETUP:-0}" == "1" && -z "${NS_NSDNS:-}" ]]; then
        NSDNS_SKIPPED=1
        echo -e "${Y} NSDNS dilewati (SlowDNS dilewati). Pasang nanti: menu [05] opsi 21.${NC}"
        return 0
    fi
    if [[ ! -x "$NSDNS_STAGE/install-nsdns.sh" ]]; then
        echo -e "${R} [ERROR] payload NSDNS tidak ter-stage; NSDNS TIDAK terpasang. Instalasi dibatalkan (bukan sukses diam).${NC}"
        return 1
    fi
    print_install "Memasang NSDNS (SlowDNS sendiri, NS Inject)"
    # Bila SlowDNS merged ikut dipasang, prompt kredensial Cloudflare
    # cukup sekali di auto-point merged sesudah ini (record NSDNS ikut
    # di-pointing di sana); installer NSDNS hanya pointing sendiri
    # bila kredensial sudah ada di env NS Installer.
    local _no_prompt=0
    [[ "${NS_SKIP_SETUP:-0}" != "1" ]] && _no_prompt=1
    if [[ -n "${NS_NSDNS:-}" ]]; then
        NSDNS_NO_CF_PROMPT="$_no_prompt" bash "$NSDNS_STAGE/install-nsdns.sh" "$NS_NSDNS" | tee /root/install-nsdns.log
    else
        NSDNS_NO_CF_PROMPT="$_no_prompt" bash "$NSDNS_STAGE/install-nsdns.sh" | tee /root/install-nsdns.log
    fi
    local _rc="${PIPESTATUS[0]}"
    if [[ "$_rc" -ne 0 ]]; then
        echo -e "${R} [ERROR] NSDNS GAGAL terpasang (exit $_rc). Lihat /root/install-nsdns.log; instalasi dibatalkan, ulangi lewat menu [05] opsi 21 sesudah diperbaiki.${NC}"
        return 1
    fi
    NSDNS_INSTALL_OK=1
    # Nama final (termasuk hasil acak otomatis) ditulis balik ke kontrak
    # supaya instalasi/update berikutnya memakai nama yang sama.
    local _final=""
    [[ -s /etc/nsdns/nsdomain ]] && _final="$(head -n1 /etc/nsdns/nsdomain | tr -d '[:space:]')"
    if [[ -n "$_final" ]]; then
        NS_NSDNS="$_final"
        export SLOWDNS_NSDNS_DOMAIN="$NS_NSDNS"
        if [[ -f /root/ns-installer-domains ]] && ! grep -q '^NS_NSDNS=' /root/ns-installer-domains; then
            printf 'NS_NSDNS=%s\n' "$NS_NSDNS" >> /root/ns-installer-domains
            chmod 0600 /root/ns-installer-domains
        fi
        echo -e "${G} NSDNS aktif: NS $NS_NSDNS (pubkey tampil di output akun SlowDNS).${NC}"
    fi
    return 0
}

function ssh_slow(){
clear
print_install "Menyiapkan modul SlowDNS Server (merged v58.5)"
    # Payload merged (satu dnstt sc-fast25, 3 jalur) -- staging ke lib.
    install -d -o root -g root -m 0755 /usr/local/lib/ns-tunneling/slowdns-merged || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/dnstt-server-linux-amd64" "/usr/local/lib/ns-tunneling/slowdns-merged/dnstt-server-linux-amd64" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/dnstt-server-linux-arm64" "/usr/local/lib/ns-tunneling/slowdns-merged/dnstt-server-linux-arm64" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/slowdns-1ft-linux-amd64" "/usr/local/lib/ns-tunneling/slowdns-merged/slowdns-1ft-linux-amd64" || { echo -e "${R} Gagal menyiapkan payload SlowDNS 1FTunnel.${NC}"; return 1; }
    fetch_file "slowdns-merged/slowdns-1ft-linux-arm64" "/usr/local/lib/ns-tunneling/slowdns-merged/slowdns-1ft-linux-arm64" || { echo -e "${R} Gagal menyiapkan payload SlowDNS 1FTunnel.${NC}"; return 1; }
    fetch_file "slowdns-merged/slowdns-dark-linux-amd64" "/usr/local/lib/ns-tunneling/slowdns-merged/slowdns-dark-linux-amd64" || { echo -e "${R} Gagal menyiapkan payload SlowDNS Dark VPN Only.${NC}"; return 1; }
    fetch_file "slowdns-merged/slowdns-dark-linux-arm64" "/usr/local/lib/ns-tunneling/slowdns-merged/slowdns-dark-linux-arm64" || { echo -e "${R} Gagal menyiapkan payload SlowDNS Dark VPN Only.${NC}"; return 1; }
    fetch_file "slowdns-merged/slowdns-hc" "/usr/local/lib/ns-tunneling/slowdns-merged/slowdns-hc" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/SHA256SUMS" "/usr/local/lib/ns-tunneling/slowdns-merged/SHA256SUMS" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/BINARIES-README.txt" "/usr/local/lib/ns-tunneling/slowdns-merged/BINARIES-README.txt" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/cf-lib.sh" "/usr/local/lib/ns-tunneling/slowdns-merged/cf-lib.sh" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/slowdns.service" "/usr/local/lib/ns-tunneling/slowdns-merged/slowdns.service" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/slowdns-1ft.service" "/usr/local/lib/ns-tunneling/slowdns-merged/slowdns-1ft.service" || { echo -e "${R} Gagal menyiapkan payload SlowDNS 1FTunnel.${NC}"; return 1; }
    fetch_file "slowdns-merged/slowdns-dark.service" "/usr/local/lib/ns-tunneling/slowdns-merged/slowdns-dark.service" || { echo -e "${R} Gagal menyiapkan payload SlowDNS Dark VPN Only.${NC}"; return 1; }
    fetch_file "slowdns-merged/slowdns-hc.service" "/usr/local/lib/ns-tunneling/slowdns-merged/slowdns-hc.service" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/slowdns-rules.service" "/usr/local/lib/ns-tunneling/slowdns-merged/slowdns-rules.service" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/ns-slowdns-rules-apply" "/usr/local/lib/ns-tunneling/slowdns-merged/ns-slowdns-rules-apply" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/install-slowdns-merged" "/usr/local/lib/ns-tunneling/slowdns-merged/install-slowdns-merged" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns-merged/install-slowdns-merged" "/usr/local/sbin/ns-slowdns-setup" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    chown root:root /usr/local/sbin/ns-slowdns-setup || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    chmod 0750 /usr/local/sbin/ns-slowdns-setup || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    chmod 0755 /usr/local/lib/ns-tunneling/slowdns-merged/dnstt-server-linux-amd64 /usr/local/lib/ns-tunneling/slowdns-merged/dnstt-server-linux-arm64 /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-1ft-linux-amd64 /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-1ft-linux-arm64 /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-dark-linux-amd64 /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-dark-linux-arm64 /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-hc /usr/local/lib/ns-tunneling/slowdns-merged/install-slowdns-merged /usr/local/lib/ns-tunneling/slowdns-merged/ns-slowdns-rules-apply || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    chmod 0644 /usr/local/lib/ns-tunneling/slowdns-merged/SHA256SUMS /usr/local/lib/ns-tunneling/slowdns-merged/BINARIES-README.txt /usr/local/lib/ns-tunneling/slowdns-merged/cf-lib.sh /usr/local/lib/ns-tunneling/slowdns-merged/slowdns.service /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-1ft.service /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-dark.service /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-hc.service /usr/local/lib/ns-tunneling/slowdns-merged/slowdns-rules.service || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    # Multiplexer (SSH/Xray) tetap dipakai -- upstream dnstt merged.
    install -d -o root -g root -m 0755 /usr/local/lib/ns-tunneling/slowdns || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns/multiplexer.py" "/usr/local/lib/ns-tunneling/slowdns/multiplexer.py" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    fetch_file "slowdns/slowdns-mux.service" "/usr/local/lib/ns-tunneling/slowdns/slowdns-mux.service" || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    chmod 0644 /usr/local/lib/ns-tunneling/slowdns/multiplexer.py /usr/local/lib/ns-tunneling/slowdns/slowdns-mux.service || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    install -d -o root -g root -m 0755 /etc/slowdns || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    install -o root -g root -m 0755 /usr/local/lib/ns-tunneling/slowdns/multiplexer.py /etc/slowdns/multiplexer.py || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    install -o root -g root -m 0644 /usr/local/lib/ns-tunneling/slowdns/slowdns-mux.service /etc/systemd/system/slowdns-mux.service || { echo -e "${R} Gagal menyiapkan payload SlowDNS merged.${NC}"; return 1; }
    systemctl daemon-reload
    systemctl enable slowdns-mux.service >/dev/null 2>&1 || true
    systemctl start slowdns-mux.service >/dev/null 2>&1 || true
    # Payload NSDNS selalu di-stage (menu [05] opsi 21 membutuhkannya
    # walau pemasangan sekarang dilewati/gagal).
    if ! stage_nsdns_payload; then
        echo -e "${R} [ERROR] payload NSDNS gagal disiapkan; instalasi dibatalkan supaya NSDNS/demux tidak setengah terpasang.${NC}"
        return 1
    fi
    # v81: payload demux juga di-stage di sebelah lib merged supaya
    # install-slowdns-merged/rules-apply bisa memasang demux tanpa
    # syarat walau NSDNS dilewati/gagal.
    install -d -o root -g root -m 0755 /usr/local/lib/ns-tunneling/media || return 1
    for _f in ns-dns-demux-linux-amd64 ns-dns-demux-linux-arm64 ns-dns-demux.service ns-dns-demux.go ns-slowdns-probe ns-dns53-apply; do
        fetch_file "media/$_f" "/usr/local/lib/ns-tunneling/media/$_f" || return 1
        chmod 0755 "/usr/local/lib/ns-tunneling/media/$_f" || return 1
    done
    if [[ "${NS_SKIP_SETUP:-0}" == "1" || ! -s /etc/slowdns/nsdomain ]]; then
        echo -e "${Y} SlowDNS merged belum dipasang. Konfigurasikan nanti melalui menu [05] SLOWDNS MENU.${NC}"
        # NSDNS eksplisit (SLOWDNS_NSDNS_DOMAIN) tetap dipasang walau
        # merged dilewati; backend-nya multiplexer yang baru jalan.
        install_nsdns_now || return 1
        return 0
    fi
    # PIPESTATUS wajib dicek: tanpa itu kegagalan installer merged
    # tertutup suksesnya tee dan SlowDNS dilaporkan berhasil padahal
    # service-nya mati (akar laporan "slowdns inactive" tanpa error).
    /usr/local/sbin/ns-slowdns-setup install | tee /root/install.log
    local _slow_rc="${PIPESTATUS[0]}"
    if [[ "$_slow_rc" -ne 0 ]]; then
        echo -e "${R} Installer SlowDNS merged GAGAL (exit $_slow_rc). Lihat /root/install.log; SlowDNS TIDAK terpasang.${NC}"
        return 1
    fi
    print_success "SlowDNS"
    # NSDNS end-to-end: pasang servernya sekarang (nama dari NS
    # Installer / otomatis), sebelum verifikasi delegasi + auto-point
    # supaya record NS NSDNS ikut dicek dan di-pointing.
    # v81: kegagalan NSDNS membatalkan instalasi (tidak ditelan).
    install_nsdns_now || return 1
    # v85: domain nsinject baru ada sesudah NSDNS; pasang+verifikasi
    # Dark VPN Only :5302 sekarang, TANPA switch (engine default
    # legacy, NSDNS :15354 tetap routing sampai Ns switch eksplisit
    # menu SlowDNS opsi 22 / ns-slowdns-setup engine dark1f).
    if /usr/local/sbin/ns-slowdns-setup dark-verify; then
        echo -e "${G} DARK_OK=1 (slowdns-dark :5302 app-lock dark terverifikasi, engine legacy)${NC}"
    else
        echo -e "${Y} DARK_OK=0 (Dark belum terverifikasi; engine legacy, NSDNS :15354 tetap routing)${NC}"
    fi
    # Verifikasi delegasi NS: ketiga nama tunnel harus self-NS
    # (NS content = nama itu sendiri + A glue -> IP VPS, pola Klmpk
    # v2.9.1); NS NSDNS tetap menunjuk host VPS. Tanpa delegasi, query SlowDNS tidak
    # pernah sampai ke VPS walau service aktif (dig NS kosong).
    # Hanya peringatan jelas, tidak menggagalkan instalasi (propagasi
    # DNS bisa terlambat; auto-pointing sesudah ini bisa memperbaikinya).
    if command -v dig >/dev/null 2>&1; then
        local _host _ns _ans
        _host="$(cat /etc/xray/domain 2>/dev/null)"
        for _f in /etc/slowdns/nsdomain /etc/slowdns/hc-domain /etc/slowdns/xray-domain /etc/nsdns/nsdomain; do
            _ns="$(cat "$_f" 2>/dev/null)"; [[ -n "$_ns" ]] || continue
            # Tunnel/HC/Xray: self-NS (content = nama sendiri).
            # NSDNS: tetap NS -> Host (terbukti konek, jangan diubah).
            if [[ "$_f" == "/etc/nsdns/nsdomain" ]]; then _want="$_host"; else _want="$_ns"; fi
            _ans="$(dig +short +time=3 +tries=1 NS "$_ns" 2>/dev/null | head -1)"
            if [[ "${_ans%.}" == "$_want" ]]; then
                echo -e "${G} Delegasi NS OK: $_ns -> $_want${NC}"
            elif [[ "$_f" == "/etc/nsdns/nsdomain" ]]; then
                echo -e "${Y} PERINGATAN delegasi NS belum terlihat: dig NS $_ns menjawab '${_ans:-kosong}', seharusnya $_want. Buat record manual di Cloudflare: NS $_ns -> $_host.${NC}"
            else
                echo -e "${Y} PERINGATAN delegasi NS belum terlihat: dig NS $_ns menjawab '${_ans:-kosong}', seharusnya $_want (self-NS). SlowDNS tidak akan konek sampai record dibuat (auto-pointing / manual di Cloudflare: A $_ns -> IP VPS (glue, DNS only) + NS $_ns -> $_ns).${NC}"
            fi
        done
    fi
    # Auto-pointing di AKHIR. Bila NS Installer mengirim kredensial
    # Cloudflare lewat env, pointing langsung jalan tanpa tawaran
    # (dulu --offer + stdin pipa selalu jatuh ke Manual, jadi record
    # tidak pernah dibuat server). Tanpa kredensial env: tawaran
    # bernomor 1 Manual / 2 Auto-pointing, default Manual.
    # Record yang dibuat termasuk NS NSDNS (lihat install-slowdns-merged).
    if cf_creds_present; then
        echo -e "${G} Kredensial Cloudflare dari NS Installer terdeteksi; auto-pointing semua domain SlowDNS + NSDNS...${NC}"
        /usr/local/sbin/ns-slowdns-setup auto-point || echo -e "${Y} PERINGATAN auto-pointing gagal; buat record manual / ulangi menu [05] opsi 15.${NC}"
    else
        /usr/local/sbin/ns-slowdns-setup auto-point --offer || true
    fi
}

clear
function ins_SSHD(){
clear
print_install "Memasang SSHD"
cp -a /etc/ssh/sshd_config /etc/ssh/sshd_config.bak-v82 2>/dev/null || true
fetch_file "media/sshd" "/etc/ssh/sshd_config" >/dev/null 2>&1
chmod 600 /etc/ssh/sshd_config
# Root hanya key (prohibit-password). Bila root belum punya key,
# jangan kunci diri sendiri: longgarkan + peringatkan keras.
if [[ ! -s /root/.ssh/authorized_keys ]]; then
  sed -i 's/^PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
  echo -e "${Y} PERINGATAN: root belum punya SSH key, login password root sementara diizinkan. Pasang key lalu ubah PermitRootLogin prohibit-password.${NC}"
fi
chmod 440 /etc/sudoers 2>/dev/null || true
chmod 440 /etc/sudoers.d/* 2>/dev/null || true
if sshd -t 2>/dev/null; then
  /etc/init.d/ssh restart || systemctl restart ssh || true
else
  echo "sshd_config tidak valid, memulihkan cadangan"
  cp -a /etc/ssh/sshd_config.bak-v82 /etc/ssh/sshd_config 2>/dev/null || true
  systemctl restart ssh || true
fi
/etc/init.d/ssh status
print_success "SSHD"
}

clear
function ins_dropbear(){
clear
print_install "Menginstall Dropbear Enhanced (v2019.78)"
# Dropbear Enhanced: compile Dropbear v2019.78 dari source resmi (support
# Enhanced & Legacy KEX, mengikuti pola script V16). Bila unduhan/build
# gagal, otomatis fallback ke Dropbear paket distro seperti sebelumnya.
systemctl stop dropbear > /dev/null 2>&1 || true
/etc/init.d/dropbear stop > /dev/null 2>&1 || true
apt-get remove "${APT_ARGS[@]}" dropbear dropbear-bin dropbear-run > /dev/null 2>&1 || true
if ! command -v gcc >/dev/null 2>&1 || ! command -v make >/dev/null 2>&1; then
    apt-get install "${APT_ARGS[@]}" build-essential bzip2 > /dev/null 2>&1 || true
fi
DROPBEAR_ENHANCED=0
tmp_db="$(mktemp -d /tmp/dropbear_build.XXXXXX)"
if curl -fsSL "https://matt.ucc.asn.au/dropbear/releases/dropbear-2019.78.tar.bz2" -o "$tmp_db/dropbear.tar.bz2" || wget -qO "$tmp_db/dropbear.tar.bz2" "https://matt.ucc.asn.au/dropbear/releases/dropbear-2019.78.tar.bz2"; then
    if tar -xjf "$tmp_db/dropbear.tar.bz2" -C "$tmp_db" > /dev/null 2>&1 && (cd "$tmp_db/dropbear-2019.78" && ./configure --prefix=/usr --sysconfdir=/etc/dropbear --disable-zlib > /dev/null 2>&1 && make PROGRAMS="dropbear dbclient dropbearkey dropbearconvert scp" -j"$(nproc 2>/dev/null || echo 1)" > /dev/null 2>&1 && make PROGRAMS="dropbear dbclient dropbearkey dropbearconvert scp" install > /dev/null 2>&1); then
        DROPBEAR_ENHANCED=1
    fi
fi
rm -rf "$tmp_db"
if [[ "$DROPBEAR_ENHANCED" != "1" ]]; then
    echo "Build Dropbear Enhanced gagal, memakai Dropbear paket distro."
    apt-get install "${APT_ARGS[@]}" dropbear > /dev/null 2>&1
fi
mkdir -p /etc/dropbear
[[ -f /etc/dropbear/dropbear_rsa_host_key ]] || dropbearkey -t rsa -f /etc/dropbear/dropbear_rsa_host_key > /dev/null 2>&1 || true
[[ -f /etc/dropbear/dropbear_ecdsa_host_key ]] || dropbearkey -t ecdsa -f /etc/dropbear/dropbear_ecdsa_host_key > /dev/null 2>&1 || true
fetch_file "media/issue.net" "/etc/issue.net"
fetch_file "media/dropbear.conf" "/etc/default/dropbear"
chmod +x /etc/default/dropbear
if [[ "$DROPBEAR_ENHANCED" == "1" ]]; then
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
    systemctl enable dropbear > /dev/null 2>&1 || true
fi
/etc/init.d/dropbear restart
/etc/init.d/dropbear status
print_success "Dropbear"
}

clear
function ins_vnstat(){
clear
print_install "Menginstall Vnstat"
    apt-get install "${APT_ARGS[@]}" vnstat libsqlite3-dev > /dev/null 2>&1 || true
    if ! command -v vnstat >/dev/null 2>&1; then
        wget -q https://humdi.net/vnstat/vnstat-2.12.tar.gz -O /tmp/vnstat.tar.gz \
            && tar zxf /tmp/vnstat.tar.gz -C /tmp \
            && (cd /tmp/vnstat-2.12 && ./configure --prefix=/usr --sysconfdir=/etc && make && make install)
        rm -f /tmp/vnstat.tar.gz
    fi
    /etc/init.d/vnstat restart >/dev/null 2>&1 || true
vnstat -u -i $NET
sed -i 's/Interface "'""eth0""'"/Interface "'""$NET""'"/g' /etc/vnstat.conf
chown vnstat:vnstat /var/lib/vnstat -R
systemctl enable vnstat
/etc/init.d/vnstat restart
/etc/init.d/vnstat status
rm -f /root/vnstat-2.6.tar.gz
rm -rf /root/vnstat-2.6
print_success "Vnstat"
}

function ins_openvpn(){
clear
print_install "Menginstall OpenVPN"
run_file "media/openvpn"
/etc/init.d/openvpn restart
print_success "OpenVPN"
}

function ins_backup(){
clear
print_install "Memasang Backup Server"
apt-get install "${APT_ARGS[@]}" rclone msmtp-mta ca-certificates bsd-mailx >/dev/null 2>&1 || true
mkdir -p /root/.config/rclone
printf "q
" | rclone config >/dev/null 2>&1 || true
cat >/etc/msmtprc <<'EOF'
# Konfigurasi email backup dinonaktifkan secara default.
# Isi SMTP Anda sendiri jika ingin mengaktifkan pengiriman email backup.
# defaults
# tls on
# tls_starttls on
# tls_trust_file /etc/ssl/certs/ca-certificates.crt
# account default
# host smtp.example.com
# port 587
# auth on
# user user@example.com
# from user@example.com
# password GANTI_PASSWORD_ANDA
# logfile ~/.msmtp.log
EOF
chmod 600 /etc/msmtprc
fetch_file "media/ipserver" "/etc/ipserver" && bash /etc/ipserver || true
print_success "Backup Server"
}

clear
function ins_swab(){
clear
print_install "Memasang Swap 1 G"
gotop_latest="$(curl -s https://api.github.com/repos/xxxserxxx/gotop/releases | grep tag_name | sed -E 's/.*"v(.*)".*/\1/' | head -n 1)"
    if [[ -n "$gotop_latest" ]]; then
        gotop_link="https://github.com/xxxserxxx/gotop/releases/download/v$gotop_latest/gotop_v"$gotop_latest"_linux_amd64.deb"
        curl -fsSL "$gotop_link" -o /tmp/gotop.deb
        [[ -s /tmp/gotop.deb ]] && dpkg -i /tmp/gotop.deb >/dev/null 2>&1 || true
    fi

    # Jangan timpa swapfile aktif / gandakan baris fstab saat instalasi diulang.
    if ! grep -qs '^/swapfile' /etc/fstab && [[ ! -e /swapfile ]]; then
        dd if=/dev/zero of=/swapfile bs=1024 count=1048576
        mkswap /swapfile
        chown root:root /swapfile
        chmod 0600 /swapfile >/dev/null 2>&1
        swapon /swapfile >/dev/null 2>&1
        sed -i '$ i\/swapfile      swap swap   defaults    0 0' /etc/fstab
    fi

    chronyd -q 'server 0.id.pool.ntp.org iburst'
    chronyc sourcestats -v
    chronyc tracking -v
    
    run_file "media/bbr.sh" || true
print_success "Swap 1 G"
}

function ins_Fail2ban(){
clear
print_install "Menginstall Fail2ban"
export DEBIAN_FRONTEND=noninteractive
apt-get install -y fail2ban >/dev/null 2>&1 || true
mkdir -p /etc/fail2ban/jail.d
cat >/etc/fail2ban/jail.d/ns-tunneling.local <<'EOF'
[DEFAULT]
bantime = 1h
findtime = 10m
maxretry = 5
backend = systemd
[sshd]
enabled = true
port = 22,2222,2223
[dropbear]
enabled = true
port = 109,143
EOF
systemctl enable --now fail2ban >/dev/null 2>&1 || systemctl restart fail2ban >/dev/null 2>&1 || true
grep -qxF 'Banner /etc/issue.net' /etc/ssh/sshd_config 2>/dev/null || echo "Banner /etc/issue.net" >>/etc/ssh/sshd_config
sed -i 's@DROPBEAR_BANNER=""@DROPBEAR_BANNER="/etc/issue.net"@g' /etc/default/dropbear 2>/dev/null || true
# Rate-limit koneksi SSH baru (anti brute-force tambahan)
for _p in 22 2222 2223 109 143; do
  iptables -C INPUT -p tcp --dport "$_p" -m conntrack --ctstate NEW -m hashlimit --hashlimit-above 10/min --hashlimit-burst 20 --hashlimit-mode srcip --hashlimit-name "ssh$_p" -j DROP 2>/dev/null || \
  iptables -A INPUT -p tcp --dport "$_p" -m conntrack --ctstate NEW -m hashlimit --hashlimit-above 10/min --hashlimit-burst 20 --hashlimit-mode srcip --hashlimit-name "ssh$_p" -j DROP 2>/dev/null || true
done
netfilter-persistent save >/dev/null 2>&1 || iptables-save > /etc/iptables.up.rules 2>/dev/null || true
print_success "Fail2ban Installed"
}

function ins_epro(){
clear
print_install "Menginstall ePro WebSocket Proxy"
    fetch_file "media/ws" "/usr/bin/ws" >/dev/null 2>&1
    fetch_file "media/tun.conf" "/usr/bin/tun.conf" >/dev/null 2>&1
    fetch_file "media/ws.service" "/etc/systemd/system/ws.service" >/dev/null 2>&1
    chmod +x /etc/systemd/system/ws.service
    chmod +x /usr/bin/ws
    chmod 644 /usr/bin/tun.conf
systemctl disable ws
systemctl stop ws
systemctl enable ws
systemctl start ws
systemctl restart ws
fetch_file "media/ftvpn" "/usr/sbin/ftvpn" >/dev/null 2>&1
chmod +x /usr/sbin/ftvpn
# Guard -C: tanpa ini, tiap instalasi ulang menggandakan semua aturan.
for _bt in "get_peers" "announce_peer" "find_node" "BitTorrent" "BitTorrent protocol" "peer_id=" ".torrent" "announce.php?passkey=" "torrent" "announce" "info_hash"; do
iptables -C FORWARD -m string --string "$_bt" --algo bm -j DROP 2>/dev/null || iptables -A FORWARD -m string --string "$_bt" --algo bm -j DROP
done
iptables-save > /etc/iptables.up.rules
iptables-restore -t < /etc/iptables.up.rules
netfilter-persistent save
netfilter-persistent reload

cd
apt-get autoclean -y >/dev/null 2>&1
apt-get autoremove "${APT_ARGS[@]}" >/dev/null 2>&1
print_success "ePro WebSocket Proxy"
}

clear
function ins_onering(){
clear
print_install "Menginstall SSH WS Bridge (Enhanced + OneRing)"
    fetch_file "media/ns-onering-bridge" "/usr/local/bin/ns-onering-bridge" >/dev/null 2>&1
    fetch_file "media/ns-onering.service" "/etc/systemd/system/ns-onering.service" >/dev/null 2>&1
    chmod +x /usr/local/bin/ns-onering-bridge
    systemctl daemon-reload
    systemctl enable ns-onering >/dev/null 2>&1 || true
    systemctl restart ns-onering || true
print_success "SSH WS Bridge OneRing"
}

function ins_security(){
clear
print_install "Memasang Watchdog Keamanan"
fetch_file "menu/cek-keamanan" "/usr/local/sbin/cek-keamanan" >/dev/null 2>&1 || true
fetch_file "menu/cek-keamanan" "/usr/local/sbin/ns-security" >/dev/null 2>&1 || true
chmod 700 /usr/local/sbin/cek-keamanan /usr/local/sbin/ns-security 2>/dev/null || true
fetch_file "media/ns-security.service" "/etc/systemd/system/ns-security.service" >/dev/null 2>&1 || true
fetch_file "media/ns-security.timer" "/etc/systemd/system/ns-security.timer" >/dev/null 2>&1 || true
mkdir -p /etc/ns-panel/security-baseline /etc/ns-panel/security-quarantine
chmod 700 /etc/ns-panel/security-baseline /etc/ns-panel/security-quarantine
touch /var/log/ns-security.log; chmod 600 /var/log/ns-security.log
cat >/etc/logrotate.d/ns-security <<'EOF'
/var/log/ns-security.log {
    weekly
    rotate 8
    compress
    missingok
    notifempty
    create 600 root root
}
EOF
systemctl daemon-reload >/dev/null 2>&1 || true
systemctl enable --now ns-security.timer >/dev/null 2>&1 || true
print_success "Watchdog Keamanan (cek tiap 15 menit)"

# v84: helper Telegram/backup/sertifikat/limit-login + timer
for _h in ns-telegram ns-backup-run ns-cert-check ns-limit-login; do
    fetch_file "media/$_h" "/usr/local/sbin/$_h" >/dev/null 2>&1 || true
    chmod 755 "/usr/local/sbin/$_h" 2>/dev/null || true
done
for _u in ns-backup ns-cert ns-limit-login; do
    fetch_file "media/$_u.service" "/etc/systemd/system/$_u.service" >/dev/null 2>&1 || true
    fetch_file "media/$_u.timer" "/etc/systemd/system/$_u.timer" >/dev/null 2>&1 || true
done
mkdir -p /etc/ns-panel /root/backup; chmod 700 /etc/ns-panel /root/backup
[[ -f /etc/ns-panel/limit-login.conf ]] || { fetch_file "media/limit-login.conf" "/etc/ns-panel/limit-login.conf" >/dev/null 2>&1 || printf 'MAX_LOGIN=2\nENABLED=1\n' > /etc/ns-panel/limit-login.conf; }
chmod 600 /etc/ns-panel/limit-login.conf 2>/dev/null || true
systemctl daemon-reload >/dev/null 2>&1 || true
systemctl enable --now ns-backup.timer ns-cert.timer ns-limit-login.timer >/dev/null 2>&1 || true
print_success "Telegram manual, backup harian, cek sertifikat, limit login"
}

function ins_restart(){
clear
print_install "Restarting  All Packet"
/etc/init.d/nginx restart || true
systemctl restart openvpn-server@server-tcp openvpn-server@server-udp >/dev/null 2>&1 || /etc/init.d/openvpn restart || true
/etc/init.d/ssh restart || systemctl restart ssh || true
/etc/init.d/dropbear restart || systemctl restart dropbear || true
/etc/init.d/vnstat restart || systemctl restart vnstat || true
systemctl restart haproxy || true
/etc/init.d/cron restart || systemctl restart cron || true
    systemctl daemon-reload
    systemctl start netfilter-persistent
    systemctl enable --now nginx
    systemctl enable --now xray
    systemctl enable --now rc-local
    systemctl enable --now dropbear
    systemctl enable --now openvpn-server@server-tcp openvpn-server@server-udp >/dev/null 2>&1 || true
    systemctl enable --now openvpn >/dev/null 2>&1 || true
    systemctl enable --now cron
    systemctl enable --now haproxy
    systemctl enable --now netfilter-persistent
    systemctl enable --now ws
history -c
# Guard: tanpa ini, tiap instalasi ulang menambah satu baris lagi.
grep -qxF 'unset HISTFILE' /etc/profile || echo "unset HISTFILE" >> /etc/profile

cd
rm -f /root/openvpn
rm -f /root/key.pem
rm -f /root/cert.pem
print_success "All Packet"
}

function menu(){
    clear
    print_install "Memasang Menu Packet"
    mkdir -p /usr/local/sbin
    MENU_FILES="addhost addhy addss addssh addslowdns addtr addvless addws edit-quota autobackup autokill autoreboot backup bw cek-keamanan telegram backup-otomatis cek-sertifikat limit-login laporan-bandwidth update-script cekakun cekhy ceklim ceklimslowdns cekloginslowdns cekss cekssh cektr cekvless cekws change-color clearcache clearlog delexp delexpslowdns delhy delss delssh delslowdns deltr delvless delws fixcert fixweb ns-cert-lib ns-nat-ports ns-onering-link cek-udp fix-haproxy limitspeed lock m-hy m-sshws m-slowdns ns-slowdns-display m-ssws m-system m-trojan m-vless m-vmess member memberslowdns menu menu-backup ns-slowdns pasangdomain prot renewhy renewss renewssh renewslowdns renewtr renewvless renewws restart restore-backup restore run sdo speedtest tendang tendangslowdns killuser lockxray editpass trial trialhy trialss trialtr trialvless trialws trialslowdns udepe ui-theme unlock update-menu web-accounts xp"
    local missing=""
    for file in $MENU_FILES; do
        if fetch_file "menu/$file" "/usr/local/sbin/$file" >/dev/null 2>&1; then
            chmod +x "/usr/local/sbin/$file"
        else
            missing="$missing $file"
        fi
    done
    if fetch_file "media/tunnel" "/usr/local/sbin/tunnel" >/dev/null 2>&1; then
        chmod +x /usr/local/sbin/tunnel
    else
        missing="$missing tunnel"
    fi
    if [[ -n "$missing" ]]; then
        echo -e "${Y} Menu berikut gagal dipasang (periksa paket / koneksi):${NC}$missing"
    fi
    # Port publik NAT (NodeKPT 30014/30015): persist env NS Installer
    # supaya link akun WS polos/TLS memakai port publik yang benar.
    if [[ -n "${NS_NAT_HTTP_PORT:-}${NS_NAT_HTTPS_PORT:-}${NS_NAT_SSH_PORT:-}" ]]; then
        mkdir -p /etc/ns-panel
        {
            [[ "${NS_NAT_HTTP_PORT:-}" =~ ^[0-9]{1,5}$ ]] && printf 'NS_NAT_HTTP_PORT=%s\n' "$NS_NAT_HTTP_PORT"
            [[ "${NS_NAT_HTTPS_PORT:-}" =~ ^[0-9]{1,5}$ ]] && printf 'NS_NAT_HTTPS_PORT=%s\n' "$NS_NAT_HTTPS_PORT"
            [[ "${NS_NAT_SSH_PORT:-}" =~ ^[0-9]{1,5}$ ]] && printf 'NS_NAT_SSH_PORT=%s\n' "$NS_NAT_SSH_PORT"
        } > /etc/ns-panel/nat.conf && chmod 0644 /etc/ns-panel/nat.conf
        echo -e "${G} Port publik NAT: WS polos ${NS_NAT_HTTP_PORT:-80}, WS TLS ${NS_NAT_HTTPS_PORT:-443}${NC}"
    fi
    # Bug host OneRing (v72): env NS_ONERING_BUG dipersist; tanpa env,
    # buat template config (default link = host-domain) bila belum ada.
    mkdir -p /etc/ns-panel
    if [[ "${NS_ONERING_BUG:-}" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*$ ]]; then
        printf '# Bug host OneRing panel NS (link sni=onering:<host>:<bug>).\nNS_ONERING_BUG=%s\n' "$NS_ONERING_BUG" > /etc/ns-panel/onering.conf
        chmod 0644 /etc/ns-panel/onering.conf
        echo -e "${G} Bug host OneRing: $NS_ONERING_BUG (/etc/ns-panel/onering.conf)${NC}"
    elif [[ ! -e /etc/ns-panel/onering.conf ]]; then
        printf '# Bug host OneRing panel NS (link sni=onering:<host>:<bug>).\n# Isi bug operator lalu simpan; kosong = host-domain VPS.\n#NS_ONERING_BUG=bug.example.com\n' > /etc/ns-panel/onering.conf
        chmod 0644 /etc/ns-panel/onering.conf
    fi
    print_success "Menu Packet"
}

function install_web_portal(){
    clear
    print_install "Installing NS TUNNELING Web Account Portal"
    apt-get install "${APT_ARGS[@]}" python3 sudo openssl >/dev/null 2>&1 || true
    install -d -o root -g www-data -m 0750 /etc/ns-tunneling
    install -d -o root -g root -m 0755 /usr/local/lib/ns-tunneling-portal
    fetch_file "web-portal/app.py" "/usr/local/lib/ns-tunneling-portal/app.py" || { echo -e "${R} Gagal memasang web-portal/app.py.${NC}"; return 1; }
    fetch_file "web-portal/create-account" "/usr/local/sbin/ns-tunneling-create-user" || { echo -e "${R} Gagal memasang web-portal/create-account.${NC}"; return 1; }
    fetch_file "web-portal/update-admin" "/usr/local/sbin/ns-tunneling-portal-update-auth" || { echo -e "${R} Gagal memasang web-portal/update-admin.${NC}"; return 1; }
    fetch_file "web-portal/ns-tunneling-portal.service" "/etc/systemd/system/ns-tunneling-portal.service" || { echo -e "${R} Gagal memasang ns-tunneling-portal.service.${NC}"; return 1; }
    chmod 0755 /usr/local/lib/ns-tunneling-portal/app.py
    chown root:root /usr/local/lib/ns-tunneling-portal/app.py
    chmod 0750 /usr/local/sbin/ns-tunneling-create-user /usr/local/sbin/ns-tunneling-portal-update-auth
    chown root:root /usr/local/sbin/ns-tunneling-create-user /usr/local/sbin/ns-tunneling-portal-update-auth
    chmod 0644 /etc/systemd/system/ns-tunneling-portal.service

    # Halaman sambutan publik (menggantikan halaman default "Welcome to nginx!")
    fetch_file "web-portal/index.html" "/var/www/html/index.html" >/dev/null 2>&1 || true
    rm -f /var/www/html/index.nginx-debian.html
    chmod 0644 /var/www/html/index.html 2>/dev/null || true

    local credential_file="/etc/ns-tunneling/portal-credentials.txt"
    local legacy_credential_file="/root/ns-tunneling-portal.txt"
    if [[ ! -s "$credential_file" && -s "$legacy_credential_file" ]]; then
        install -o root -g root -m 0600 "$legacy_credential_file" "$credential_file"
    fi
    if [[ ! -s "$credential_file" ]]; then
        umask 077
        printf 'Username: admin\nPassword: %s\n' "$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')" > "$credential_file"
    fi
    chmod 0600 "$credential_file"
    local portal_password portal_username
    portal_password="$(sed -n 's/^Password: //p' "$credential_file" | head -n1)"
    portal_username="$(sed -n 's/^Username: //p' "$credential_file" | head -n1)"
    if [[ ! "$portal_username" =~ ^[a-z_][a-z0-9_-]{1,31}$ ]]; then
        portal_username="admin"
    fi
    if [[ -z "$portal_password" ]]; then
        portal_password="$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')"
    fi
    printf 'Username: %s\nPassword: %s\n' "$portal_username" "$portal_password" > "$credential_file"
    chmod 0600 "$credential_file"
    local config_tmp
    config_tmp="$(mktemp /etc/ns-tunneling/portal.json.XXXXXX)"
    if ! NS_PORTAL_USERNAME="$portal_username" NS_PORTAL_PASSWORD="$portal_password" python3 - <<'PY' > "$config_tmp"
import hashlib, json, os, secrets
username = os.environ["NS_PORTAL_USERNAME"]
password = os.environ["NS_PORTAL_PASSWORD"].encode("utf-8")
salt = secrets.token_bytes(24)
iterations = 310000
data = {
    "username": username,
    "salt": salt.hex(),
    "password_hash": hashlib.pbkdf2_hmac("sha256", password, salt, iterations).hex(),
    "iterations": iterations,
    "session_secret": secrets.token_hex(32),
}
print(json.dumps(data))
PY
    then
        rm -f "$config_tmp"
        echo -e "${R} Gagal membuat portal.json; konfigurasi lama dipertahankan.${NC}"
        return 1
    fi
    # Jangan timpa portal.json lama dengan file kosong/rusak.
    if ! python3 -m json.tool "$config_tmp" >/dev/null 2>&1; then
        rm -f "$config_tmp"
        echo -e "${R} portal.json baru tidak valid; konfigurasi lama dipertahankan.${NC}"
        return 1
    fi
    unset portal_password NS_PORTAL_PASSWORD
    chown root:www-data "$config_tmp"
    chmod 0640 "$config_tmp"
    mv -f "$config_tmp" /etc/ns-tunneling/portal.json
    # Berkas token "ingat saya" portal (30 hari): milik www-data agar portal bisa menulisnya.
    if [[ ! -f /etc/ns-tunneling/portal-remember.json ]]; then
        printf '{}' > /etc/ns-tunneling/portal-remember.json
    fi
    chown www-data:www-data /etc/ns-tunneling/portal-remember.json
    chmod 0600 /etc/ns-tunneling/portal-remember.json
    # Berkas data member dan kepemilikan akun (milik www-data agar portal bisa menulisnya).
    for portal_file in portal-members.json portal-owners.json; do
        if [[ ! -f "/etc/ns-tunneling/$portal_file" ]]; then
            printf '{}' > "/etc/ns-tunneling/$portal_file"
        fi
        chown www-data:www-data "/etc/ns-tunneling/$portal_file"
        chmod 0600 "/etc/ns-tunneling/$portal_file"
    done

    cat >/etc/sudoers.d/ns-tunneling-portal <<'EOF'
www-data ALL=(root) NOPASSWD: /usr/local/sbin/ns-tunneling-create-user, /usr/local/sbin/ns-tunneling-portal-update-auth
EOF
    chmod 0440 /etc/sudoers.d/ns-tunneling-portal
    if command -v visudo >/dev/null 2>&1 && ! visudo -cf /etc/sudoers.d/ns-tunneling-portal >/dev/null 2>&1; then
        rm -f /etc/sudoers.d/ns-tunneling-portal
        echo -e "${R} Konfigurasi sudoers portal tidak valid; fitur pembuatan akun web tidak aktif.${NC}"
        return 1
    fi

    systemctl daemon-reload
    if ! systemctl enable --now ns-tunneling-portal; then
        echo -e "${R} Portal gagal dijalankan; periksa: journalctl -u ns-tunneling-portal${NC}"
        return 1
    fi
    local portal_ready=0 attempt
    for attempt in 1 2 3 4 5; do
        if curl -fsS --max-time 3 http://127.0.0.1:8188/ >/dev/null 2>&1; then
            portal_ready=1
            break
        fi
        sleep 1
    done
    if [[ "$portal_ready" == "1" ]]; then
        echo -e "${G} Portal web terverifikasi aktif di 127.0.0.1:8188${NC}"
    else
        echo -e "${R} Portal belum merespons di 127.0.0.1:8188; periksa: journalctl -u ns-tunneling-portal -n 30${NC}"
    fi
    local portal_domain
    portal_domain="$(cat /etc/xray/domain 2>/dev/null || cat /etc/xray/ipvps 2>/dev/null || echo 'IP-VPS')"
    echo -e "${G} Portal : https://${portal_domain}/${NC}"
    echo -e "${Y} Kredensial administrator tersimpan di /etc/ns-tunneling/portal-credentials.txt (mode 600).${NC}"
    print_success "NS TUNNELING Web Account Portal"
}
# v58.2-portal-api — aktifkan API JSON pembuatan akun portal (POST /api/v1/accounts)
# untuk aplikasi Tunneling SSH Xray v1.1.0. IDEMPOTENT — aman dipanggil ulang.
# Dipanggil dari instal() tepat setelah install_web_portal.
#
# PENTING: install_web_portal meregenerasi /etc/ns-tunneling/portal.json UTUH
# (tanpa api_key) setiap kali instalasi dijalankan. Fungsi ini mengembalikan
# kunci lama dengan prioritas: (a) api_key yang masih ada di portal.json,
# lalu (b) /etc/ns-tunneling/portal-api-key.txt (file ini TIDAK dihapus oleh
# install_web_portal maupun --fresh), baru (c) generate kunci baru bila
# keduanya tidak ada. Jadi instalasi ulang TIDAK mengganti kunci API.
# Field lain portal.json TIDAK disentuh (tulis atomik, root:www-data 0640).
#
# Blok nginx "location = /api/v1/accounts" SUDAH ada di media/xray.conf
# sumber, jadi instalasi baru otomatis menerimanya lewat fetch_file di
# install_xray (baris ~641). Fungsi ini hanya MEMASTIKAN blok itu ada di
# /etc/nginx/conf.d/xray.conf yang sedang berjalan (mis. bila file itu
# pernah diubah manual setelah instalasi) — idempotent, tidak pernah
# menduplikasi blok. "location = /" nginx hanya cocok untuk path "/" persis,
# jadi tanpa blok ini /api/v1/accounts jatuh ke backend SSH-WS 10016.
function ensure_portal_api(){
    local portal_config="/etc/ns-tunneling/portal.json"
    local portal_key_file="/etc/ns-tunneling/portal-api-key.txt"
    local portal_app="/usr/local/lib/ns-tunneling-portal/app.py"
    local nginx_conf="/etc/nginx/conf.d/xray.conf"
    local api_key="" new_key=0

    # Portal harus sudah terinstal (oleh install_web_portal). Fungsi ini
    # TIDAK memasang portal dari nol dan TIDAK membuat portal.json baru —
    # membuat portal.json berarti membuat password admin baru.
    if [[ ! -f "$portal_app" || ! -f "$portal_config" ]]; then
        echo -e "${R} API portal tidak diaktifkan: portal belum terinstal (portal.json/app.py tidak ada). Jalankan instalasi portal dulu.${NC}"
        return 1
    fi
    command -v python3 >/dev/null 2>&1 || { echo -e "${R} API portal tidak diaktifkan: python3 tidak ditemukan.${NC}"; return 1; }
    python3 -m json.tool "$portal_config" >/dev/null 2>&1 || { echo -e "${R} API portal tidak diaktifkan: portal.json rusak (bukan JSON valid).${NC}"; return 1; }

    # (a) Kunci lama di portal.json, bila masih ada.
    api_key="$(python3 - "$portal_config" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as h:
    print(json.load(h).get("api_key") or "")
PY
)"
    # (b) Kunci lama di portal-api-key.txt (bertahan melewati instalasi ulang).
    if [[ -z "$api_key" && -s "$portal_key_file" ]]; then
        api_key="$(head -n1 "$portal_key_file" | tr -d '[:space:]')"
    fi
    # (c) Generate kunci baru bila keduanya tidak ada.
    if [[ -z "$api_key" ]]; then
        api_key="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
        new_key=1
    fi
    # Tulis api_key ke portal.json secara atomik; field lain utuh.
    API_KEY="$api_key" python3 - "$portal_config" <<'PY'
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
    try:
        os.chown(tmp, 0, grp.getgrnam("www-data").gr_gid)
    except KeyError:
        os.chown(tmp, 0, 0)
    os.replace(tmp, path)
finally:
    if os.path.exists(tmp):
        os.unlink(tmp)
PY
    python3 -m json.tool "$portal_config" >/dev/null 2>&1 || { echo -e "${R} portal.json rusak setelah penambahan api_key — periksa /etc/ns-tunneling/.${NC}"; return 1; }
    # Arsip kunci (0600). Bila kunci sudah lama, file ini hanya dibuat bila belum ada.
    if [[ ! -f "$portal_key_file" ]]; then
        umask 077
        printf '%s\n' "$api_key" > "$portal_key_file"
        chmod 0600 "$portal_key_file"
    fi
    if [[ "$new_key" == "1" ]]; then
        echo -e "${G} API key portal baru dibuat dan disimpan di $portal_key_file (0600).${NC}"
    else
        echo -e "${G} API key portal lama dipulihkan (tidak diganti).${NC}"
    fi

    # Pastikan blok nginx ada di file yang sedang berjalan (idempotent).
    if [[ -f "$nginx_conf" ]]; then
        if grep -q "location = /api/v1/accounts" "$nginx_conf"; then
            echo -e "${G} Blok nginx /api/v1/accounts sudah ada — dilewati.${NC}"
        else
            local nginx_bak="${nginx_conf}.bak.$(date +%Y%m%d-%H%M%S)"
            cp -a "$nginx_conf" "$nginx_bak"
            if ! python3 - "$nginx_conf" <<'PY'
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
            then
                cp -a "$nginx_bak" "$nginx_conf"
                echo -e "${Y} Peringatan: patch nginx /api/v1/accounts dibatalkan (anchor tidak ditemukan); API tetap jalan di 127.0.0.1:8188.${NC}"
            elif command -v nginx >/dev/null 2>&1 && nginx -t >/dev/null 2>&1; then
                systemctl reload nginx
                echo -e "${G} Blok nginx /api/v1/accounts ditambah + nginx di-reload.${NC}"
            else
                cp -a "$nginx_bak" "$nginx_conf"
                echo -e "${Y} Peringatan: nginx -t gagal — patch nginx dibatalkan (file dipulihkan); API tetap jalan di 127.0.0.1:8188.${NC}"
            fi
        fi
    else
        echo -e "${Y} Peringatan: $nginx_conf tidak ditemukan — lewati patch nginx. Pastikan https://<domain>/api/v1/accounts di-proxy ke 127.0.0.1:8188 secara manual.${NC}"
    fi

    # Restart portal + verifikasi endpoint hidup (401 tanpa kunci / 400
    # berkunci + body yang gagal validasi — tanpa membuat akun).
    systemctl daemon-reload
    systemctl restart ns-tunneling-portal
    local ready=0 attempt
    for attempt in 1 2 3 4 5 6 7 8 9 10; do
        if curl -fsS --max-time 3 http://127.0.0.1:8188/ >/dev/null 2>&1; then ready=1; break; fi
        sleep 1
    done
    if [[ "$ready" != "1" ]]; then
        echo -e "${R} Portal tidak merespons di 127.0.0.1:8188 setelah restart — cek: journalctl -u ns-tunneling-portal -n 30${NC}"
        return 1
    fi
    local code_nokey code_key
    code_nokey="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -X POST http://127.0.0.1:8188/api/v1/accounts -H 'Content-Type: application/json' -d '{"protocol":"ssh","username":"cek","days":30}' || echo 000)"
    if [[ "$code_nokey" != "401" ]]; then
        echo -e "${R} Verifikasi API gagal: POST tanpa kunci harus 401, dapat $code_nokey.${NC}"
        return 1
    fi
    code_key="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -X POST http://127.0.0.1:8188/api/v1/accounts -H 'Content-Type: application/json' -H "X-API-Key: $api_key" -d '{"protocol":"tidak-ada","username":"cek","days":30}' || echo 000)"
    if [[ "$code_key" != "400" ]]; then
        echo -e "${R} Verifikasi API gagal: POST berkunci + protocol salah harus 400, dapat $code_key.${NC}"
        return 1
    fi
    echo -e "${G} Verifikasi API OK: tanpa kunci -> 401, berkunci + body salah -> 400 (endpoint hidup, tanpa membuat akun).${NC}"
    local portal_domain
    portal_domain="$(cat /etc/xray/domain 2>/dev/null || echo '<domain-vps>')"
    echo -e "${G} API pembuatan akun aktif: https://${portal_domain}/api/v1/accounts${NC}"
    if [[ "$new_key" == "1" ]]; then
        echo -e "${Y} API Key : $api_key${NC}"
        echo -e "${Y} (Kunci ini HANYA dicetak sekali di sini; salin ke form server di aplikasi Tunneling SSH Xray. Arsip: $portal_key_file)${NC}"
    else
        echo -e "${Y} API Key : (sudah ada — lihat $portal_key_file di VPS)${NC}"
    fi
    return 0
}

function profile(){
clear
    cat >/root/.profile <<EOF
# ~/.profile: executed by Bourne-compatible login shells.
if [ "$BASH" ]; then
    if [ -f ~/.bashrc ]; then
        . ~/.bashrc
    fi
fi
mesg n || true
menu
EOF

cat >/etc/cron.d/xp_all <<-END
		SHELL=/bin/sh
		PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
		2 0 * * * root /usr/local/sbin/xp
	END
	cat >/etc/cron.d/logclean <<-END
		SHELL=/bin/sh
		PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
		*/20 * * * * root /usr/local/sbin/clearlog
		END
    chmod 644 /root/.profile
	
    cat >/etc/cron.d/daily_reboot <<-END
		SHELL=/bin/sh
		PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
		0 5 * * * root /sbin/reboot
	END
	# Satu jalur cron backup saja (autobackup menu memakai blok
	# BEGIN_Backup di /etc/crontab; jangan sampai dobel jalan).
	if grep -q '^# BEGIN_Backup' /etc/crontab 2>/dev/null; then
		rm -f /etc/cron.d/backup
	else
		cat >/etc/cron.d/backup <<-END
			SHELL=/bin/sh
			PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
			0 1 * * * root /usr/local/sbin/backup >>/var/log/ns-tunneling-backup.log 2>&1
		END
	fi
    # Cron limit_ip/limit_ip2 lama hanya berisi SHELL/PATH tanpa
    # perintah (mati/no-op): hapus, jangan dibuat lagi. Penegak limit
    # jalan sebagai service systemd (vmip/vlip/trip/ssip/hyip/hyquota).
    rm -f /etc/cron.d/limit_ip /etc/cron.d/limit_ip2
# v82 log dipertahankan:     echo "*/1 * * * * root echo -n > /var/log/nginx/access.log" >/etc/cron.d/log.nginx
# v82 log dipertahankan:     echo "*/1 * * * * root echo -n > /var/log/xray/access.log" >/etc/cron.d/log.xray
    service cron restart
    cat >/home/daily_reboot <<-END
		5
	END

cat >/etc/systemd/system/rc-local.service <<EOF
[Unit]
Description=/etc/rc.local
ConditionPathExists=/etc/rc.local
[Service]
Type=forking
ExecStart=/etc/rc.local start
TimeoutSec=0
StandardOutput=tty
RemainAfterExit=yes
SysVStartPriority=99
[Install]
WantedBy=multi-user.target
EOF

# Guard: tanpa ini, tiap instalasi ulang menambah duplikat baris.
grep -qxF '/bin/false' /etc/shells || echo "/bin/false" >>/etc/shells
grep -qxF '/usr/sbin/nologin' /etc/shells || echo "/usr/sbin/nologin" >>/etc/shells
cat >/etc/rc.local <<EOF
#!/bin/sh -e
# rc.local - firewall helper for SlowDNS (v77: DNAT UDP 53 -> 127.0.0.1:5300/15354)
# Baris disable_ipv6 di bawah dulu ditambahkan ssh() ke rc.local lama, lalu
# profile() menimpa seluruh file sehingga hilang. Kini digabung di sini.
echo 1 > /proc/sys/net/ipv6/conf/all/disable_ipv6
if [ -s /etc/slowdns/nsdomain ] || [ -s /etc/nsdns/nsdomain ]; then
    iptables -C INPUT -p udp --dport 53 -j ACCEPT 2>/dev/null || iptables -I INPUT -p udp --dport 53 -j ACCEPT
    # dns53-apply menjalankan ulang rules-apply di akhir; rules-apply
    # sekali lagi di sini sebagai lapis kedua anti urutan boot.
    [ -x /usr/local/sbin/ns-dns53-apply ] && /usr/local/sbin/ns-dns53-apply >/dev/null 2>&1 || true
    [ -x /usr/local/sbin/ns-slowdns-rules-apply ] && /usr/local/sbin/ns-slowdns-rules-apply apply >/dev/null 2>&1 || true
fi
# Port web tetap terbuka sesudah reboot (aturan iptables bisa hilang
# bila netfilter-persistent tidak memuatnya).
[ -x /usr/local/sbin/fixweb ] && /usr/local/sbin/fixweb --firewall-only >/dev/null 2>&1 || true
exit 0
EOF

    chmod +x /etc/rc.local
    systemctl daemon-reload >/dev/null 2>&1 || true
    systemctl enable --now rc-local >/dev/null 2>&1 || true
    netfilter-persistent save >/dev/null 2>&1 || true
    
    AUTOREB=$(cat /home/daily_reboot)
    SETT=11
    if [ $AUTOREB -gt $SETT ]; then
        TIME_DATE="PM"
    else
        TIME_DATE="AM"
    fi
print_success "Menu Packet"
}

function enable_services(){
clear
print_install "Enable Service"
    systemctl daemon-reload
    systemctl start netfilter-persistent
    systemctl enable --now rc-local
    systemctl enable --now cron
    systemctl enable --now netfilter-persistent
    modprobe tun >/dev/null 2>&1 || true
    systemctl enable --now openvpn-server@server-tcp openvpn-server@server-udp >/dev/null 2>&1 || true
    systemctl restart nginx >/dev/null 2>&1 || true
    systemctl restart xray >/dev/null 2>&1 || true
    systemctl restart cron >/dev/null 2>&1 || true
    systemctl restart haproxy >/dev/null 2>&1 || true
    # Web portal harus benar-benar menjawab: buka firewall port web,
    # pastikan HAProxy/nginx/portal listen, verifikasi lokal.
    if [ -x /usr/local/sbin/fixweb ]; then
        NS_WEB_PAYLOAD="$(pwd)" /usr/local/sbin/fixweb || echo -e "${Y} fixweb: web belum menjawab lokal, cek /root/fixweb.log / jalankan menu fixweb.${NC}"
    fi
    netfilter-persistent save >/dev/null 2>&1 || true
    print_success "Enable Service"
    clear
}

function instal(){
clear
    first_setup
    nginx_install
    base_package
    install_speedtest_ookla
    make_folder_xray
    pasang_domain
    password_default
    pasang_ssl
    if ! install_xray; then
        echo -e "${R} Instalasi dihentikan karena Xray belum terpasang dengan benar.${NC}"
        exit 1
    fi
    if ! install_hysteria2; then
        echo -e "${R} Instalasi dihentikan karena Hysteria2 belum terpasang dengan benar.${NC}"
        exit 1
    fi
    ssh
    udp_mini
    if ! dns_fwd; then
        echo -e "${R} Instalasi dihentikan karena DNS forwarder/demux UDP53 belum terpasang dengan benar.${NC}"
        exit 1
    fi
    if ! ssh_slow; then
        echo -e "${R} Instalasi dihentikan karena SlowDNS merged belum terpasang dengan benar.${NC}"
        exit 1
    fi
    ins_SSHD
    ins_dropbear
    ins_Fail2ban
    ins_vnstat
    ins_openvpn
    unify_versions
    ins_backup
    ins_swab
    ins_epro
    ins_onering
    ins_restart
    menu
    if ! install_web_portal; then
        echo -e "${R} Instalasi dihentikan karena portal web belum terpasang dengan benar.${NC}"
        exit 1
    fi
    if ! ensure_portal_api; then
        echo -e "${Y} Peringatan: API pembuatan akun portal (POST /api/v1/accounts) belum aktif — instalasi tetap dilanjutkan; portal web tetap jalan. Aktifkan manual nanti dengan memastikan api_key di /etc/ns-tunneling/portal.json lalu restart ns-tunneling-portal.${NC}"
    fi
    profile
    ins_security
    /usr/local/sbin/ns-security --baseline || true
    enable_services
    restart_system
}
instal
echo ""
history -c
secs_to_human "$(($(date +%s) - ${start}))"
hostnamectl set-hostname "$(cat /etc/xray/domain 2>/dev/null || echo ns-tunneling)" || true
echo -e "${G} Script Successfully Installed"
echo "Ringkasan service setelah instalasi:"
for svc in ssh dropbear nginx haproxy xray hysteria-server ws ns-onering ns-tunneling-portal cron netfilter-persistent rc-local slowdns slowdns-1ft slowdns-dark slowdns-hc slowdns-mux slowdns-rules nsdns ns-dns-demux ns-dnsfwd ns-dns53-split vmip vlip trip ssip hyip hyquota limitvmess limitvless limittrojan limitshadowsocks udp-mini-1 udp-mini-2 udp-mini-3 udp-custom openvpn-server@server-tcp openvpn-server@server-udp vnstat atd; do
    printf "  %-32s : " "$svc"
    systemctl is-active "$svc" 2>/dev/null || true
done
if [[ -s /etc/nsdns/nsdomain ]]; then
    echo "NSDNS_NS=$(head -n1 /etc/nsdns/nsdomain | tr -d '[:space:]')"
    [[ -s /etc/nsdns/server.pub ]] && echo "NSDNS_PUBKEY=$(head -n1 /etc/nsdns/server.pub | tr -d '[:space:]')"
fi
# --- v76/v77: verifikasi probe NYATA sebelum reboot (v77 poll NSDNS valid) -------------------------
# Sampai v75 setup.sh reboot tanpa pernah membuktikan jalur UDP 53:
# service aktif + aturan ada dilaporkan sukses padahal query resolver
# tidak sampai backend. Sekarang probe backend loopback + resolver
# publik wajib lulus (satu retry perbaikan), kalau tidak TIDAK reboot
# dan error jelas, supaya log tidak hilang dan masalah bisa diperbaiki
# di sesi yang sama. Pengecualian VPS NAT (UDP 53 publik tidak
# diteruskan provider): probe dicetak, reboot tetap jalan.
verify_slowdns_before_reboot() {
    if [[ ! -s /etc/slowdns/nsdomain && ! -f /etc/slowdns/merged && ! -s /etc/nsdns/nsdomain ]]; then
        echo "SLOWDNS_PROBE_OK=1"
        echo "NSDNS_PROBE_OK=1"
        echo "SLOWDNS_RULES_OK=1"
        echo "SLOWDNS_DEMUX_OK=1"
        echo "SlowDNS/NSDNS tidak terkonfigurasi; probe dilewati."
        return 0
    fi
    if [[ ! -x /usr/local/sbin/ns-slowdns-probe ]]; then
        echo -e "${R} [ERROR] /usr/local/sbin/ns-slowdns-probe tidak ada; verifikasi SlowDNS tidak bisa jalan.${NC}"
        return 1
    fi
    echo "Verifikasi SlowDNS/NSDNS (probe backend + resolver publik 8.8.8.8/1.1.1.1)..."
    [[ -x /usr/local/sbin/ns-slowdns-rules-apply ]] && /usr/local/sbin/ns-slowdns-rules-apply apply | tee /root/slowdns-rules.log
    if /usr/local/sbin/ns-slowdns-probe | tee /root/slowdns-probe.log; then
        echo -e "${G} Probe SlowDNS/NSDNS lulus.${NC}"
        return 0
    fi
    echo -e "${Y} Probe gagal; retry perbaikan sekali (restart demux + dns53-apply + restart slowdns lalu nsdns + rules-apply) lalu probe ulang...${NC}"
    systemctl restart ns-dns-demux >/dev/null 2>&1 || true
    sleep 1
    [[ -x /usr/local/sbin/ns-dns53-apply ]] && /usr/local/sbin/ns-dns53-apply >/dev/null 2>&1 || true
    [[ -s /etc/slowdns/nsdomain || -f /etc/slowdns/merged ]] && systemctl restart slowdns slowdns-1ft >/dev/null 2>&1 || true
    [[ -f /etc/systemd/system/slowdns-dark.service ]] && systemctl restart slowdns-dark >/dev/null 2>&1 || true
    [[ -s /etc/nsdns/nsdomain ]] && systemctl restart nsdns >/dev/null 2>&1 || true
    sleep 2
    [[ -x /usr/local/sbin/ns-slowdns-rules-apply ]] && /usr/local/sbin/ns-slowdns-rules-apply apply | tee /root/slowdns-rules.log
    if /usr/local/sbin/ns-slowdns-probe | tee /root/slowdns-probe.log; then
        echo -e "${G} Probe SlowDNS/NSDNS lulus sesudah retry perbaikan.${NC}"
        return 0
    fi
    local _nat_http="" _nat_https=""
    _nat_http="$(grep '^NS_NAT_HTTP_PORT=' /etc/ns-panel/nat.conf 2>/dev/null | tail -n1 | cut -d= -f2)"
    _nat_https="$(grep '^NS_NAT_HTTPS_PORT=' /etc/ns-panel/nat.conf 2>/dev/null | tail -n1 | cut -d= -f2)"
    if [[ ( -n "$_nat_http" && "$_nat_http" != "80" ) || ( -n "$_nat_https" && "$_nat_https" != "443" ) ]]; then
        echo "SLOWDNS_PROBE_NAT_SKIP=1"
        echo -e "${Y} Probe SlowDNS gagal tetapi VPS ini NAT (publik HTTP=${_nat_http:-80} HTTPS=${_nat_https:-443}); UDP 53 publik tidak diteruskan provider, SlowDNS/NSDNS dari internet memang tidak bisa di VPS ini. Reboot tetap dilanjutkan untuk web/panel.${NC}"
        return 0
    fi
    return 1
}
if ! verify_slowdns_before_reboot; then
    echo -e "${R} [ERROR] INSTALASI BELUM SELESAI: probe SlowDNS/NSDNS GAGAL (lihat SLOWDNS_PROBE_OK/NSDNS_PROBE_OK/SLOWDNS_RULES_OK/SLOWDNS_DEMUX_OK di atas, /root/slowdns-probe.log, /root/slowdns-rules.log).${NC}"
    echo -e "${R} VPS TIDAK di-reboot supaya log dan sesi ini tidak hilang.${NC}"
    echo "Periksa: delegasi NS di Cloudflare (tunnel/HC/Xray: A glue <ns> -> IP VPS + NS <ns> -> <ns> sendiri; NSDNS: NS -> host VPS),"
    echo "  systemctl status slowdns nsdns ns-dns-demux slowdns-rules ns-dns53-split"
    echo "  /usr/local/sbin/ns-slowdns-rules-apply status"
    echo "Sesudah diperbaiki dan probe lulus, reboot manual: reboot"
    exit 1
fi
echo "VPS akan reboot otomatis untuk menerapkan semua service."
sleep 5
reboot
