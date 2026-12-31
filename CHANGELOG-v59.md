# NS TUNNELING VIP v59 — Changelog

## v59 — Rombak tampilan terminal + banner Royal + fitur lock/kill + audit bug (2026-12-13)

### Tampilan (desain disetujui pengguna)
- Menu utama ditulis ulang gaya terminal: kotak garis tipis cyan, header
  grup hijau `▶ NAMA ───...`, judul gradien cyan→hijau
  `N S   T U N N E L I N G   V I P`, subjudul `Premium VPS Panel`
  (tanpa logo, tanpa nomor versi, tanpa kota hardcode).
- Grup: SERVER PROFILE (dua kolom + bar RAM + total akun + layanan aktif
  + hitungan akun per protokol), SERVICE STATUS (titik ●/○ + port),
  MENU AKUN (01–07), SISTEM & ALAT (08–22), DANGER ZONE merah ([0] Keluar;
  tidak ada fungsi uninstall di panel, jadi tidak ditampilkan menu palsu).
  Prompt `Select an option:`. Nomor & perilaku input lama dipertahankan.
- Tambahan data nyata di menu utama: peringatan jumlah akun kedaluwarsa
  dan sisa masa aktif sertifikat TLS (merah bila < 14 hari), hanya tampil
  bila datanya ada.
- Lebar adaptif 54–78 kolom; di bawah 66 kolom layout satu kolom.
- `menu/ui-theme` dirombak ke gaya yang sama (fungsi sama namanya):
  semua submenu & layar akun otomatis berubah. 71 script menu lain
  disesuaikan warna default emas→cyan/hijau dan kotak ganda→tipis.
- `menu/change-color`: opsi 26 kini Cyan Hijau (Default), emas pindah ke
  opsi 27 Emas VIP (Royal). Conf lama pengguna tetap dihormati.
- Banner SSH Model B Royal Imperial (emas, formal, kata-kata baru) di
  `banner-html.txt`, `media/issue.net`, `media/issue-plain.net`,
  `media/issue-color.net`. `install-banner.sh` menulis banner lokal dari
  heredoc (html/plain/color), tidak lagi mengunduh dari URL eksternal;
  banner lama tetap dibackup.
- Web portal (`app.py`, `index.html`): tema hitam/cyan/hijau gaya
  terminal, judul monospace.

- Layar hasil buat akun dirapikan satu pola kotak cyan + header grup
  hijau: `ui_kv` kini me-wrap nilai panjang (pubkey 64 hex, link,
  payload) di dalam kotak dengan indentasi sejajar, tidak meluber di
  lebar 54 maupun 78. Seksi SLOWDNS 3-PATH / PORTS & SPEC / SLOWDNS
  PARSER (ns-slowdns-display), LINK & INFO, dan MASA AKTIF kini kotak
  yang sama di addssh/addws/addvless/addtr/addss/addhy/addslowdns,
  semua trial*, cekakun, member, memberslowdns. Isi data, link, dan
  payload tidak berubah.

### Fitur baru (CLI + web, backend helper yang sama)
- Helper `web-portal/create-account` subcommand baru: `lock`, `unlock`,
  `kill`, `passwd` (password dari stdin), `services`, `locked-list`.
  Lock SSH/SlowDNS = `passwd -l` + putus sesi. Lock VMess/VLESS/Trojan/
  Shadowsocks/Hysteria2 = blok config + baris DB dipindah ke file
  `.<proto>.locked`, config divalidasi, service di-restart; unlock
  mengembalikan persis. Kill = putus semua sesi user SSH. Ganti password
  untuk SSH/SlowDNS/Hysteria2 (DB ikut diperbarui).
- Script CLI baru: `menu/killuser`, `menu/lockxray`, `menu/editpass`
  (terdaftar di MENU_FILES setup.sh + update-menu). Lock/unlock yang
  sudah ada kini tampil di submenu SSH (13/14) dan SlowDNS (17/18),
  ditambah Kill User + Ganti Password; submenu VMess/VLESS/Trojan/SS/
  Hysteria dapat Lock/Unlock (Hysteria + Ganti Password); menu Sistem
  dapat Cleanup Akun Kedaluwarsa (menjalankan `xp` dengan konfirmasi).
- Web portal (admin saja, di balik login + CSRF yang sudah ada): tombol
  Lock, Kill Sesi (SSH/SlowDNS), Ganti Password (SSH/SlowDNS/Hysteria2)
  per akun, dan seksi Akun Terkunci dengan tombol Unlock. Member
  ditolak untuk aksi-aksi ini.

### Perbaikan bug (audit)
- `menu/renewssh`: tanggal di `.ssh.db` kini ikut diperbarui (dulu akun
  hasil perpanjang bisa terhapus portal setelah tanggal lama lewat).
- `menu/update-menu`: daftar file dilengkapi (killuser/lockxray/editpass
  + restore); unduhan lewat staging agar kegagalan tidak memotong file
  menu yang sehat. Pola staging sama di `fetch_m` m-system/kontol.
- `setup.sh`: cron mati `limit_ip`/`limit_ip2` (hanya SHELL/PATH tanpa
  perintah) tidak dibuat lagi dan yang lama dihapus; unduh gotop
  memakai `curl -f`.
- `menu/backup`: arsip kini mencakup DB akun semua protokol, limit,
  SlowDNS (termasuk etc-slowdns-hc), kontrak domain
  ns-installer-domains, dan data portal (dulu restore kehilangan data
  akun); nama arsip memakai timestamp penuh, satu file email kanonis
  /root/email, kegagalan tak terduga tercatat GAGAL (trap ERR).
- `menu/restore`: memulihkan semua etc-* whitelist yang sama dengan
  daftar backup (dulu hanya passwd/xray/html/kyt), menolak entry
  symlink/di luar whitelist, membackup kondisi saat ini, konfirmasi,
  flock, restart + verifikasi service.
- `menu/prot`: baris fiktif NoobzVPN & SlowDNS client 88 dihapus;
  label port bersama kini akurat sebagai HAProxy Non-TLS/TLS
  (SSH/Xray WS/gRPC), ditambah Hysteria2 QUIC 443 (UDP).
- `menu/restart`: ikut me-restart slowdns-hc, slowdns-mux, vmip/vlip/
  trip, limit*, atd.
- Layar delws/delvless/deltr/delss/delssh/cekss/ceklim kini kembali ke
  menu setelah selesai.
- Variabel mati yang mencetak error dihapus (addss/trialss/kacuk).
- `media/limmit`: `chmod +x /usr/bin/*` dipersempit ke limit-ip saja;
  unit systemd `ProjectAfter` diperbaiki jadi `After=`.
- Password SSH/SlowDNS berisi spasi ditolak (menggeser field DB).
- `menu/lock`/`unlock`: menolak mengunci user sistem (UID < 1000);
  ketergantungan `lolcat` dibuang.
- `systemctl reload xray` (selalu gagal, unit tanpa ExecReload) diganti
  restart di addss/trialss/addtr.
- Validasi config Hysteria menerima userpass kosong (lock/hapus user
  terakhir dulu selalu gagal validasi).

### Penegak limit lengkap (tambahan 2026-12-13 sore)
- Limit IP Shadowsocks: `ssip` baru di media/limit-ip (pola vmip, marker
  `#!#`, DB shadowsocks) + service ssip dari media/limmit + menu restart.
  CLI addss/trialss/renewss kini menulis file limit IP (sebelumnya hanya
  portal). Limit kosong/non-numerik dilewati, akun tak ditemukan tidak
  dihapus.
- Limit IP Hysteria: `hyip` membaca journal hysteria-server 10 menit
  (baris client connected: id+addr), user lewat limit dihapus dari
  config.yaml + DB + file turunan (pola delhy, flock portal). Fail-safe:
  log tak terbaca/format beda = tidak menghapus apa pun. CLI
  addhy/trialhy/renewhy kini menulis file limit IP.
- Kuota Hysteria: trafficStats API ditambahkan ke template config +
  installer (127.0.0.1:10099, secret acak /etc/hysteria/.traffic-secret
  0600; config lama ditambahi bloknya saat instal ulang). Penegak
  `hyquota` mengakumulasi usage di /etc/limit/hysteria/<user> dan
  menghapus user lewat kuota /etc/hysteria/<user>. API mati/JSON rusak
  = tidak menghapus apa pun.
- Service ssip/hyip/hyquota dipasang media/limmit, masuk menu restart.
- Uji stub 16/16: lewat limit terhapus, di bawah limit utuh, limit
  kosong/log sampah/API mati/JSON rusak tidak error & tidak menghapus.

- Parser IP vmip/vlip/trip/ssip satu pola: semua IPv4 unik pada bagian
  baris log sebelum kata "accepted" dihitung (bukan hanya IPv4 pertama;
  toleran format log Xray dengan/tanpa kata "from" dan dengan/tanpa
  awalan tcp:); tidak ada IP = hitungan 0, bukan 1.

- Backup fail-safe: remote rclone `dr:` dicek sebelum arsip dibuat
  (belum dikonfigurasi/tidak terjangkau = berhenti dengan pesan jelas,
  bukan gagal diam-diam); kegagalan unggah menyimpan arsip terenkripsi
  lokal di /root; tautan gagal tidak lagi menggagalkan backup yang
  sudah terunggah; semua hasil tercatat di
  /var/log/ns-tunneling-backup.log + status terakhir di
  /var/lib/ns-tunneling/backup-status. Cron backup satu jalur saja
  (installer vs autobackup menu tidak lagi dobel).

- setup.sh menerima alias env NS Installer mode SlowDNS
  (SLOWDNS_VPS_HOST/SLOWDNS_SSH_DOMAIN/SLOWDNS_HC_DOMAIN/
  SLOWDNS_XRAY_DOMAIN, juga sebagai kunci /root/ns-installer-domains).
  Akar masalah slowdns inactive sesudah instal dari aplikasi: aplikasi
  v1.3.2 hanya mengirim host+hcDomain (2 baris) dan hcDomain profil
  bisa kosong walau auto-pointing sukses; perbaikan penuh butuh update
  aplikasi mengirim 4 nama.

- Hasil buat akun SSH/SlowDNS tidak lagi menampilkan NS Xray
  (seksi "SLOWDNS": NS 1FTunnel + NS HC saja), dan sebaliknya hasil
  buat akun Xray (VMess/VLESS/Trojan) hanya menampilkan NS Xray
  tanpa NS 1FTunnel/HC. Baris NS Xray juga dihapus dari notif
  Telegram addssh.

- Paket update untuk VPS terinstal: update-v59.sh + README-UPDATE-V59.md
  (backup file lama, pasang menu/limit/banner/portal, tanpa instal
  ulang/hapus akun/reboot). Payload kurang = berhenti di awal; backup
  unik anti-timpa + flock; semua kegagalan (termasuk helper
  update-admin) masuk daftar gagal; config Hysteria lama ditambal
  trafficStats + secret lalu hysteria-server di-restart; cron backup
  didedupe satu jalur; mode banner terpasang (html/plain/color)
  dipertahankan, tidak dipaksa HTML; portal dipasang lewat staging +
  chmod; service kunci tidak aktif = peringatan + exit non-zero
  (kecuali mode uji NS_UPDATE_ROOT).
- setup.sh input domain: jumlah baris stdin dihitung dulu (legacy
  2 baris = Host + NS HC, bukan NS tunnel), stdin hanya dibaca bila ada
  field kosong, regex hostname diperbaiki (\\. lama menolak semua
  domain valid), keempat domain divalidasi di semua jalur
  (env/kontrak/stdin/prompt) dan ketiga NS wajib berbeda, prompt yang
  inputnya tertutup gagal jelas (bukan loop), kontrak lama dibersihkan
  saat NS dilewati. Installer SlowDNS merged yang gagal tidak lagi
  dilaporkan sukses (PIPESTATUS dicek, instalasi berhenti). Daftar
  service akhir lengkap (slowdns-hc/mux, hysteria-server, limit*).
  config.json 0640 root:www-data dan DB akun 0640 root:www-data
  (0600 root tidak aman: portal www-data membaca DB langsung).
- install-banner.sh: cek root, backup banner lama wajib + unik,
  tulis atomik tmp+mv, restart dropbear/ssh gagal = exit non-zero.
- menu/autobackup: status memeriksa kedua jalur cron backup, Stop
  menghapus keduanya, email kanonis /root/email, ganti pengirim
  menulis /etc/msmtprc 0600. menu/restore-backup: config.json/DB
  0640 root:www-data, kegagalan per-file/service menentukan exit code.

- Cek akun kini lengkap seperti hasil buat akun: SSH/SlowDNS
  menampilkan seksi SlowDNS (NS 1FTunnel + NS HC + pubkey), ports,
  dan SSH link; akun Xray menampilkan NS Xray. Seksi SLOWDNS
  PARSER dihapus dari semua layar akun (duplikat NS 1FTunnel).

- Cek akun SSH/SlowDNS: limit IP/kuota dibaca dari file limit bila
  DB berisi 0 (registrasi ulang lama menulis 0 0); registrasi ulang
  kini memulihkan limit dari file, dan update-v59 menyinkronkan
  baris DB 0 dari file limit.

- PERBAIKAN KRITIS ledakan proses: clearlog (cron) memanggil menu,
  menu read EOF lalu memanggil dirinya berantai ribuan lapis sampai
  RAM habis + HAProxy mati. clearlog tidak lagi memanggil menu,
  menu keluar bila stdin bukan terminal/EOF, semua panggilan menu
  rekursif diganti exec (ganti proses, bukan menumpuk).

- Audit anti-ledakan-proses menyeluruh: semua submenu (m-*) +
  menu-backup guard stdin tty/EOF, panggilan submenu rekursif
  diganti exec, script cron clearlog/xp memakai flock, dan
  update-v59 membersihkan rantai proses menu/clearlog lama.

- Keluaran akun ramah salin-tempel: hasil buat/cek/trial akun
  (SSH, SlowDNS, VMess, VLESS, Trojan, Shadowsocks, Hysteria,
  daftar member) kini teks polos tanpa kotak garis box-drawing --
  judul kapital + garis ---, seksi [NAMA], "Label: nilai" tanpa
  padding, nilai panjang (pubkey/link/payload/UUID) utuh di baris
  sendiri tidak terpotong wrap. Ditempel ke WhatsApp/catatan tetap
  rapi di font proporsional. Helper acct_* di ui-theme (+ fallback
  di tiap script); menu utama/submenu tetap gaya terminal kotak.
  Isi tetap lengkap per protokol (SSH/SlowDNS: NS 1FTunnel+HC;
  Xray: NS Xray; ports; link; masa aktif).

### Belum diperbaiki (perlu keputusan/uji VPS)
- Remote rclone `dr:` + SMTP tetap harus dikonfigurasi pemilik VPS
  (rclone config / menu Autobackup); sekarang kegagalannya tercatat
  jelas di log, tidak lagi diam-diam.
- Loop service limit-IP/quota membuang log xray tiap jalan; aritmetika
  script limit rapuh bila nilai kosong.
- Fungsi mati setup.sh (ins_Fail2ban/is_root/restart_enable) dibiarkan.

### Uji
- `bash -n` semua script menu/setup/helper; `py_compile` app.py dkk.
- Render menu utama lebar 78 & 54 (stub systemctl/curl/tput): tidak ada
  baris meluber. Submenu SSH/VLESS dirender.
- Helper lock/unlock/kill/passwd/services/locked-list diuji dengan DB
  contoh + stub (sukses, user tidak ditemukan, input kosong).
- Script CLI baru diuji jalur kosong/sukses/tidak ditemukan.
- Web portal dijalankan lokal: login admin, dashboard, tombol baru
  tampil, aksi tanpa login ditolak, CSRF salah 403, password invalid
  ditolak; lock/unlock lewat helper terverifikasi.
- Uji stub audit setup/update/backup: input domain setup (legacy
  2 baris/4 baris/env lengkap/NS duplikat/hostname invalid),
  update-v59.sh mode NS_UPDATE_ROOT dua kali (tambal trafficStats,
  dedupe cron, mode banner plain dipertahankan, backup unik),
  restore arsip contoh mode NS_RESTORE_ROOT (etc-* + kontrak pulih,
  symlink ditolak), install-banner mode uji.
- Belum diuji di VPS sungguhan.
