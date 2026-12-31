#!/bin/bash
# Perbaikan login web portal v2 + server NSDNS v4.
# v1 gagal di lapangan karena haproxy.cfg merujuk backend
# "nginx_http_handler" yang tidak didefinisikan -> haproxy -c gagal ->
# config lama dipulihkan -> HTTP tetap ditandai https -> cookie Secure
# dibuang browser -> login loop. v2 memperbaiki backend itu, cookie
# portal kini dual (Secure + non-Secure), dan semua error ditampilkan.
# Untuk VPS yang SUDAH terpasang panel: akun/config tidak dihapus.
set -u
cd "$(dirname "$0")"
[ "$(id -u)" = "0" ] || { echo "Jalankan sebagai root."; exit 1; }
LOG=/root/webfix-v2.log
exec > >(tee -a "$LOG") 2>&1
echo "===== webfix v2 $(date '+%F %T') ====="
SRC="."
[ -f web-portal/app.py ] || SRC="webfix"
[ -f "$SRC/web-portal/app.py" ] || { echo "ERROR: file portal tidak ditemukan di $SRC"; exit 1; }
DOMAIN="$(cat /etc/xray/domain 2>/dev/null || cat /root/domain 2>/dev/null || true)"
DOMAIN="$(echo "$DOMAIN" | tr -d '[:space:]')"
echo "Domain terdeteksi: ${DOMAIN:-<kosong>}"
echo "HAProxy: $(haproxy -v 2>/dev/null | head -n1)"
echo "nginx  : $(nginx -v 2>&1 | head -n1)"
BK="/root/backup-sebelum-webfix-v2-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BK"
for f in /usr/local/lib/ns-tunneling-portal/app.py /etc/nginx/conf.d/xray.conf /etc/haproxy/haproxy.cfg /etc/haproxy/hap.pem /etc/xray/xray.crt /etc/xray/xray.key /opt/nsdns/nsdns-server; do
  [ -f "$f" ] && cp -a "$f" "$BK/$(echo "$f" | tr / _)"
done
echo "Backup: $BK"

# --- 0) Validasi config BARU sebelum dipasang (error ditampilkan) ---
TMPD="$(mktemp -d)"
HAPCFG="$SRC/media/haproxy.cfg"
v=$(haproxy -v 2>/dev/null | head -n1 | awk '{print $3}'); maj="${v%%.*}"
if [[ "$maj" =~ ^[0-9]+$ ]] && [ "$maj" -lt 2 ]; then HAPCFG="$SRC/media/haproxy-1.8.cfg"; fi
echo "Config HAProxy dipilih: $HAPCFG (versi terdeteksi: ${v:-?})"
cp "$HAPCFG" "$TMPD/haproxy.cfg"
cp "$SRC/media/xray.conf" "$TMPD/xray.conf"
if [ -n "$DOMAIN" ]; then
  sed -i "s/xxx/${DOMAIN}/g" "$TMPD/haproxy.cfg" "$TMPD/xray.conf"
fi
HAP_OK=1
if ! haproxy -f "$TMPD/haproxy.cfg" -c; then
  echo "ERROR: haproxy -c GAGAL untuk config baru (lihat pesan di atas). Config HAProxy lama TIDAK diganti."
  HAP_OK=0
else
  echo "haproxy -c config baru: OK"
fi

# --- 1) Portal app.py (cookie dual) ---
install -d -m 0755 /usr/local/lib/ns-tunneling-portal
install -m 0755 "$SRC/web-portal/app.py" /usr/local/lib/ns-tunneling-portal/app.py
echo "app.py terpasang: $(sha256sum /usr/local/lib/ns-tunneling-portal/app.py | cut -c1-16) (sumber: $(sha256sum "$SRC/web-portal/app.py" | cut -c1-16))"
python3 -m py_compile /usr/local/lib/ns-tunneling-portal/app.py && echo "py_compile app.py: OK" || echo "ERROR: py_compile app.py GAGAL"

# --- 2) nginx xray.conf (server 1011 HTTP + X-NS-Scheme) ---
install -m 0644 "$TMPD/xray.conf" /etc/nginx/conf.d/xray.conf
if nginx -t; then
  echo "nginx -t: OK"
else
  echo "ERROR: nginx -t GAGAL (lihat di atas), memulihkan xray.conf lama."
  cp -a "$BK/_etc_nginx_conf.d_xray.conf" /etc/nginx/conf.d/xray.conf 2>/dev/null || true
fi

# --- 3) HAProxy (hanya bila valid) ---
if [ "$HAP_OK" = "1" ]; then
  install -m 0644 "$TMPD/haproxy.cfg" /etc/haproxy/haproxy.cfg
  echo "haproxy.cfg baru terpasang."
fi
rm -rf "$TMPD"

# --- 4) Sertifikat HTTPS ---
cert_info() {
  [ -s /etc/xray/xray.crt ] || { echo "sertifikat: tidak ada"; return; }
  echo "sertifikat issuer : $(openssl x509 -in /etc/xray/xray.crt -noout -issuer 2>/dev/null)"
  echo "sertifikat subject: $(openssl x509 -in /etc/xray/xray.crt -noout -subject 2>/dev/null)"
  echo "sertifikat expiry : $(openssl x509 -in /etc/xray/xray.crt -noout -enddate 2>/dev/null)"
}
cert_info
need_cert=0; reason=""
if [ ! -s /etc/xray/xray.crt ] || [ ! -s /etc/xray/xray.key ]; then need_cert=1; reason="file sertifikat/kunci hilang";
elif ! openssl x509 -in /etc/xray/xray.crt -noout -checkend 1209600 >/dev/null 2>&1; then need_cert=1; reason="kedaluwarsa/<14 hari";
elif [ "$(openssl x509 -in /etc/xray/xray.crt -noout -issuer 2>/dev/null | sed 's/^issuer=//')" = "$(openssl x509 -in /etc/xray/xray.crt -noout -subject 2>/dev/null | sed 's/^subject=//')" ]; then need_cert=1; reason="self-signed"; fi
if [ "$need_cert" = "1" ]; then
  echo "Sertifikat perlu diterbitkan ulang: $reason"
  if [ -z "$DOMAIN" ]; then
    echo "ERROR sertifikat: domain kosong (/etc/xray/domain dan /root/domain tidak ada). Lewati."
  else
    echo "DNS $DOMAIN -> $(getent hosts "$DOMAIN" | awk '{print $1}' | paste -sd, -)"
    echo "IP publik VPS  -> $(curl -s --max-time 8 https://api.ipify.org || curl -s --max-time 8 http://ifconfig.me || echo '?')"
    echo "Menghentikan haproxy sementara agar port 80 bebas untuk challenge..."
    systemctl stop haproxy 2>/dev/null || true
    sleep 1
    ss -tlnp 2>/dev/null | grep -E ':80[[:space:]]' || echo "port 80 bebas."
    mkdir -p /root/.acme.sh
    if [ ! -x /root/.acme.sh/acme.sh ]; then
      echo "Mengunduh acme.sh..."
      curl -fsSL https://acme-install.netlify.app/acme.sh -o /root/.acme.sh/acme.sh || echo "ERROR: unduh acme.sh gagal."
      chmod +x /root/.acme.sh/acme.sh 2>/dev/null || true
    fi
    /root/.acme.sh/acme.sh --set-default-ca --server letsencrypt || true
    ACME_LOG=/root/acme-webfix-v2.log
    echo "Menjalankan acme.sh --issue (log: $ACME_LOG)..."
    if /root/.acme.sh/acme.sh --issue -d "$DOMAIN" --standalone -k ec-384 --log "$ACME_LOG" --log-level 2; then
      if /root/.acme.sh/acme.sh --installcert -d "$DOMAIN" --fullchainpath /etc/xray/xray.crt --keypath /etc/xray/xray.key --ecc; then
        echo "Sertifikat Let's Encrypt terpasang."
      else
        echo "ERROR: acme installcert gagal (lihat output di atas)."
      fi
    else
      echo "ERROR: penerbitan Let's Encrypt GAGAL. Baris terakhir log acme:"
      tail -n 25 "$ACME_LOG" 2>/dev/null || true
      echo "Penyebab umum: DNS domain tidak mengarah ke IP VPS ini, port 80 terblokir firewall/provider, atau rate-limit Let's Encrypt. HTTPS akan tetap error sertifikat sampai ini beres; login HTTP tetap bisa."
    fi
    cert_info
  fi
else
  echo "Sertifikat masih valid, tidak diterbitkan ulang."
fi
if [ -s /etc/xray/xray.crt ] && [ -s /etc/xray/xray.key ]; then
  chown root:www-data /etc/xray/xray.key 2>/dev/null || chown root:root /etc/xray/xray.key
  chmod 0640 /etc/xray/xray.key; chmod 0644 /etc/xray/xray.crt
  (umask 077; cat /etc/xray/xray.crt /etc/xray/xray.key > /etc/haproxy/hap.pem)
  chown root:root /etc/haproxy/hap.pem; chmod 0600 /etc/haproxy/hap.pem
  echo "hap.pem dibangun ulang dari sertifikat saat ini."
fi

# --- 5) Server NSDNS v2 ---
if [ -f "$SRC/nsdns/nsdns-server" ] && [ -d /opt/nsdns ]; then
  install -m 0755 "$SRC/nsdns/nsdns-server" /opt/nsdns/nsdns-server
  systemctl restart nsdns || echo "PERINGATAN: restart nsdns gagal."
  echo "nsdns-server v4 terpasang."
fi

# --- 5b) Menu fixcert/addhost: acme ec-384 (ec-256 ditolak acme.sh baru) ---
for m in fixcert addhost; do
  if [ -f "$SRC/menu/$m" ] && [ -e "/usr/local/sbin/$m" ]; then
    install -m 0755 "$SRC/menu/$m" "/usr/local/sbin/$m" && echo "menu $m diperbarui (ec-384)."
  fi
done

# --- 6) Restart + verifikasi ---
systemctl daemon-reload 2>/dev/null || true
for svc in ns-tunneling-portal nginx haproxy; do
  if systemctl restart "$svc"; then echo "restart $svc: OK"; else echo "ERROR: restart $svc GAGAL:"; systemctl status "$svc" --no-pager -l | tail -n 15; fi
done
sleep 2
echo "--- Verifikasi ---"
for svc in ns-tunneling-portal nginx haproxy nsdns; do echo "$svc: $(systemctl is-active "$svc" 2>/dev/null)"; done
ss -tlnp 2>/dev/null | grep -E ':(80|443|1010|1011|8188)[[:space:]]' || true
curl -s -o /dev/null -w 'Portal langsung 127.0.0.1:8188 : %{http_code}\n' http://127.0.0.1:8188/ || true
if [ -n "$DOMAIN" ]; then
  curl -s -o /dev/null -w 'HTTP  via domain                : %{http_code}\n' "http://$DOMAIN/" || true
  curl -sk -o /dev/null -w 'HTTPS via domain (abaikan cert) : %{http_code}\n' "https://$DOMAIN/" || true
  echo "Cek sertifikat yang disajikan HAProxy:"
  echo | openssl s_client -connect "$DOMAIN:443" -servername "$DOMAIN" 2>/dev/null | openssl x509 -noout -issuer -subject -enddate 2>/dev/null || echo "  (gagal membaca sertifikat dari $DOMAIN:443)"
fi
echo "Selesai. Buka http://${DOMAIN:-DOMAIN}/ lalu login (HTTPS juga bila sertifikat Let's Encrypt terpasang)."
echo "Log lengkap: $LOG"
