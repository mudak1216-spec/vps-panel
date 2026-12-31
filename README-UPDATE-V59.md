# Update Panel ke v59 (VPS yang sudah terinstal)

Tanpa instal ulang, tanpa hapus akun, tanpa reboot.

## Cara pakai
1. Upload zip update ke VPS, ekstrak:
   unzip ns-panel-update-v59.zip && cd vip
2. Jalankan sebagai root:
   bash update-v59.sh
3. Perhatikan ringkasan akhir + kode keluarnya (lihat Verifikasi).
4. Buka menu untuk melihat tampilan baru.

Payload yang tidak lengkap (file menu/limit/banner/portal kurang) membuat
update berhenti di awal sebelum mengubah apa pun — ekstrak ulang zip
secara utuh lalu jalankan lagi. Dua update tidak bisa jalan bersamaan
(flock).

## Yang diperbarui
- Semua script menu (tampilan terminal cyan/hijau, hasil buat akun rapi,
  lock/kill/ganti password, cleanup expired).
- Cek akun kini lengkap seperti hasil buat akun (seksi SlowDNS + ports +
  SSH link untuk SSH/SlowDNS; NS Xray untuk akun Xray).
- Seksi SLOWDNS PARSER dihapus dari semua layar akun (duplikat NS
  1FTunnel; info NS/pubkey tetap ada di seksi SLOWDNS).
- Simetri NS: hasil buat akun + cek akun SSH/SlowDNS hanya menampilkan
  NS 1FTunnel + NS HC (tanpa NS Xray), dan sebaliknya akun Xray
  (VMess/VLESS/Trojan) hanya menampilkan NS Xray (tanpa NS 1FTunnel/HC).
  Shadowsocks/Hysteria2 tidak memakai SlowDNS, jadi tidak ada seksi NS.
- Penegak limit IP/kuota (ssip/hyip/hyquota + parser IP toleran format
  log Xray dengan/tanpa kata "from").
- Kuota Hysteria (hyquota): config Hysteria lama ditambal blok
  `trafficStats` (listen 127.0.0.1:10099) + secret acak bila belum ada;
  secret disimpan di /etc/hysteria/.traffic-secret (0600) dan disamakan
  dengan config bila salah satunya sudah ada. Sesudah ditambal,
  hysteria-server di-restart. Config lama dibackup dulu (lihat Rollback).
- Banner Royal Imperial, dengan mode yang sudah terpasang dipertahankan:
  mode html/plain/color dideteksi dari /etc/issue.net, jadi banner
  plain/color tidak dipaksa berubah jadi HTML.
- Web portal (tema baru + Lock/Kill/Ganti Password admin), dipasang lewat
  staging + chmod (app.py 0755, index.html 0644, helper 0750).
- Cron backup didedupe jadi satu jalur: bila blok autobackup di
  /etc/crontab dan /etc/cron.d/backup sama-sama ada, jalur cron.d
  dihapus (dibackup dulu) agar backup tidak jalan dua kali.

## Yang TIDAK diperbarui / tidak disentuh
- Database akun semua protokol, akun SSH sistem, dan password portal.
- Domain, kontrak /root/ns-installer-domains, kunci SlowDNS
  (server.key/server.pub, termasuk jalur HC), dan sertifikat TLS.
- Konfigurasi layanan: config Xray, HAProxy, nginx, OpenVPN, Dropbear,
  dan config Hysteria — kecuali tambalan trafficStats di atas.
- Binary layanan (xray, hysteria, dnstt/SlowDNS merged): update ini
  hanya script menu, penegak limit, banner, dan portal.
- Konfigurasi rclone (`dr:`) dan SMTP/msmtprc: tetap harus diatur
  pemilik VPS (rclone config / menu Autobackup).

## Keamanan
- File lama dibackup ke folder unik anti-timpa
  /root/ns-update-v59-backup-<waktu>-<pid>-<acak>/ (menu lama, app.py,
  index.html, issue.net, limit-ip, config.yaml Hysteria, cron backup).
- Semua kegagalan (termasuk helper update-admin dan service kunci yang
  tidak aktif sesudah restart) masuk daftar gagal dan membuat
  update-v59.sh keluar dengan kode non-zero.
- Hanya service terkait yang di-restart (portal, limit*, hysteria-server
  bila config-nya ditambal, dropbear/ssh untuk banner).

## Verifikasi sesudah update
1. Kode keluar 0 dan baris `[SUKSES]`; bila `[SELESAI DENGAN
   PERINGATAN]`, baca daftar gagalnya — jangan anggap update beres.
2. Status service kunci yang dicetak update (portal, xray, ssip, hyip,
   hyquota, hysteria-server bila ada config, slowdns/slowdns-hc/
   slowdns-mux bila NS terkonfigurasi) semuanya `active`. Cek ulang:
   systemctl is-active ns-tunneling-portal xray ssip hyip hyquota
3. Buka menu: tampilan terminal cyan/hijau, total akun sama seperti
   sebelum update. Cek satu akun SSH dan satu akun Xray (simetri NS).
4. Login web portal sebagai admin; tombol Lock/Kill/Ganti Password ada.
5. Putuskan lalu sambungkan lagi SSH untuk melihat banner (mode sama
   seperti sebelum update).
6. Kuota Hysteria: grep -A2 '^trafficStats:' /etc/hysteria/config.yaml
   dan ls -l /etc/hysteria/.traffic-secret (harus 0600).

## Rollback manual
Backup ada di folder yang dicetak update
(/root/ns-update-v59-backup-<waktu>-<pid>-<acak>/). Contoh:
1. Menu lama (dibackup dengan nama aslinya; file berakhiran .lama
   bukan menu dan tidak boleh ikut ke sbin):
   for f in <backup>/*; do
     case "$f" in *.lama) continue;; esac
     [ -f "$f" ] && cp -a "$f" /usr/local/sbin/
   done
2. Portal: cp -a <backup>/app.py.lama
   /usr/local/lib/ns-tunneling-portal/app.py dan
   cp -a <backup>/index.html.lama /var/www/html/index.html
3. Banner: cp -a <backup>/issue.net.lama /etc/issue.net lalu
   systemctl restart dropbear ssh
4. Limit: cp -a <backup>/limit-ip.lama /usr/bin/limit-ip
5. Config Hysteria (bila tambalan trafficStats ingin dibatalkan):
   cp -a <backup>/config.yaml.lama /etc/hysteria/config.yaml lalu
   systemctl restart hysteria-server (hyquota berhenti menegakkan kuota
   sampai trafficStats dipasang lagi).
6. Cron backup: cp -a <backup>/backup.lama /etc/cron.d/backup dan/atau
   pulihkan <backup>/crontab.lama ke /etc/crontab — pasang satu jalur
   saja.
7. Terakhir: systemctl restart ns-tunneling-portal vmip vlip trip ssip
   hyip hyquota, lalu ulangi Verifikasi di atas.
