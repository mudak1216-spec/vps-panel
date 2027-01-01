#!/usr/bin/env bash
# cf-lib.sh -- pustaka Cloudflare minimal untuk update-slowdns-merged.sh.
# Port dari standalone v9.9 (cf_api, cf_json_*, zone lookup, random).
# Disengaja MENDUPLIKASI fungsi yang sama di install-slowdns-merged
# (pola panel: tiap script bawa helper sendiri) supaya updater tetap
# jalan walau installer merged belum terpasang. Bila logika CF berubah,
# ubah di KEDUA file. Kredensial TIDAK PERNAH disimpan di sini.
# Caller harus mendefinisikan say()/warn() dulu (atau source file ini
# setelah definisi tersebut); file ini TIDAK mengeksekusi apa pun saat
# di-source.

CF_API_BASE="${CF_API_BASE:-https://api.cloudflare.com/client/v4}"
CF_AUTH_MODE="${CF_AUTH_MODE:-}"
CF_EMAIL="${CF_EMAIL:-${CLOUDFLARE_EMAIL:-}}"
CF_API_KEY="${CF_API_KEY:-${CLOUDFLARE_API_KEY:-}}"
CF_API_TOKEN="${CF_API_TOKEN:-${CLOUDFLARE_API_TOKEN:-}}"
# Mode boleh tidak dikirim NS Installer: simpulkan dari kredensial yang ada
# (token saja = mode token; email+key = mode key). Tanpa ini cf_have_creds
# menolak kredensial env yang sebenarnya lengkap.
if [[ -z "$CF_AUTH_MODE" ]]; then
    if [[ -n "$CF_API_TOKEN" ]]; then CF_AUTH_MODE="token"
    elif [[ -n "$CF_EMAIL" && -n "$CF_API_KEY" ]]; then CF_AUTH_MODE="key"; fi
fi
CF_ZONE_ID=""
CF_ZONE_ID_FOUND=""; CF_ZONE_NAME_FOUND=""; CF_ZONE_TRIED=""; CF_LAST_ERROR=""
CF_ZONE_NAME=""

trim_ws() { printf '%s' "$1" | tr -d '[:space:]'; }
read_first_line() { [[ -s "$1" ]] && head -n 1 "$1" | tr -d '[:space:]' || echo ""; }
dom_host() { read_first_line /etc/xray/domain; }

random_suffix() {
    local len="${1:-4}" set="${2:-alnum}" out=""
    local alpha="abcdefghijklmnopqrstuvwxyz0123456789"
    [[ "$set" == "alpha" ]] && alpha="abcdefghijklmnopqrstuvwxyz"
    if [[ -r /dev/urandom ]]; then
        out="$(tr -dc "$alpha" < /dev/urandom | head -c "$len" || true)"
    fi
    while (( ${#out} < len )); do
        out+="${alpha:$(( RANDOM % ${#alpha} )):1}"
    done
    printf '%s' "$out"
}
random_host_label() {
    printf '%s%s' "$(random_suffix 2 alpha)" "$(random_suffix 2)"
}
re_randomize() {
    local name="$1" kind="${2:-ssh}" first rest base
    if [[ "$kind" == "host" ]]; then
        if [[ "$name" == *.* ]]; then
            printf '%s.%s' "$(random_host_label)" "${name#*.}"
        else
            printf '%s' "$(random_host_label)"
        fi
        return 0
    fi
    first="${name%%.*}"
    if [[ "$name" == *.* ]]; then rest="${name#*.}"; else rest=""; fi
    # NS pendek langsung di bawah zona: bila nama lama bersarang di
    # bawah host (ns-xxxx.<host>.<zona>), buang label host-nya.
    local _host=""
    _host="$(dom_host 2>/dev/null || true)"
    if [[ -n "$_host" && "$rest" == "$_host" ]]; then
        rest="$(derive_zone "$_host")"
    fi
    if [[ "$first" == nsinject-* ]]; then
        # Awalan nsinject- wajib (routing demux); suffix 2 saja.
        base="nsinject-$(random_suffix 2)"
    else
        base="$(random_host_label)"
    fi
    if [[ -n "$rest" ]]; then
        printf '%s.%s' "$base" "$rest"
    else
        printf '%s' "$base"
    fi
}
derive_zone() {
    local h="$1"
    [[ "$h" == *.* ]] && printf '%s' "${h#*.}" || printf '%s' "$h"
}
pub_ip() {
    local ip
    ip="$(curl -4 -fsS https://ipv4.icanhazip.com 2>/dev/null | tr -d '[:space:]' || true)"
    if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
    fi
    printf '%s' "$ip"
}

cf_api() {
    local method="$1" path="$2" data="${3:-}"
    local -a hdr=( -H "Content-Type: application/json" )
    if [[ "$CF_AUTH_MODE" == "key" ]]; then
        hdr+=( -H "X-Auth-Email: $CF_EMAIL" -H "X-Auth-Key: $CF_API_KEY" )
    else
        hdr+=( -H "Authorization: Bearer $CF_API_TOKEN" )
    fi
    if [[ -n "$data" ]]; then
        curl -sS --max-time 30 --retry 1 -X "$method" "${hdr[@]}" --data "$data" "$CF_API_BASE$path"
    else
        curl -sS --max-time 30 --retry 1 -X "$method" "${hdr[@]}" "$CF_API_BASE$path"
    fi
}
cf_json_id() {
    local body="$1" out=""
    if command -v jq >/dev/null 2>&1; then
        out="$(jq -r '.result[0].id // empty' <<<"$body" 2>/dev/null || true)"
    fi
    if [[ -z "$out" ]]; then
        out="$(grep -oE '"id"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$body" | head -n1 | sed -E 's/.*"id"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/' || true)"
    fi
    printf '%s' "$out"
}
cf_json_success() {
    local body="$1"
    if command -v jq >/dev/null 2>&1 && jq -e '.success == true' <<<"$body" >/dev/null 2>&1; then
        return 0
    fi
    grep -qE '"success"[[:space:]]*:[[:space:]]*true' <<<"$body"
}
cf_json_errors() {
    local body="$1" out=""
    if command -v jq >/dev/null 2>&1; then
        out="$(jq -r '(.errors // [])[] | .message // empty' <<<"$body" 2>/dev/null || true)"
    fi
    if [[ -z "$out" ]]; then
        out="$(grep -oE '"message"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$body" | sed -E 's/.*"message"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/' || true)"
    fi
    printf '%s' "$out"
}
cf_json_content() {
    local body="$1" out=""
    if command -v jq >/dev/null 2>&1; then
        out="$(jq -r '.result[0].content // empty' <<<"$body" 2>/dev/null || true)"
    fi
    if [[ -z "$out" ]]; then
        out="$(grep -oE '"content"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$body" | head -n1 | sed -E 's/.*"content"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/' || true)"
    fi
    printf '%s' "$out"
}
cf_json_zone_names() {
    local body="$1" out=""
    if command -v jq >/dev/null 2>&1; then
        out="$(jq -r '.result[]? | .name // empty' <<<"$body" 2>/dev/null || true)"
    fi
    if [[ -z "$out" ]]; then
        out="$(grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$body" | sed -E 's/.*"name"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/' || true)"
    fi
    if [[ -n "$out" ]]; then
        printf '%s\n' "$out" | LC_ALL=C sort -u
    fi
    return 0
}
cf_list_zones() {
    local body=""
    body="$(cf_api GET "/zones?status=active&per_page=50" || true)"
    if [[ -z "$body" ]]; then
        CF_LAST_ERROR="tidak ada jawaban dari API (kemungkinan timeout jaringan)"
        return 2
    fi
    if ! cf_json_success "$body"; then
        CF_LAST_ERROR="$(cf_json_errors "$body" | head -n1 || true)"
        return 1
    fi
    cf_json_zone_names "$body"
    return 0
}
cf_zone_lookup_for() {
    local zone="$1" body zid
    body="$(cf_api GET "/zones?name=$zone&status=active" || true)"
    [[ -n "$body" ]] || { CF_LAST_ERROR="tidak ada jawaban dari API"; return 1; }
    if ! cf_json_success "$body"; then
        CF_LAST_ERROR="$(cf_json_errors "$body" | head -n1 || true)"
        return 1
    fi
    zid="$(cf_json_id "$body" || true)"
    [[ -n "$zid" ]] || return 1
    CF_ZONE_ID="$zid"
    return 0
}
cf_prompt_creds() {
    local mode="" em="" key="" tok=""
    printf '  Mode autentikasi [1=API Token (disarankan), 2=Email + Global API Key]: '
    read -r -t 60 mode || true
    echo ""
    mode="$(trim_ws "$mode")"
    case "$mode" in
        1|"")
            printf '  API Token Cloudflare: '
            read -r -s -t 60 tok || true
            echo ""
            tok="$(trim_ws "$tok")"
            [[ -n "$tok" ]] || return 1
            CF_AUTH_MODE="token"; CF_API_TOKEN="$tok"
            ;;
        2)
            printf '  Email Cloudflare: '
            read -r -t 60 em || true
            echo ""
            printf '  Global API Key: '
            read -r -s -t 60 key || true
            echo ""
            em="$(trim_ws "$em")"; key="$(trim_ws "$key")"
            [[ -n "$em" && -n "$key" ]] || return 1
            CF_AUTH_MODE="key"; CF_EMAIL="$em"; CF_API_KEY="$key"
            ;;
        *) return 1 ;;
    esac
    return 0
}
cf_have_creds() {
    if [[ "$CF_AUTH_MODE" == "token" && -n "$CF_API_TOKEN" ]]; then return 0; fi
    if [[ "$CF_AUTH_MODE" == "key" && -n "$CF_EMAIL" && -n "$CF_API_KEY" ]]; then return 0; fi
    return 1
}
# Daftar record (nama + content) satu zona+tipe, satu baris "nama<TAB>content".
cf_list_records() {
    local zone_id="$1" type="$2" body=""
    body="$(cf_api GET "/zones/$zone_id/dns_records?type=$type&per_page=100" || true)"
    [[ -n "$body" ]] || return 1
    if command -v jq >/dev/null 2>&1; then
        jq -r '.result[]? | "\(.name)\t\(.content)"' <<<"$body" 2>/dev/null || true
    else
        grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]*"|"content"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$body" \
            | sed -E 's/.*"name"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/; s/.*"content"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/' \
            | paste - - 2>/dev/null || true
    fi
    return 0
}
