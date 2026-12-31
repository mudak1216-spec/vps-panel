# Perbaikan Web & Tampilan — NS TUNNELING VIP

## Masalah yang diperbaiki
Domain menampilkan halaman default **"Welcome to nginx!"** dan portal akun tidak
menjadi halaman utama. Penyebabnya: tidak ada halaman `index.html` khusus yang
dipasang di `/var/www/html`, jadi nginx menampilkan halaman bawaan; dan bila
layanan portal (`ns-tunneling-portal`) sedang berhenti, pengunjung menerima
error 502 tanpa halaman pengganti.

## Yang berubah di paket ini
1. **Halaman sambutan baru** `web-portal/index.html` — tampilan mewah dark + gold
   "NS TUNNELING VIP", dipasang otomatis ke `/var/www/html/index.html` oleh
   `setup.sh` (fungsi `install_web_portal`), dan file default
   `index.nginx-debian.html` dihapus.
2. **Fallback nginx** (`media/xray.conf`) — bila portal di `127.0.0.1:8188`
   tidak merespons (502/503/504), nginx kini menampilkan halaman VIP di atas,
   bukan halaman error/default.
3. **Portal didesain ulang** (`web-portal/app.py`) — tema emas premium:
   aksen gold-gradient berkilau, panel kaca gelap, lencana VIP, tipografi serif.
   Semua fungsi (login, buat akun SSH/OpenVPN, ganti kredensial admin) sama.
4. **Banner diseragamkan menjadi "NS TUNNELING VIP"** — banner pembuka
   `setup.sh`, banner SSH `media/issue.net`, dan header menu Web Portal.
   Menu utama memang sudah bertuliskan NS TUNNELING VIP.
5. **Cek kesehatan portal** — setelah instalasi, `setup.sh` memverifikasi
   portal menjawab di `127.0.0.1:8188` dan memberi tahu bila belum aktif.

## Cara memperbaiki VPS yang SUDAH terpasang (tanpa install ulang)
Jalankan sebagai root di VPS:

```bash
cd /root
unzip -o Paket_ZIP_NS_TUNNELING_VIP_fix.zip
cd vip

# 1) Portal versi baru + halaman sambutan
cp -f web-portal/app.py /usr/local/lib/ns-tunneling-portal/app.py
mkdir -p /var/www/html
cp -f web-portal/index.html /var/www/html/index.html
rm -f /var/www/html/index.nginx-debian.html

# 2) Konfigurasi nginx versi baru (domain diganti otomatis dari /etc/xray/domain)
cp -f media/xray.conf /etc/nginx/conf.d/xray.conf
sed -i "s/xxx/$(cat /etc/xray/domain)/g" /etc/nginx/conf.d/xray.conf
nginx -t

# 3) Banner SSH baru (opsional)
cp -f media/issue.net /etc/issue.net

# 4) Nyalakan ulang layanan
systemctl restart ns-tunneling-portal
systemctl restart nginx haproxy
systemctl status ns-tunneling-portal --no-pager
```

Lalu buka `https://DOMAIN-KAMU/` — halaman login portal NS TUNNELING VIP harus
muncul. Kredensial admin ada di menu **22) WEB AKUN PORTAL** atau file
`/etc/ns-tunneling/portal-credentials.txt`.

## Bila masih gagal
```bash
journalctl -u ns-tunneling-portal -n 30 --no-pager   # log portal
curl -sv http://127.0.0.1:8188/                      # portal langsung
curl -sk https://127.0.0.1:1010/ -H "Host: DOMAIN"   # nginx di belakang haproxy
```

## Pembaruan v2 — Semua menu terminal ikut dirombak (23 Nov 2026)
- Seluruh 64 file di folder `menu/` diseragamkan ke tema emas VIP: bingkai dan
  judul berwarna emas, bilah judul menu (mis. SSH MENU) kini latar emas dengan
  teks hitam, nomor pilihan dalam kurung emas. Warna hijau/merah tetap dipakai
  hanya untuk status sukses/gagal agar maknanya tidak berubah.
- 55 file berubah, 412 kode warna disesuaikan; semua lolos cek sintaks bash.
- Cara pasang cepat di VPS yang sudah berjalan (menu saja, tanpa install ulang):

```bash
cd /root
wget -O menu-vip.tar.gz "LINK_DOWNLOAD_MENU"   # link diberikan terpisah, berbatas waktu
tar -xzf menu-vip.tar.gz -C /usr/local/sbin
chmod +x /usr/local/sbin/*
menu
```

## Update v3 — Semua menu gaya "Ultimate Panel" (23 Nov 2026)

Atas persetujuan pengguna, seluruh tampilan menu dirombak mengikuti gaya panel
referensi: bingkai ganda emas, judul ✦ ... ✦ di tengah, label emas dengan nilai
putih/biru muda, status layanan ● ON hijau / OFF merah, nomor menu emas, dan
prompt hijau.

- Menu utama ditulis ulang penuh: info OS, CPU/RAM + RAM bar, uptime, IP,
  domain, NS DNS, Web UI, waktu, hitungan akun, status semua layanan, dan
  daftar menu dua kolom (satu kolom di layar sempit).
- Semua submenu daftar (SSH, VMess, VLess, Trojan, SS, System, Backup)
  dibingkai ulang dengan pola yang sama.
- 68 banner judul di script formulir (buat/trial/hapus/perpanjang akun, cek,
  monitor bandwidth, info port, dll.) diganti bingkai ✦ ... ✦, dan 200+ garis
  pemisah lama diseragamkan menjadi garis ganda ═.
- Layar Web Panel (menu 22) ditulis ulang sebagai panel berbingkai berisi
  status web, URL HTTPS/HTTP, dan kredensial admin.
- Semua 64 file lolos pemeriksaan sintaks bash. Logika, perintah, dan alur
  setiap script tidak diubah — hanya lapisan tampilan.

## Update v4 — Menu Web mengikuti pola script V16 (23 Nov 2026)

Menu 22 (Web Panel) ditulis ulang mengikuti menu web script V16.9 yang
dikirim pengguna (web_panel_menu): layar kini berupa menu berfungsi penuh —
Status Web, URL HTTPS/HTTP, Username, Password, lalu [1] Ubah Username &
Password Web, [2] Restart Service Web Panel, [0] Kembali — dan berputar
sampai pengguna memilih 0.

Perbedaan yang disengaja demi keamanan: script V16 menyimpan password web
apa adanya di file env, sedangkan paket ini tetap memakai hash PBKDF2 di
/etc/ns-tunneling/portal.json. Opsi [1] di terminal (root) menulis username,
salt + hash baru, dan session_secret baru ke portal.json, menyelaraskan
/etc/ns-tunneling/portal-credentials.txt, lalu me-restart layanan portal —
hasil akhirnya sama seperti V16 (termasuk semua sesi lama gugur), tanpa
menurunkan keamanan penyimpanan. Aturan username/password mengikuti
validator yang sama dengan helper web (username 2–32 karakter huruf kecil;
password 12–64 karakter). Alur ini sudah diuji ujung-ke-ujung di mesin uji:
hash hasil perubahan terverifikasi cocok dengan password baru.

## Update v5 — Dropbear Enhanced v2019.78 (23 Nov 2026)

Menjawab pertanyaan pengguna soal dukungan "Enhanced": paket ini sebelumnya
belum mendukungnya (Dropbear paket distro). Mengikuti pola script V16,
ins_dropbear() di setup.sh kini meng-compile Dropbear v2019.78 dari source
resminya (matt.ucc.asn.au) dengan dukungan Enhanced & Legacy KEX, berjalan
di port 143 & 109 dengan window 65536 dan banner /etc/issue.net, dikelola
unit systemd dropbear.service plus wrapper /etc/init.d/dropbear agar semua
perintah restart lama di menu tetap bekerja. Bila unduhan/build gagal,
otomatis fallback ke Dropbear paket distro. Fungsi "Fix Dropbear" di menu
System tidak lagi purge/install ulang paket distro (itu akan menghapus
build Enhanced); kini ia memulihkan konfigurasi + host key lalu restart.
Untuk VPS yang sudah terpasang tanpa install ulang, tersedia script
mandiri install-dropbear-enhanced.sh di paket ini. Catatan: v2019.78
adalah versi lama — itulah syarat dukungan Enhanced, sama seperti V16.

## Update v6 — Bridge SSH WS "Enhanced + OneRing" (23 Nov 2026)

Atas permintaan pengguna, seluruh jalur layanan dicek dan dukungan OneRing
ditambahkan mengikuti bridge script V16 (gtn-sshws-bridge):

- File baru media/ns-onering-bridge (Python asyncio) + media/ns-onering.service:
  bridge SSH WS di 127.0.0.1:10016 -> Dropbear 109, fallback OpenSSH 22.
  Perilaku OneRing-nya: (1) request HTTP biasa sebelum upgrade dijawab
  200 OK keep-alive sambil menunggu upgrade sungguhan; (2) upgrade diterima
  dengan atau tanpa Sec-WebSocket-Key; (3) blok header payload sesudah 101
  dibuang sebelum data diteruskan ke SSH; (4) mode frame WebSocket asli
  (frame ter-masking dibuka, balasan dibungkus frame) dan passthrough SSH
  mentah. Keempat perilaku ini lulus uji protokol lokal terhadap backend
  SSH tiruan.
- nginx (media/xray.conf): location / (jalur SSH WS) kini ke :10016.
  Binary ePro (ws) tetap berjalan hanya untuk jalur OpenVPN (:10012).
- setup.sh: fungsi baru ins_onering() dipanggil setelah ins_epro().
- Menu utama: indikator WS kini menyala bila layanan ws ATAU ns-onering aktif.
- Protokol Xray (VMess/VLess/Trojan/SS, WS & gRPC) tidak diubah: aplikasi
  Xray memakai WebSocket standar dan memang tidak memakai payload OneRing;
  OneRing adalah teknik payload untuk SSH. Jalur langsung SSH mentah via
  HAProxy ke Dropbear juga tidak berubah.
- Untuk VPS yang sudah berjalan: install-onering.sh (mandiri, membuat
  cadangan konfigurasi nginx sebelum mengubahnya).

## Audit menyeluruh (23 Nov 2026 malam)

Atas permintaan pengguna, seluruh paket dicek ulang:
- Sintaks: setup.sh, 64 file menu, 2 script mandiri — semua lolos bash -n;
  app.py, update-admin, dan bridge OneRing lolos py_compile.
- Referensi silang: semua perintah yang dipanggil cabang menu terpetakan ke
  file menu, fungsi internal file itu sendiri, atau binary yang dipasang
  setup.sh (mis. gotop). Semua target fetch_file/fetch_m ada di paket.
  Semua fungsi yang dipanggil alur utama setup.sh terdefinisi.
- Konsistensi port: Dropbear 109/143 <-> backend HAProxy 109 <-> target
  bridge 109; nginx -> Xray 10001-10004; bridge OneRing 10016 konsisten di
  xray.conf, unit systemd, dan script tambalan.
- Temuan yang diperbaiki saat audit: sisa kode \E[0M di satu judul bingkai
  (m-vmess), 108 garis pemisah campuran karakter yang diseragamkan (hanya
  baris tampilan; diverifikasi tidak ada baris isi yang berubah), dan baris
  info port di menu Info Port yang kini menyebut backend OneRing 10016.
- Bukan bug: config.json Xray memakai penanda akun (#vless, ###, dst.) di
  dalam array clients — itu konvensi yang dipakai script pengelola akun dan
  sama persis dengan paket asli; Xray tetap berjalan (terbukti layanan XRAY
  ON di VPS pengguna).
- Catatan pakai: menu UPDATE MENU menyalin lebih dulu dari folder paket di
  /root/vip — pastikan folder itu berisi paket versi terbaru ini, kalau
  tidak, menu lama yang akan terpasang kembali.

## Update v7 — AKAR MASALAH "Welcome to nginx!" ditemukan (23 Nov 2026)

Diagnosis tuntas dari bukti di VPS pengguna (install baru 23 Nov 2026):
portal ns-tunneling-portal AKTIF dan menjawab benar di 127.0.0.1:8188,
/var/www/html/index.html adalah halaman portal baru (6.290 byte, cocok
dengan paket), tetapi curl HTTPS dari VPS sendiri ke domain mengembalikan
halaman "Welcome to nginx!".

Penyebabnya routing HAProxy di media/haproxy.cfg & haproxy-1.8.cfg:
aturan lama mengirim SEMUA koneksi ber-ALPN h2 ke backend gRPC
(nginx :1013). Browser modern dan curl selalu menawarkan HTTP/2, jadi
permintaan web biasa ikut terkirim ke server gRPC; untuk path "/" server
itu menyajikan halaman bawaan nginx dari root default. Klien HTTP/1.1
(mis. aplikasi WS) tidak terdampak — itu sebabnya portal terlihat benar
dari pemeriksa tanpa HTTP/2 tetapi selalu salah di browser pengguna.

Perbaikan: backend gRPC kini hanya untuk koneksi h2 yang path-nya memang
gRPC (ACL baru is_grpc_path: /vless-grpc /vmess-grpc /trojan-grpc /ss-grpc);
trafik h2 lain jatuh ke nginx_ws_handler (portal/WS) sebagaimana mestinya.
Untuk VPS yang sudah berjalan tersedia fix-h2-routing.sh (membuat cadangan,
memvalidasi dengan haproxy -c sebelum restart, memulihkan otomatis bila
tidak valid, lalu verifikasi curl --http2).

## Update v8 — Perbaikan HTTP/2 tahap 2 (23 Nov 2026)

Perbaikan tahap pertama (v7) belum cukup: verifikasi curl --http2 dari VPS
tetap kosong. Sebabnya HAProxy pada frontend itu meneruskan aliran data
apa adanya (bukan menerjemahkan protokol), sehingga koneksi HTTP/2 harus
mendarat di nginx yang mampu HTTP/2 — server :1010 hanya mampu HTTP/1.1.

Tahap 2: server nginx :1010 kini mendengarkan HTTP/1.1 + HTTP/2 sekaligus
dan mengambil alih keempat lokasi gRPC (ditempatkan sebelum lokasi WS agar
menang pemilihan), dan HAProxy mengirim semua koneksi HTTP/2 ke handler
itu. Blok :1013 lama dibiarkan sebagai cadangan tak terpakai. Untuk VPS
yang sudah berjalan: fix-h2-routing2.sh (cadangan ganda, validasi
haproxy -c + nginx -t, pulihkan otomatis bila gagal, verifikasi HTTP/2
dan HTTP/1.1 di akhir).

## Update v9 — PAKET FINAL (23 Nov 2026)

Pengguna mengonfirmasi dari Chrome di HP-nya: portal login NS TUNNELING VIP
tampil penuh (tema dark-and-gold) di free.sidikstore.us.ci. Paket ZIP final
ini memuat SELURUH perbaikan v1–v8: portal + halaman sambutan, menu gaya
Ultimate Panel, menu web pola V16 (kredensial tetap hash PBKDF2), Dropbear
Enhanced, bridge OneRing, dan perbaikan routing HTTP/2. setup.sh memasang
haproxy.cfg dan xray.conf dari media lokal paket, jadi install baru dari
ZIP ini langsung membawa semua perbaikan.

## Update v10 — Dashboard & Pengaturan Admin dipisah (23 Nov 2026)

Atas permintaan pengguna, halaman setelah login tidak lagi satu halaman
panjang: formulir Buat Akun dan Pengaturan Admin kini dua halaman terpisah
dengan bilah navigasi (BUAT AKUN | PENGATURAN ADMIN | Keluar). Halaman
pengaturan beralamat /account/pengaturan, hanya bisa dibuka dengan sesi
login aktif, dan perubahan kredensial tetap wajib kata sandi saat ini
serta mengakhiri semua sesi. Galat pada formulir pengaturan kini tampil
kembali di halaman pengaturan (sebelumnya di dashboard). Logika auth,
sesi, CSRF, dan helper tidak berubah. Teruji ujung-ke-ujung secara lokal:
login, pemisahan kedua halaman, penjagaan sesi, dan render galat.

## Update v11 — Portal multi-protokol + password bebas + tombol salin (23 Nov 2026)

Permintaan pengguna: portal jangan hanya bisa membuat akun SSH.
- Formulir buat akun kini punya pemilih jenis akun: SSH + OpenVPN, VLess,
  VMess, Trojan. Helper ns-tunneling-create-user diperluas membuat akun
  Xray persis seperti menu terminal (penanda config.json yang sama, UUID,
  berkas .db dan limit yang sama, validasi JSON + cadangan sebelum restart
  xray, rollback bila gagal) sehingga akun dari web dan dari menu saling
  terbaca. Hasil pembuatan menampilkan UUID dan link config (TLS, NTLS,
  gRPC) untuk VLess/VMess/Trojan.
- Hasil akun kini punya kotak teks siap salin + tombol "Salin semua"
  berisi seluruh detail akun (untuk SSH termasuk host dan port).
- Password akun SSH bebas (1-64 karakter aman, tidak lagi wajib 12) dan
  password admin portal bebas (maks. 128 karakter, tanpa aturan minimal)
  di app.py, helper update-admin, dan menu 22 agar konsisten. Password
  SSH tetap tanpa spasi demi format berkas database skrip.
Teruji lokal: helper membuat ketiga akun Xray pada contoh config.json
(termasuk penolakan duplikat dan DB/limit), render hasil akun, dan alur
formulir app.py termasuk validasi baru.

## v12 — Panel ala V16.9 (Control Center + manajemen akun)
Mengikuti contoh panel V16.9 yang dikirim pengguna (upcloud.nsidik99.us.ci):
- Dashboard kini "Control Center": kartu info domain/IP, tombol Backup (.tar.gz) dan Refresh, kartu Spesifikasi & RAM (core, RAM terpakai, uptime), Total Akun Terdaftar, dan Status Layanan (Xray, Nginx, HAProxy, Dropbear, SSH-WS, Portal).
- Daftar Akun Aktif di dashboard: tab filter ALL/VLESS/VMESS/TROJAN/SSH (server-side, ?proto=), tiap akun menampilkan pemakaian/limit kuota, batas IP, tanggal kedaluwarsa + sisa hari, dan tombol aksi: Link/YAML, +Hari (perpanjang), Reset Kuota, Hapus.
- Helper ns-tunneling-create-user diperluas (tanpa ubah sudoers): aksi list, info, links, renew, delete, reset-quota, backup — semua beroperasi pada database yang sama dengan menu terminal (/etc/ssh/.ssh.db, /etc/{vless,vmess,trojan}/.*.db, /etc/xray/config.json, /etc/limit/<proto>/<user> untuk pemakaian).
- Perpanjang memperbarui marker config.json DAN baris database; hapus memakai pola range-delete yang sama dengan menu del* + restart xray tervalidasi JSON.
- CSP ditambah script-src 'unsafe-inline' agar tombol Salin dan dialog konfirmasi berfungsi.
- Login tetap khusus admin pemilik VPS (satu kredensial admin, hash PBKDF2).
- Teruji integrasi lokal penuh (27 PASS substantif): login, dashboard, buat VLess & SSH dari web, filter, links+YAML, renew, reset kuota, backup gzip, hapus SSH & VLess, halaman pengaturan.

## v13 — Fix Enhanced/OneRing 501
- Gejala (screenshot DarkTunnel pengguna): payload Enhanced (PATCH, URI absolut tanpa path, via proxy bug-host port 80) dijawab "HTTP/1.1 501 Not Implemented" lalu timeout.
- Akar masalah: URI tanpa path dinormalisasi nginx menjadi "/" dan masuk `location = /` milik portal; aplikasi portal (Python) tidak mengenal metode PATCH sehingga menjawab 501. Bukan dari Dropbear/bridge.
- Perbaikan nginx (media/xray.conf): `location = /` kini mengalihkan request ber-header Upgrade: websocket ke lokasi baru `= /__ssh_ws` (bridge 10016); lokasi SSH-WS diberi proxy_request_buffering off + timeout panjang agar payload Content-Length besar langsung diteruskan.
- Bridge OneRing diperbaiki: pada mode mentah (tanpa Sec-WebSocket-Key) banner SSH kini langsung dipompa ke klien setelah 101 — versi lama menunggu data klien dulu sehingga berpotensi timeout. Uji lokal 7/7 lulus (PATCH tunggal, PATCH ganda, GET upgrade klasik).
- HAProxy: ACL `HTTP` yang dirujuk frontend tidak terdefinisi di berkas paket; kini didefinisikan (payload(0,7) -m beg, termasuk PATCH) di kedua varian config agar install baru lolos validasi.
- Untuk VPS berjalan tersedia fix-enhanced.sh (cadangan + nginx -t + verifikasi payload lokal port 80 + rollback otomatis).

### v13.1 — 413 dari nginx (diagnosis per hop)
- fix-enhanced2.sh di VPS menunjukkan: Uji A bridge langsung OK (101 + banner), Uji B/C dijawab nginx "413 Request Entity Too Large". HAProxy dan bridge sehat; yang menolak adalah nginx karena payload Enhanced memasang Content-Length palsu 99999999 (~95MB) melebihi client_max_body_size 10M di server block.
- Probe v1 yang kosong kemungkinan balapan restart (backend HAProxy sesaat belum siap) — v2 dengan jeda 3 detik menampilkan jawaban sebenarnya.
- Perbaikan: client_max_body_size 0 khusus di lokasi = /__ssh_ws dan lokasi / pada media/xray.conf; portal tetap dibatasi 10M. fix-enhanced3.sh memasangnya + uji B/C.

### v13.2 — Pengalihan pola 418 + batas body level server
- v3 (client_max_body_size 0 hanya di lokasi WS) masih menghasilkan 413 pada probe ber-Content-Length besar: request rupanya tetap diproses dalam konteks lokasi portal (batas 10M warisan server) sebelum/tepat di titik pemeriksaan body.
- v4: pengalihan di location = / diganti pola resmi nginx `if (...) { return 418; }` + `error_page 418 = @ssh_ws;` (lokasi bernama, menggantikan /__ssh_ws), dan client_max_body_size server 1010 menjadi 0 dengan batas 10M ditegaskan lokal di lokasi portal (= / dan ^~ /account/).
- fix-enhanced4.sh menjalankan matriks probe memakai domain asli VPS: absolut tanpa CL, absolut CL besar, origin-form CL besar, jalur HAProxy 80, plus cek portal GET / tetap hidup.

## v14 — Banner SSH baru + Enhanced terkonfirmasi live
- Pengguna mengonfirmasi Enhanced CONNECTED dari dua HP (24 Nov 00:10-00:15 WIB): respons 101, banner SSH-2.0-dropbear_2019.78, Auth complete — untuk payload PATCH+PATCH (proxy Zoom) maupun PATCH+UPDATE (proxy Naver). Perbaikan v13/v13.2 tuntas di VPS.
- Banner /etc/issue.net didesain ulang atas permintaan pengguna (lebih mewah/berkelas): lebar dipadatkan 66 -> 56 kolom agar tidak patah di layar HP, bingkai ganda penuh dengan pemisah tengah, judul dan subjudul berjarak huruf (letter-spaced) dengan ornamen ✦, aturan tampil sebagai daftar berikon ✦, penutup di luar bingkai. Dipakai Dropbear (-b) dan sshd (Banner) dari berkas yang sama.

## v15 — Banner mengikuti contoh pengguna (sempit, anti-patah)
- Banner v14 (56 kolom) ternyata tampil berantakan di log DarkTunnel: tampilan log aplikasi sempit dan font-nya proporsional, sehingga bingkai lebar patah dan bertumpuk (terlihat di screenshot pengguna 00:18).
- Pengguna memberi contoh banner bergaya HTML (bingkai emas #D4AF37, teks putih/cyan, lebar ±38 kolom, daftar fitur ✦, SERVER RULES, peringatan merah). Karena /etc/issue.net adalah teks murni, versi yang dipasang mengikuti tata letak contoh persis tetapi teks murni selebar 40 kolom agar tidak patah di DarkTunnel.
- Versi HTML persis contoh (dengan tag <b>/<font>) disediakan terpisah sebagai banner-html.txt untuk aplikasi/panel yang memang merender HTML; menempel HTML ke issue.net akan menampilkan tag mentah di DarkTunnel.

## v16 — Banner tanpa dinding samping (maks 28 kolom)
- Pelajaran dari dua screenshot: log DarkTunnel hanya muat ±30 karakter per baris (font besar), jadi bingkai ber-dinding samping selebar apa pun (56 lalu 40) tetap patah dan bertumpuk.
- Banner v16: tanpa ║ sama sekali — judul di tengah, garis ═/─ pendek sebagai pemisah, semua baris maks 28 karakter sehingga tidak ada yang terpotong/patah di aplikasi tunnel mana pun. Isi mengikuti contoh pengguna (fitur ✦, SERVER RULES, peringatan ban, ucapan terima kasih).

## v17 — UDP gateway diperiksa + Pengaturan Admin web dihapus
- Gejala "HTTP Ping Unknown Host" + "Unable to detect udp connection" di DarkTunnel: DNS dan ping di dalam tunnel berjalan lewat UDP, sedangkan gateway UDP server (udp-mini 7100/7200/7300, terpasang oleh setup.sh fungsi udp_mini) tampaknya tidak aktif di VPS. fix-udp.sh memeriksa status ketiga service, menghidupkannya, dan menguji port 7300 dengan query DNS sungguhan lewat protokol udpgw; bila service gagal, log jurnal ditampilkan untuk diagnosis lanjut.
- Portal: halaman Pengaturan Admin dihapus atas permintaan pengguna (navigasi tinggal BUAT AKUN + Keluar; rute /account/pengaturan, aksi update-auth, dan method update_admin_credentials dibuang). Ganti username/password admin tetap bisa lewat menu terminal 22. Dashboard kini juga menampilkan pill status "UDP Gateway" (dari service udp-mini-3).

## v18 — Gateway UDP diganti ns-udpgw (Python)
- Diagnosis berlapis (fix-udp s.d. fix-udp5) membuktikan binary udp-mini bawaan (BadVPN udpgw 1.999.128 build khusus) rusak sebagai gateway: service active & listen, UDP langsung dari VPS sehat, resolv.conf normal (nameserver UpCloud), tetapi gateway tidak meneruskan paket APA PUN — 13 varian bingkai protokol timeout, server echo lokal tidak menerima satu paket pun, tidak pernah membuka socket UDP keluar. Satu-satunya respons: ERROR "missing header" saat frame kedua tanpa header, yang membuktikan format standar BadVPN memang yang dipakai aplikasi.
- Pengganti: media/ns-udpgw, gateway UDP protokol BadVPN udpgw ditulis dengan Python (thread per klien, link UDP per tujuan, IPv4/IPv6). Teruji di mesin Muse: uji DNS lewat gateway yang selalu timeout melawan udp-mini langsung BERHASIL melawan ns-udpgw.
- install-udpgw-python.sh (untuk VPS berjalan): memasang ns-udpgw, mencadangkan unit udp-mini-*.service, mengarahkan ExecStart ketiga service ke ns-udpgw sesuai port masing-masing (nama service tidak berubah agar status menu/portal tetap benar), menguji DNS di 7100/7200/7300, rollback otomatis bila gagal.
- setup.sh (fungsi udp_mini) kini juga mengarahkan ExecStart ke ns-udpgw untuk install baru.
- TERKONFIRMASI LIVE 24 Nov 00:43 WIB: install-udpgw-python.sh berjalan di VPS pengguna; ketiga service active dan uji DNS di port 7100/7200/7300 semuanya "OK - jawaban DNS diterima". Unit lama tercadangkan di /root/udp-mini-units-backup-20261124-004343.

## v19 — DNS forwarder lokal ns-dnsfwd (port 53)
- Temuan fix-udp6 di VPS: seluruh UDP port 53 eksternal di-REDIRECT ke dnstt (SlowDNS, :5300) dan tidak ada resolver lokal (stub systemd-resolved mati, 127.0.0.1:53 kosong) — DNS yang diarahkan aplikasi tunnel ke server sendiri (127.0.0.1 / IP publik) selalu mati; ini sisa penyebab "HTTP Ping Unknown Host" setelah gateway UDP beres (baris "Unable to detect udp connection" sudah hilang dari log DarkTunnel pengguna).
- Solusi: media/ns-dnsfwd, forwarder DNS Python (UDP+TCP) yang listen HANYA di 127.0.0.1:53 dan IP publik VPS:53 (bind spesifik, bukan 0.0.0.0) lalu meneruskan query mentah ke 8.8.8.8/1.1.1.1. Redirect SlowDNS tidak disentuh; paket eksternal ke :53 tetap masuk dnstt lewat PREROUTING, sedangkan paket lokal menuju bind ini sampai langsung.
- install-dnsfwd.sh memasang + membuat service ns-dnsfwd (IP publik dideteksi otomatis), menguji jawab DNS ke 127.0.0.1 dan IP publik, dan memverifikasi dnstt:5300 tetap listen. setup.sh mendapat fungsi dns_fwd() yang dipanggil setelah udp_mini untuk install baru.

## v20 — Pemisah DNS port 53 (SlowDNS vs DNS biasa)
- ns-dnsfwd v19 terpasang sempurna di VPS (active, menjawab di 127.0.0.1:53 dan IP publik:53, dnstt aman) tetapi "HTTP Ping Unknown Host" di DarkTunnel TIDAK berubah. Sebabnya: uji v19 dilakukan dari dalam server (paket lokal tidak melewati NAT PREROUTING), sedangkan query DNS dari HP tiba dari internet dan lebih dulu kena REDIRECT ke dnstt — tidak pernah mencapai forwarder.
- v20: media/ns-dns53-apply memasang 3 aturan DNAT di puncak PREROUTING (idempotent, urutan terkendali): query UDP :53 yang payload-nya mengandung "ns-free" -> 127.0.0.1:5300 (dnstt), mengandung "nsidik99" -> 5300, sisanya (DNS biasa) -> 127.0.0.1:5353. ns-dnsfwd diperbarui mendukung bind "IP:PORT" dan kini juga listen 127.0.0.1:5353. Service oneshot ns-dns53-split (After=slowdns.service) memasang ulang aturan tiap boot; rantai PREROUTING dicadangkan ke /root sebelum perubahan.
- install-dns53-split.sh menerapkannya di VPS berjalan + uji lokal; setup.sh (dns_fwd) ikut diperbarui untuk install baru.

## v21 — DNS-over-TCP dijawab lokal (AKAR MASALAH "HTTP Ping Unknown Host" — TUNTAS)
- Bukti penentu (rekaman tcpdump di ens3, 24 Nov 01:22 WIB): begitu DarkTunnel terhubung, VPS membanjiri SYN TCP ke 1.1.1.1:53 dan 1.0.0.1:53 (DNS Primary/Secondary di Settings aplikasi) tanpa satu pun balasan. Jadi DarkTunnel menerjemahkan DNS lewat DNS-over-TCP di dalam tunnel (kanal direct-tcpip Dropbear), BUKAN lewat gateway UDP — itu sebabnya aliran di 7300 tidak pernah berisi DNS dan perbaikan UDP/DNS publik tidak mengubah ping. Egress TCP/53 VPS ini tidak pernah dijawab upstream.
- Settings DarkTunnel pengguna: Custom DNS ON (1.1.1.1 / 1.0.0.1); HTTP Ping = HTTPS ke https://help.line.me tiap 5000ms. "Unknown Host" = gagal resolve help.line.me. Dampaknya nyata: YouTube/browser ikut tidak bisa dibuka.
- Perbaikan: media/ns-dns53-apply menambah aturan OUTPUT `-p tcp --dport 53 ! -d 127.0.0.1 -j REDIRECT --to-ports 53` sehingga koneksi DNS-over-TCP dari server dialihkan ke ns-dnsfwd 127.0.0.1:53 yang meneruskan via UDP. Service ns-dns53-split memasangnya lagi tiap boot; install baru tercakup karena dns_fwd() di setup.sh mengambil media/ns-dns53-apply yang sama. install-dns-tcp.sh menerapkannya di VPS berjalan.
- TERKONFIRMASI LIVE 24 Nov 01:24 WIB: DarkTunnel menampilkan "HTTP Ping 200 OK" beruntun (2293ms lalu 280-444ms) — pertama kalinya sepanjang saga. Rangkaian lengkap kini tuntas: Enhanced (v13), gateway UDP ns-udpgw (v18), DNS publik terpisah dari SlowDNS (v20), DNS-over-TCP lokal (v21).
- Catatan sisa: gateway di VPS saat ini masih versi DEBUG (install-udpgw-debug.sh) yang fungsional identik + pencatatan; pulihkan produksi dengan install-udpgw-python.sh.

## v22 — Perbaikan unit gateway pasca-debug
- Insiden 24 Nov 01:26 WIB: pemulihan produksi via install-udpgw-python.sh gagal sebagian — deteksi port-nya mencari pola "127.0.0.1:<port>" di unit lama, sedangkan unit debug tidak memuat pola itu, sehingga ketiga unit terpasang tanpa port (sama-sama default 7300): unit 1 merebut 7300, unit 2/3 gagal bind, rollback ikut tersandung. Ping DarkTunnel TIDAK terdampak (jalur DNS-over-TCP memakai ns-dnsfwd).
- Perbaikan: install-udpgw-python.sh kini memetakan port secara eksplisit per nomor unit (7100/7200/7300). Script fix-udpgw-units.sh merapikan VPS yang sudah terlanjur: stop semua, bunuh proses tersisa, tulis ketiga unit secara eksplisit ke ns-udpgw produksi, uji DNS di ketiga port.

## v23 — Full script final (konsolidasi)
- Atas permintaan pengguna, paket dibersihkan menjadi full script final: semua perbaikan v1-v22 sudah menyatu di setup.sh/media/web-portal (bukan tambalan terpisah). udp_mini() di setup.sh kini memetakan port gateway secara eksplisit (7100/7200/7300) menggantikan deteksi grep yang rapuh (pelajaran v22).
- ZIP final hanya memuat paket produksi + installer mandiri yang masih relevan (install-udpgw-python, install-dnsfwd, install-dns53-split, install-dns-tcp, fix-udpgw-units, install-dropbear-enhanced, install-onering). Script diagnosis sekali pakai (fix-udp*, fix-enhanced*, fix-h2-routing*, gateway debug) dikeluarkan dari ZIP; file-nya tetap tersimpan di pohon kerja.
- Semua file shell lolos bash -n; app.py, ns-udpgw, ns-dnsfwd, ns-onering-bridge lolos py_compile.

## v24 — Trial kedaluwarsa hilang dari daftar + IP/kuota bebas
- Akar masalah trial: (1) di menu trial/trialws/trialvless, perintah `read -p " Menit : " pup` hanya teks hiasan di dalam kotak — menit tidak pernah dibaca, jadi `$pup` kosong dan job `at` tidak valid; (2) perintah `tunnel` yang dipanggil job `at` itu tidak ada di paket, jadi penghapusan trial selalu gagal; (3) paket `at`/daemon `atd` tidak pernah dipasang; (4) daftar web tidak pernah menyaring akun kedaluwarsa (sweeper `xp` hanya jalan 00:02 tiap hari, dan tanggal tersimpan selalu besok sehingga trial menit tidak terdeteksi kedaluwarsa dari tanggal saja).
- Perbaikan: ketiga script trial kini benar-benar membaca menit (kosong = 60 menit) dan mencatat `proto user epoch` ke /etc/ns-tunneling/trial-expire; helper portal `list` kini otomatis menghapus + menyembunyikan akun yang kedaluwarsa menurut tanggal ATAU registry trial, dan memangkas entri registry yang akunnya sudah tidak ada; perintah baru `media/tunnel` (dipasang ke /usr/local/sbin/tunnel) menghapus akun trial lewat helper portal; setup.sh memasang paket `at`, mengaktifkan `atd`, dan memasang `tunnel`.
- Batas IP & kuota web dibebaskan: form dan validasi app.py + helper tidak lagi membatasi maks 99 IP / 1000 GB — angka berapa pun boleh, 0 tetap berarti tanpa batas. Uji lokal: akun kedaluwarsa tanggal & trial registry habis terhapus dari daftar, akun aktif tetap tampil, IP 250 & kuota 5000 GB lolos validasi.
- Update VPS berjalan: jalankan update-web-v24.sh (mengunduh ZIP v24, mengganti app.py + create-account + 4 script trial, memasang tunnel + atd, me-restart portal, lalu membersihkan daftar).

## v25 — Banner SSH berwarna emas (rapih)
- Keluhan: banner di log aplikasi masih menampilkan versi lama yang lebar (bingkai ganda patah) — file v16 yang ramping ternyata belum pernah terpasang di VPS, /etc/issue.net masih berisi banner lama.
- Banner baru (media/issue.net): layout ramping v16 dipertahankan (maks 28 karakter/baris, tanpa dinding samping, judul di tengah) + warna ANSI: judul & pemisah emas tebal (1;33), peringatan merah tebal (1;31), isi dibiarkan warna bawaan aplikasi agar tetap terbaca di tema terang maupun gelap. Hanya 5 span warna; baris terakhir ditutup reset agar teks sesudah banner tidak ikut berwarna.
- Cadangan polos: media/issue-plain.net (layout sama tanpa kode ANSI) untuk aplikasi yang tidak merender warna. install-banner.sh memasang salah satunya (bawaan: color; `bash install-banner.sh plain` untuk polos), mencadangkan banner lama, me-restart dropbear + ssh, lalu menampilkan banner terpasang.

## v26 — Banner polos jadi bawaan (warna ANSI tidak dirender aplikasi)
- Bukti dari screenshot HTTP Custom 24 Nov 08:02 WIB: log aplikasi tidak merender kode warna ANSI — ESC-nya hilang tetapi `[1;33m` / `[0m` ikut tampil sebagai teks, bahkan membuat garis pemisah terakhir terpotong jadi dua baris. Layout rampingnya sendiri sudah tampil rapih (judul di tengah, tanpa bingkai patah).
- Keputusan: media/issue.net kini berisi versi POLOS (yang tampil benar di log aplikasi); versi berwarna dipindah ke media/issue-color.net dan hanya untuk terminal. install-banner.sh kini bawaan plain (`bash install-banner.sh plain`), opsi color tetap ada.

## v27 — Banner HTML (berwarna & tengah, seperti contoh)
- Bukti dari screenshot contoh pengguna: log HTTP Custom MERENDER HTML (judul ungu, item cyan, larangan merah, posisi tengah) — tetapi TIDAK merender kode warna ANSI (terbukti v25/v26: `[1;33m` tampil sebagai teks). Contoh HTML pertama yang dikirim pengguna (00:18, tag `<font color>`) memang format yang benar sejak awal.
- Banner baru (media/issue.net, juga disalin ke banner-html.txt): HTML ringkas dan tengah (`<center>`, `<br>`, `<b>`, `<font color>`), judul & pemisah emas #D4AF37, fitur cyan #00CCCC, larangan merah #FF0000 dengan emoji 🚫, peringatan merah tebal, penutup emas. Semua tag seimbang, `&` ditulis `&amp;`.
- install-banner.sh kini 3 mode: html (bawaan), plain, color (ANSI, terminal saja). media/issue-plain.net dan media/issue-color.net tetap tersedia sebagai cadangan.

## v28 — Trial lama yang macet benar-benar hilang
- Keluhan: trial yang sudah expired masih terlihat di daftar web setelah v24. Penyebabnya ada dua: (1) perbaikan v24 hanya berlaku untuk trial yang dibuat SETELAH update — trial lama (mis. Trial-VM992) tidak punya entri registry dan tanggal tersimpannya besok, jadi daftar tidak bisa mendeteksi kedaluwarsanya; (2) bug laten di `list`: penghapusan saat daftar dibaca menulis ulang DB yang sama sehingga loop baca bisa terpotong dan baris-baris sesudahnya tidak tampil.
- Perbaikan: `do_list` ditulis ulang — semua baris dibaca dulu ke memori, baru diproses/dihapus/ditampilkan; ditambah backstop (akun `Trial-*` yang tanggalnya sudah sampai ikut dihapus). update-web-v28.sh memasang helper baru lalu menyapu sekali semua akun `Trial-*` yang tidak punya entri registry (tepatnya trial lama yang macet), lalu menampilkan sisa akun. Trial baru dengan registry tetap dihormati masa aktifnya dan tidak ikut tersapu.
- Uji lokal: baris kedaluwarsa di awal tidak lagi memotong daftar (akun valid sesudahnya tetap tampil), Trial-* bertanggal hari ini terhapus, trial lama tanpa registry terdeteksi sweep.

## v29 — Hapus akun Trial-* akhirnya bisa + banner tengah di DarkTunnel
- Keluhan: tombol Hapus di web gagal ("Penghapusan gagal...") dan Trial-VM992 tetap ada, padahal dibuat semalam hanya 60 detik; banner di DarkTunnel masih belum rapih.
- Akar masalah hapus (dua lapis): (1) app.py me-lowercase username (`.lower()`) sebelum memanggil helper, jadi "Trial-VM992" jadi "trial-vm992" dan tidak pernah cocok dengan akun asli (grep/sed/awk case-sensitive); (2) regex validasi username di app.py dan helper hanya menerima huruf kecil, sehingga semua aksi web (hapus, perpanjang, link, reset kuota) menolak akun `Trial-*`. (3) Bonus: helper memakai `set -Eeuo pipefail`, sehingga lookup yang tidak menemukan apa-apa menggugurkan script diam-diam sebelum sempat membersihkan DB — diperbaiki dengan `|| true` di 6 titik lookup/penghapusan.
- Perbaikan: `.lower()` pada username dihapus (proto tetap lowercase), USERNAME_RE + pola form + 5 regex helper dilebarkan ke `[A-Za-z]`; do_delete ditulis ulang jadi toleran — akun yang hanya ada di DB (yatim, tanpa entri config) tetap terhapus, dan restart xray hanya bila config berubah; akun yang memang tidak ada di mana-mana tetap gagal dengan pesan yang benar.
- Banner: `<center>` diganti `<center><p align="center">` (DarkTunnel mengabaikan `<center>`, tetapi `align="center"` pada `<p>` dibaca perender HTML-nya) dan baris kosong diganti `&nbsp;` agar jarak antar-bagian tidak dilipat aplikasi. Warna dan isi sama seperti v27.
- update-web-v29.sh (satu perintah) memasang app.py + helper baru, banner HTML baru ke /etc/issue.net, lalu menyapu Trial-* lama yang macet dan mencetak sisa akun.
- Uji lokal: hapus Trial-VM992 (config+DB) berhasil, hapus Trial-YATIM yatim (DB saja) berhasil, hapus SSH Trial-SSH1 yatim berhasil, daftar akhir hanya akun valid, hapus akun yang memang tidak ada tetap gagal, link akun huruf kecil tetap jalan, config tetap valid setelah hapus.

## v30 — Pembuatan akun SlowDNS di web + menu VPS
- Keluhan: pembuatan akun SlowDNS tidak ada di web maupun di script VPS. Yang ada hanya menu `sdo` (System [6] CREAT SLOWDNS) yang membuat user Linux tanpa mencatatnya di database — akunnya tidak terlihat di web, tidak bisa diperpanjang/dihapus dari web, dan tidak terlacak masa aktifnya; menu [23] pun hanya mengonfigurasi server NS, bukan membuat akun.
- Desain: akun SlowDNS = akun SSH + penanda di `/etc/ns-tunneling/slowdns-users`. Detail koneksinya (NS dari `/etc/xray/dns` atau `/etc/slowdns/nsdomain`, Public Key dari `/etc/slowdns/server.pub`, Target `ns:53@user:pass`) dibaca dari server yang sudah berjalan.
- Web: pilihan "SlowDNS (DNSTT)" di form buat akun (password dibuat otomatis bila kosong, seperti SSH), tab SLOWDNS di daftar akun, detail NS/Pub Key/Target di hasil buat akun dan di Link/YAML, tombol perpanjang/hapus/reset-kuota berfungsi (diarahkan ke jalur SSH), pill status SlowDNS di dashboard. Bila NS/pubkey belum dikonfigurasi, pembuatan ditolak dengan pesan yang jelas.
- Menu VPS: [23] NS SLOWDNS kini submenu (1 Konfigurasi NS Server, 2 Buat Akun SlowDNS); menu baru `addslowdns` (memakai helper portal yang sama sehingga tercatat di database web); System [6] kini memanggil `addslowdns`; `sdo` lama jadi pembungkus ke `addslowdns`; `delssh` ikut membersihkan penanda SlowDNS; `setup.sh` (MENU_FILES) memuat `addslowdns` untuk install baru.
- Uji lokal: buat slowdns via helper (DB + penanda + user sistem + target benar), daftar tampil sebagai slowdns, links/renew/reset-quota jalan, hapus slowdns membersihkan user + penanda + DB, buat SSH biasa tidak ikut tertandai, buat slowdns tanpa NS/pubkey ditolak, menu addslowdns end-to-end menampilkan panel lengkap; saat uji menu ditemukan bug alur (setelah gagal script lanjut ke panel kosong) dan sudah diperbaiki.

## v31 — Menu SLOWDNS lengkap seperti menu SSH + pindah ke [05]
- Permintaan: pembuatan akun SlowDNS dibuatkan menu seperti SSH MENU, dan SlowDNS di nomor 23 dipindah ke barisan SSH/VLess/VMess/Trojan agar berurutan.
- Menu utama: SlowDNS kini [05] SLOWDNS MENU (memakai slot 05 yang memang kosong), [23] dihapus, prompt jadi [00–22], baris statistik header menambah hitungan SLOWDNS. Menu lama `ns-slowdns` kini hanya pembungkus ke `m-slowdns` agar referensi lama tetap jalan.
- Submenu baru `m-slowdns` (meniru SSH MENU): [1] Create Slowdns Account (addslowdns), [2] Trial Slowdns Account (trialslowdns, menit + registry trial + job `at` + tunnel), [3] Delete Slowdns Account (delslowdns, lewat helper), [4] Perpanjang Slowdns Account (renewslowdns, lewat helper), [5] Cek User Login Slowdns (cekloginslowdns, sesi Dropbear/OpenSSH disaring ke akun SlowDNS), [6] Cek User Multi Log (ceklimslowdns, pelanggaran limit disaring), [7] Auto Del User Exp (delexpslowdns, hanya akun SlowDNS kedaluwarsa), [8] Cek All Member Slowdns (memberslowdns), [9] Tendang User Multi (tendangslowdns, batas per user dari file limit IP, sesi berlebih di-kill + dicatat), [10] Konfigurasi NS Server (alur lama ns-slowdns).
- Perbaikan ikut: `media/tunnel` kini menerima proto slowdns + username huruf besar (trial `Trial-XXXX` sebelumnya lolos validasi dan tidak terhapus), dan helper `do_delete` kini membersihkan entri registry trial untuk slowdns juga (sebelumnya hanya `ssh`, sehingga entri trial slowdns tertinggal).
- Uji lokal: menu utama tampil [05] tanpa [23]; submenu [8] hanya menampilkan akun SlowDNS; trial 5 menit tercatat di registry + penanda; renew +30 hari; hapus via menu; hapus kedaluwarsa; cek limit hanya menampilkan pelanggar SlowDNS; cek login dan tendang berjalan; hapus trial via tunnel membersihkan user + registry. Semua lolos.

## v32 — Menu COLOUR [11] kini benar-benar mengubah warna menu
- Penyebab COLOUR tidak berfungsi: `change-color` menulis `/etc/autoscript-vip/menu-color.conf` dengan nama variabel lama (CYAN/YELL/p/Blue/blue/purple/hijau) yang TIDAK dibaca satu pun file menu; menu utama (dan semua submenu) memakai FR/GD/TT/NM/WH/CY/GN/RD/GR yang nilainya tetap di dalam script.
- Perbaikan: 25 tema di `change-color` ditulis ulang agar tiap tema menyimpan FR (bingkai), GD (label), TT (judul, tebal), NM (nomor menu, tebal), CY (nilai domain/URL) sesuai warna emoji temanya; menu utama sudah membaca conf itu (baris 14–15 `menu/menu`) sehingga langsung mengikuti tema. Ditambah opsi 26 "Emas VIP (Default)" untuk kembali ke warna emas asli.
- 45 file menu lainnya (submenu m-sshws/m-vmess/m-vless/m-trojan/m-slowdns/m-ssws/m-system, web-accounts, dan semua script aksi add/trial/del/renew/cek/tendang) ditambah 3 baris pembaca conf tema setelah blok definisi warna, supaya tema berlaku di seluruh menu, bukan hanya menu utama. Warna semantik tetap dipertahankan: GN (hijau, status ON) dan RD (merah, status OFF) tidak ikut tema.
- Uji lokal: pilih tema 3 → conf berisi FR=27/GD=46/TT tebal 46/NM tebal 226/CY=15, menu utama dan submenu tampil berbingkai biru; pilih 26 → kembali emas (FR=178); pilihan tidak valid menampilkan pesan dan meminta ulang. Semua lolos.

## v33 — UPDATE MENU kini mencakup file SlowDNS (hasil audit menyeluruh)
- Audit menyeluruh paket (24 Nov 2026): sintaks semua script shell + Python lolos; daftar MENU_FILES setup.sh sama persis dengan isi menu/; semua cabang dispatch menu memanggil perintah yang ada (yang tampak asing ternyata fungsi di dalam file yang sama); semua aksi web (list/info/links/renew/delete/reset-quota/backup) tersedia di helper; semua file yang dirujuk setup.sh ada di paket; tidak ada lagi pola COLOUR kedua (config ditulis tapi tak dibaca); tidak ada sisa fitur pengaturan admin yang sudah dihapus; semua layanan yang dicek statusnya ada (ssh/nginx/haproxy/xray/dropbear/ws/udp-custom/udp-mini-1-3/openvpn/cron); speedtest dan gotop dipasang setup.sh; smoke test menu utama + 10 submenu + change-color bersih; portal web diuji live (login berhasil, dashboard menampilkan daftar akun).
- SATU yang tidak berfungsi: `menu/update-menu` masih memakai daftar MENU_FILES lama (sebelum v31) sehingga 10 file SlowDNS tidak pernah disalin saat UPDATE MENU [12] dijalankan. File SlowDNS yang sudah terpasang tetap jalan, tapi perbaikan berikutnya untuk file-file itu tidak akan masuk lewat UPDATE MENU. Perbaikan: daftar di update-menu disamakan persis dengan setup.sh (74 file). Uji lokal: update-menu menyalin addslowdns/m-slowdns/renewslowdns/trialslowdns ke /usr/local/sbin.
- Catatan: update-menu tetap punya fallback mengunduh dari repo GitHub upstream bila file tidak ada di /root/vip — file itu akan menjadi versi upstream lama tanpa perbaikan VIP. Selama /root/vip selalu disinkronkan paket terbaru (semua updater v28–v33 melakukannya), fallback ini tidak pernah terpicu.

## v34 — Menu utama dirapikan (desain baru)
- Permintaan: tampilan menu utama dibuat lebih rapih lagi (VPS baru pengguna sudah memakai v33).
- Perubahan di `menu/menu` (nomor menu dan alur tidak berubah):
  - Subjudul "PREMIUM VPS PANEL" (abu-abu) di bawah judul utama.
  - Bar RAM dua warna: bagian terisi emas (◆), bagian kosong abu-abu (◇).
  - Baris hitungan akun: angka dilebarkan 2 karakter sehingga kolom sejajar walau jumlah akun dua digit.
  - Baris status layanan: label dilebarkan 5 karakter dan titik ON diberi spasi akhir sehingga semua titik ● sejajar vertikal di kedua baris.
  - Menu dikelompokkan dengan judul tengah "◆ AKUN ◆" / "◆ SISTEM ◆" / "◆ ALAT ◆" (dua kolom di terminal lebar, satu kolom di terminal sempit); pasangan item dalam tiap kelompok mengikuti urutan kolom seperti sebelumnya; [00] KELUAR tetap merah di baris terakhir.
  - Footer "NS TUNNELING VIP v34" di dalam bingkai.
- Uji lokal: render lebar 78 dan sempit 50 kolom — semua baris di dalam bingkai, titik status sejajar, warna bar RAM terverifikasi (isi 38;5;221, kosong 38;5;245), sintaks lolos.

## v35 — Judul kelompok menu di tengah persis + portal "ingat saya" 30 hari
- Permintaan (screenshot v34 di VPS 94.237.58.121): tulisan AKUN / SISTEM / ALAT dibuat ada di tengah, dan portal web jangan minta login lagi setelah refresh/masuk ulang — cukup sekali saja.
- Menu (`menu/menu`): judul kelompok kini pembatas selebar panel (garis ═ abu-abu) dengan label "◆ AKUN ◆" / "◆ SISTEM ◆" / "◆ ALAT ◆" (emas) tepat di tengah. Fungsi baru `section_header()`; `plain_len()` diperluas menormalkan karakter bingkai (─ ═ ║ ╔ ╗ ╚ ╝ ╠ ╣) supaya hitungan lebar benar. Insiden saat pengerjaan: format printf section_header salah urutan (%b/%s tertukar) sehingga kode warna tercetak sebagai teks dan baris meluber jadi 108 karakter — tertangkap uji render, diperbaiki ke '%b%s %b%b%s%b %b%s%b'. Uji akhir: semua baris ≤78, tengah label = tengah panel (selisih 0,0) untuk ketiga kelompok, sintaks lolos.
- Portal (`web-portal/app.py`): "ingat saya" 30 hari. Saat login berhasil, portal menerbitkan token acak (token_urlsafe 32) dan menyimpannya dalam bentuk hash SHA-256 di `/etc/ns-tunneling/portal-remember.json` (0600, milik www-data) beserta username, masa berlaku, dan password_hash saat itu; browser menerima cookie `NSPORTALREMEMBER` (Max-Age 30 hari, Secure, HttpOnly, SameSite=Lax). Bila cookie sesi habis (30 menit) atau portal di-restart, `get_session()` memulihkan sesi otomatis dari token ini. Logout mencabut token dan menghapus kedua cookie; ganti password admin membuat semua token lama tidak berlaku (diikat ke password_hash). `send_html`/`redirect` kini menerima satu atau beberapa cookie. Halaman login menambah petunjuk "Login tersimpan 30 hari". `setup.sh` (install baru) dan updater membuat berkas remember dengan kepemilikan www-data.
- Uji live lokal LULUS SEMUA (portal uji port 8899, config + remember tiruan): login mengembalikan 2 cookie; GET hanya dengan cookie ingat-saya menampilkan dashboard; setelah restart portal token tetap jalan; setelah logout token lama ditolak (halaman login); setelah password_hash diganti token lama ditolak. Artefak uji dibersihkan (portal dimatikan, wrapper helper dihapus).

## v36 — Portal web dua peran: ADMIN dan MEMBER
- Permintaan: web dibuat dua — admin kontrol penuh, member hanya bisa membuat akun, tidak bisa menghapus atau mengubah apa pun.
- Peran (`web-portal/app.py`):
  - Admin: seperti biasa (buat/hapus/perpanjang/reset kuota/backup, lihat semua akun) + bagian "Member" di dashboard untuk menambah/menghapus member (aksi `add-member`/`delete-member`, CSRF, admin saja).
  - Member: login dengan username & kata sandi sendiri (disimpan PBKDF2 di `/etc/ns-tunneling/portal-members.json`, 0600, milik www-data). Dashboard member: formulir buat akun tetap ada (semua protokol), daftar akun difilter hanya ke akun yang dibuat member itu (kepemilikan dicatat di `/etc/ns-tunneling/portal-owners.json` sebagai `proto:username` → member saat buat akun; dihapus saat akun dihapus), tombol Hapus/+Hari/Reset Kuota/Backup disembunyikan, Link/YAML hanya untuk akun miliknya. Footer "MEMBER AREA", halaman login netral ("Admin & Member").
  - Otorisasi di server (`handle_authenticated` + `account_action`): member yang mengirim POST hapus/perpanjang/reset/backup/member ditolak 403 ("Akses ditolak: member hanya bisa membuat akun."); links ke akun orang lain ditolak ("Akun ini bukan milikmu."). Jadi bukan cuma tombol yang disembunyikan.
  - Sesi & ingat-saya membawa peran (`role`, `username`): token ingat-saya member diikat ke password_hash member itu, jadi ganti password member atau hapus member membuat token lamanya tidak berlaku; hapus member juga membersihkan entri kepemilikan akunnya. Ingat-saya 30 hari berlaku untuk kedua peran.
  - `setup.sh` (install baru) dan updater membuat portal-members.json + portal-owners.json (www-data, 0600).
- Insiden saat pengerjaan: `list_block` baru crash `KeyError: 'links_form'` karena `.format()` lama tidak menyertakan dua placeholder baru — dashboard admin tidak bisa tampil sama sekali; tertangkap uji live pertama, diperbaiki dengan menambahkan keduanya ke `.format()`. Pelajaran: uji render dashboard dengan akun yang ada adalah gerbang wajib setiap perubahan list_block.
- Uji live lokal LULUS SEMUA (portal uji port 8899, config/member/owner/remember tiruan): admin melihat Backup + blok Member + semua akun; tambah member1 berhasil; dashboard member tanpa Backup/Member/Hapus/+Hari/Reset dan tanpa akun orang lain; member buat akun mtest1 (user sistem terbentuk, owner tercatat) dan melihatnya dengan Link/YAML saja; hapus/perpanjang member ditolak 403 dengan pesan yang benar; links akun admin ditolak, links akun sendiri berhasil; ingat-saya member tahan restart dengan peran tetap member; admin hapus mtest1 (user + owner dibersihkan); admin hapus member1 → login member1 gagal 401. Artefak uji dibersihkan (portal dimatikan, wrapper helper dihapus, user uji dihapus).

## v37 — Xray OFF di install baru: config tidak bisa dibaca www-data
- Gejala (VPS ketiga 94.237.59.253, install baru paket v36, 24 Nov 2026 13:40 WIB): semua layanan ON kecuali XRAY: OFF. Log: `Failed to start: ... open /etc/xray/config.json: permission denied`, exit status 23; unit punya `RestartPreventExitStatus=23` sehingga systemd tidak mencoba lagi. Service jalan sebagai `User=www-data`.
- Akar masalah: `media/config.json` tersimpan di ZIP v36 dengan mode 750 root. `install_xray` menyalinnya dengan `cp -f` tanpa chmod, jadi `/etc/xray/config.json` di VPS bermode 750 root dan www-data tidak bisa membacanya. Config-nya sendiri valid (9 inbound 127.0.0.1:10000-10008). Portal tidak kena karena `install_web_portal` sudah memberi chmod eksplisit (app.py 0755, index.html 0644).
- Perbaikan:
  - `setup.sh` (`install_xray`): setelah `fetch_file media/config.json`, tambah `chmod 0644 /etc/xray/config.json` + `chmod 0755 /etc/xray` — install baru kebal terhadap mode file di dalam ZIP.
  - `media/config.json` di workspace diubah ke mode 644.
  - `fix-xray.sh` (standalone, kini ikut di dalam ZIP): uji config dijalankan sebagai www-data via `runuser` (tes sebagai root bisa lolos padahal www-data tidak bisa baca); bila file tidak bisa dibaca www-data, otomatis `chmod 644` lalu uji ulang.
- Perbaikan instan di VPS yang sudah terpasang (tanpa install ulang): `chmod 644 /etc/xray/config.json && systemctl restart xray`, lalu cek menu — XRAY ON.
- Uji: `bash -n` setup.sh + fix-xray.sh lolos; mode config.json di ZIP v37 terverifikasi 644.

## v38 — RESTART ALL diperbaiki: semua service di-restart + laporan status
- Permintaan: apakah RESTART ALL [10] berfungsi.
- Temuan: berfungsi untuk layanan utama, tapi (1) ns-onering (bridge SSH WS/OneRing), ns-dnsfwd + ns-dns53-split (penerus DNS), dan ns-tunneling-portal TIDAK ikut di-restart; (2) SlowDNS/UDP hanya `enable --now` (dinyalakan bila mati, bukan di-restart — service yang nyangkut tidak diperbaiki); (3) semua error disembunyikan sehingga service yang gagal nyala tidak ketahuan (inilah yang terjadi saat Xray mati karena permission denied: restart diam saja).
- Perbaikan (`menu/restart` ditulis ulang):
  - 19 service kini benar-benar `systemctl restart`: ws, ns-onering, haproxy, xray, openvpn (tcp+udp), ssh, dropbear, nginx, cron, slowdns, udp-mini-1/2/3, udp-custom, ns-dnsfwd, ns-dns53-split, ns-tunneling-portal, vnstat. Service yang tidak ada di VPS dilewati diam-diam.
  - Layanan pendukung tetap `enable --now` supaya aktif saat boot (netfilter-persistent, rc-local, slowdns, udp, dns, onering, portal) + netfilter-persistent save/reload seperti sebelumnya.
  - Laporan status di akhir: tiap service ditampilkan ON (hijau) / OFF (merah); bila ada yang OFF, tampil peringatan jumlahnya + perintah cek log (`systemctl status <nama> --no-pager -l`).
- Footer menu utama kini "NS TUNNELING VIP v38" (sebelumnya tertinggal di v34 sejak v34).
- Uji lokal: sintaks lolos; simulasi dengan systemctl tiruan — 19x restart terpanggil termasuk ns-onering/ns-dnsfwd/ns-dns53-split/portal/udp-custom; laporan menampilkan ON semua kecuali satu service yang disimulasikan OFF + peringatan "Ada 1 service yang OFF"; kembali ke menu di akhir.
- Catatan: restart SSH aman — sesi SSH yang sedang berjalan tidak putus (sshd yang sudah berjalan menangani koneksi lama).

## v39 — Detail akun SlowDNS kini menampilkan Host
- Keluhan: detail akun SlowDNS (web + terminal) tidak menampilkan Host, padahal akun SSH menampilkan Host. Pengguna tidak tahu server mana akun itu berada / tidak bisa mengisi kolom Host di aplikasi klien.
- Akar masalah: hanya tampilan. Helper portal sudah mengeluarkan `domain=` untuk SlowDNS (saat buat akun maupun Link/YAML), dan app.py sudah memasukkannya ke `created["domain"]` — tapi `account_result_block` cabang slowdns tidak menampilkannya, begitu juga `menu/addslowdns` dan `menu/trialslowdns`.
- Perbaikan:
  - Web (`web-portal/app.py`): detail SlowDNS kini menampilkan baris "Host: <domain>" di tabel detail dan di teks SALIN AKUN (tepat setelah judul, sebelum NS SlowDNS). Berlaku untuk hasil buat akun maupun tampilan Link/YAML.
  - Terminal (`menu/addslowdns`): Host ditampilkan di blok info sebelum input dan di blok detail akhir (dari /etc/xray/domain, lalu diganti nilai dari helper bila ada).
  - Terminal (`menu/trialslowdns`): Host ditampilkan di blok detail akhir (dari /etc/xray/domain / nilai helper).
- Footer menu kini "NS TUNNELING VIP v39".
- Uji lokal: sintaks lolos; render app.py dengan data akun contoh menampilkan Host di teks salin + baris detail; simulasi addslowdns/trialslowdns dengan helper tiruan menampilkan "Host : vip.lotnok.ccwu.cc" di blok akhir.

## v40 — Host ditambahkan ke semua tampilan cek akun
- Lanjutan v39 (Host di detail akun SlowDNS). Pengguna meminta Host juga di cek akun SSH, VMess, VLess, Trojan, SlowDNS, dan lainnya.
- Perbaikan:
  - Terminal cek akun (`menu/cekws`, `menu/cekvless`, `menu/cektr`): tiap kotak akun kini menampilkan baris "Host : <domain VPS>" paling atas, sebelum UserName (domain dibaca dari /etc/xray/domain).
  - Daftar member (`menu/member` untuk SSH, `menu/memberslowdns` untuk SlowDNS): baris "Host: <domain VPS>" ditambahkan di kotak ringkasan bawah (bersama hitungan akun).
  - Web (`web-portal/app.py`): detail VLess/VMess/Trojan kini menampilkan baris "Host: <domain>" di tabel detail dan di teks SALIN AKUN (tepat setelah judul, sebelum Username). Berlaku untuk hasil buat akun maupun tampilan Link/YAML.
- Tidak diubah: tampilan cek login (cekssh/cekss/cekloginslowdns) hanya menampilkan login yang sedang aktif (PID - user - IP), bukan detail akun, jadi Host tidak berlaku di sana; tampilan buat akun VMess/VLess/Shadowsocks sudah menampilkan domain (berlabel "Domain"), dan buat akun SSH/Trojan sudah menampilkan Host.
- Footer menu kini "NS TUNNELING VIP v40".
- Uji lokal: sintaks lolos; simulasi cekws/cekvless/cektr, member, memberslowdns dengan data tiruan menampilkan Host; render app.py untuk VLess menampilkan Host di teks salin + baris detail.

## v41 — Menu "Cek Akun" baru: lihat detail akun yang sudah dibuat
- Keluhan: di menu terminal tidak ada cara melihat detail akun yang sudah dibuat (Host, password/UUID, berakhir, kuota). Yang ada hanya cek login (siapa sedang online) dan daftar member (username + tanggal saja). Di web, detail akun sudah bisa dilihat lewat tombol Link / YAML per akun.
- Perbaikan: perintah baru `menu/cekakun` (bisa dipanggil langsung: `cekakun [ssh|slowdns|vless|vmess|trojan|ss]`, tanpa argumen menampilkan pilihan protokol).
  - Menampilkan dulu daftar username yang ada untuk protokol itu, lalu minta username dan menampilkan detail lengkap dengan Host di baris paling atas: Host, Username, Password/UUID, Berakhir, Batas IP, Kuota, Terpakai (bila ada pemakaian), plus NS/Pub Key/Target untuk SlowDNS dan Link TLS/NTLS/gRPC untuk VLess/VMess/Trojan/Shadowsocks.
  - Data diambil dari helper portal (`links`) + database akun, jadi isinya sama dengan yang ditampilkan web. Setelah selesai, kembali ke submenu asal supaya bisa cek akun lain.
  - Opsi baru di submenu: SSH [12] Cek Akun Ssh, VMess [9] Cek Akun Vmess, VLess [6] Cek Akun Vless, Trojan [6] Cek Akun Trojan, SlowDNS [11] Cek Akun Slowdns, Shadowsocks [6] Cek Akun Shadowsock.
  - `cekakun` didaftarkan di MENU_FILES setup.sh dan menu/update-menu (install baru + UPDATE MENU ikut menyalinnya).
- Footer menu kini "NS TUNNELING VIP v41".
- Uji lokal: sintaks lolos; simulasi cekakun untuk SSH, VLess, dan SlowDNS dengan helper + database tiruan menampilkan Host dan detail lengkap; keenam submenu menampilkan opsi baru dengan lebar kotak yang tetap pas.

## v42 — UPDATE MENU rusak saat menimpa dirinya sendiri (diperbaiki)
- Keluhan: menu [12] UPDATE MENU gagal dengan error `/usr/local/sbin/update-menu: line 25: unexpected EOF while looking for matching '"'`.
- Akar masalah (terbukti lewat reproduksi lokal): `update-menu` menyalin daftar file menu satu per satu, dan "update-menu" sendiri ada di daftar itu. Saat gilirannya tiba, `cp -f` menimpa file yang sedang dieksekusi bash — bash yang masih membaca file itu lalu membaca isi file BARU dari posisi baca yang lama dan mendapat potongan acak (di kasus pengguna: mendarat di tengah string MENU_FILES sehingga tanda kutip tidak berpasangan). File hasil salinan di disk sebenarnya utuh; yang gagal adalah proses yang sedang berjalan.
- Perbaikan: `menu/update-menu` ditulis ulang — file `update-menu` dan `menu` (induknya, yang sedang menunggu) tidak lagi ditimpa langsung. Keduanya disalin dulu ke direktori sementara (`mktemp -d`), lalu dipindah dengan `mv` di akhir; `mv` mengganti inode sehingga bash tetap membaca inode lama yang sudah dibukanya. File lain tetap disalin langsung seperti biasa.
- Terbukti lewat reproduksi: update-menu v41 yang menimpa dirinya dengan file lebih panjang gagal (syntax error, exit 2), sedangkan v42 dengan file baru yang lebih panjang selesai bersih ("Update menu selesai.", exit 0) dan file hasil sintaksnya OK.
- Cara memperbaiki VPS yang update-menu-nya sudah rusak: karena UPDATE MENU itu sendiri yang rusak, ia tidak bisa memperbaiki dirinya lewat menu. Salin dulu file barunya secara manual dari paket yang sudah diekstrak (`cp /root/vip/menu/update-menu /usr/local/sbin/update-menu && chmod +x /usr/local/sbin/update-menu`), lalu jalankan `update-menu` lagi.
- Catatan soal Target SlowDNS (permintaan 24 Nov 2026 16:03 WIB): Target TIDAK diubah ke host. Target `ns:53@user:pass` adalah alamat server DNS yang dituju tunnel dnstt — server SlowDNS di VPS dikonfigurasi untuk domain NS itu, dan query DNS hanya sampai ke VPS bila memakai domain NS (domain utama tidak didelegasikan ke VPS). Memakai host di Target akan membuat SlowDNS gagal connect. Host untuk SSH tetap tampil di barisnya sendiri.
- Footer menu kini "NS TUNNELING VIP v42".

## v43 — Target SlowDNS kini memakai Host (bukan NS) untuk HTTP Custom
- Permintaan pengguna (aplikasi: HTTP Custom): Target SlowDNS seharusnya memakai host, bukan NS.
- Koreksi atas penjelasan v42: penjelasan v42 benar untuk cara kerja terowongan DNSTT secara umum (NS adalah domain yang didelegasikan ke VPS), TAPI untuk HTTP Custom, kolom utama `host:port@user:pass` adalah kolom server SSH, bukan kolom DNSTT. Dokumentasi resmi HTTP Custom (eprodev.org, contoh "SSH + SlowDNS ST") memisahkan keduanya: `account.server_host` = host SSH (port 22), sedangkan `payload.slow_dns.nameserver` = NS — dan panduan LitronSSH menegaskan hal yang sama (di HTTP Custom, NS + Public Key + DNS diisi di pengaturan SlowDNS, sedangkan kolom server SSH diisi Host + port SSH).
- Perbaikan: helper portal (`web-portal/create-account`, dua tempat: `links` dan pembuatan akun SlowDNS) kini membangun Target sebagai `domain:22@user:pass` (Host + port SSH 22), bukan lagi `ns:53@user:pass`. NS tetap tampil di barisnya sendiri ("NS SlowDNS") — di situlah HTTP Custom mengharapkannya (pengaturan SlowDNS). Karena web dan terminal (addslowdns, trialslowdns, cekakun) sama-sama membaca `target=` dari helper, semuanya ikut berubah tanpa perlu diubah satu per satu.
- Ikut diperbaiki: `menu/cekakun` kini membuang tanda kutip di sekeliling tanggal Berakhir untuk akun SSH/SlowDNS (helper mengembalikan tanggal berikut kutip dari DB, sehingga tampil `"25 Nov, 2026"`; kini tampil `25 Nov, 2026` seperti di web).
- Diuji lokal: helper `links slowdns` mengeluarkan `target=vip.lotnok.ccwu.cc:22@Trial-093Y:1` dengan `ns=ns-vip.lotnok.ccwu.cc` tetap terpisah; cekakun SlowDNS menampilkan Host, NS, Pub Key, Target baru, dan Berakhir tanpa kutip; tidak ada lagi `target=...:53@` di helper.
- Catatan arsitektur (terverifikasi, bukan tebakan): terowongan DNSTT meneruskan ke 127.0.0.1:443, dan HAProxy di 443 memang merutekan trafik SSH ke Dropbear 127.0.0.1:109 (`use_backend dropbear_backend if is_ssh` / `is_slowdns_traffic`), jadi jalur SlowDNS tetap utuh setelah perubahan Target ini.
- Footer menu kini "NS TUNNELING VIP v43".

## v44 — UPDATE MENU kini ikut menyegarkan helper portal
- Keluhan: setelah v43 dipasang, Target SlowDNS di terminal (cekakun) dan web masih `ns:53@user:pass` untuk akun baru ("bantu"), padahal helper v43 sudah memakai `domain:22@user:pass`.
- Akar masalah: Target dibangun oleh helper `/usr/local/sbin/ns-tunneling-create-user` (bukan oleh file menu dan bukan oleh app.py). UPDATE MENU hanya menyalin daftar MENU_FILES dari `menu/` — helper yang tinggal di `web-portal/` tidak pernah disentuh, dan hanya disalin setup.sh saat install baru. Jadi file menu sudah baru (cekakun v43 terpasang — tanggal Berakhir tampil tanpa kutip) tetapi helper di VPS masih versi lama, sehingga Target yang dikeluarkan tetap format lama. Perintah salin manual helper di instruksi v43 terlewat.
- Perbaikan: `menu/update-menu` kini ikut menyegarkan helper — bila paket yang diekstrak memuat `web-portal/create-account`, file itu disalin lewat staging lalu dipindah (mv) ke `/usr/local/sbin/ns-tunneling-create-user` dengan mode 0750 root:root (sama seperti setup.sh). Tanpa fallback unduh, supaya helper tidak tertimpa versi lama dari upstream. Dengan ini, sekali UPDATE MENU dijalankan setelah ekstrak paket baru, Target baru ikut terpasang — tidak ada lagi langkah salin manual yang bisa terlewat.
- Diuji lokal: update-menu v44 yang dijalankan dari direktori tujuan mengubah helper lama (`target=%s:53@`, 2 kemunculan) menjadi baru (`target=%s:22@`, 2 kemunculan) dengan mode 0750 root:root, selesai bersih (exit 0).
- Diagnosis di VPS (bila Target masih lama setelah v44): jalankan `grep "target=" /usr/local/sbin/ns-tunneling-create-user` — bila menampilkan `target=%s:53@`, helper memang masih lama; bila menampilkan `target=%s:22@`, helper sudah baru dan penyebabnya ada di tempat lain.
- Footer menu kini "NS TUNNELING VIP v44".

## v45 — Binary dnstt-server terbaru (v1.20260501.0, build dari source resmi)
- Keluhan: HTTP Custom v8.1.5 (942) gagal konek SlowDNS — log "SlowDNS: Waktu habis saat membuka sesi" (timeout saat membuka sesi), lalu mencoba lagi tanpa batas.
- Akar masalah (paling mungkin): binary `dnstt-server` bundel di paket (1.573.712 byte, SHA256 a9d19e39..., mtime 11 Nov 2026, di-strip tanpa info versi) versinya tidak bisa dipastikan. Rilis resmi dnstt terbaru, v1.20260501.0 (1 Mei 2026), memperbaiki persis mode gagal ini: server bisa berhenti memproses trafik padahal masih jalan — ia terus menerima query DNS masuk tetapi tidak lagi mengirim balasan. Dari sisi aplikasi, itu tampil sebagai timeout saat membuka sesi. Perbaikan resminya: (1) error sendto kini hanya dicatat, tidak lagi menghentikan sendLoop; (2) bila sendLoop/recvLoop berhenti, seluruh proses ikut berhenti supaya systemd me-restart-nya — tidak ada lagi mode "jalan tapi tidak bekerja".
- Perbaikan: binary dibangun ulang dari source resmi (repo.or.cz/dnstt.git, tag v1.20260501.0, commit 0c5c52a) dengan Go 1.27.4 — `slowdns/dnstt-server` baru 4.792.480 byte, SHA256 61b0638ca7759fbe30139354d8f49a2c8c8b76b1e07fc32244a9f20f1ab646df, static, di-strip. Binary lama disimpan sebagai cadangan di luar paket.
- Verifikasi build: `-gen-key` menghasilkan pubkey 64 karakter hex; server start dan bind UDP :5300 (log pubkey + MTU 932); klien start dan memulai sesi. Uji terowongan ujung-ke-ujung tidak bisa dijalankan di mesin build karena sandbox memblokir semua pengiriman UDP (termasuk ke 127.0.0.1) — verifikasi live harus di VPS: setelah ganti binary + restart service, coba konek HTTP Custom lagi.
- Pemasangan di VPS berjalan (kunci server TIDAK berubah, jadi akun yang sudah ada tetap jalan): ekstrak ZIP v45 ke /root, lalu `cp /root/vip/slowdns/dnstt-server /etc/slowdns/dnstt-server && chmod 0755 /etc/slowdns/dnstt-server && systemctl restart slowdns`, lalu cek `systemctl is-active slowdns`.
- Bila masih timeout setelah ganti binary, penyebabnya bukan binary — cek di VPS: `systemctl is-active slowdns`, `ss -ulnp | grep 5300`, `journalctl -u slowdns -n 20 --no-pager`, dan `dig @127.0.0.1 -p 5300 test.ns-vip.lotnok.ccwu.cc +time=3 +tries=1` (bila server menjawab query lokal, servernya sehat dan masalahnya ada di delegasi NS/resolver di sisi aplikasi).
- Footer menu kini "NS TUNNELING VIP v45".

## v46 — Binary SlowDNS diganti ke paket Khusus HC (mendukung ST/FT/RX/VX)
- Keluhan: HTTP Custom v8.1.5 (942) tetap timeout "Waktu habis saat membuka sesi" dengan binary dnstt resmi (v45). Pengguna mengirim berkas `slowdns-hc-only-linux-amd64.tar.gz` dan meminta binary itu yang dipakai.
- Isi berkas (SHA256 tarball 78088e9132282fd729d78955568afe915f7b17a3e470a551b6d5b96648d4af5b): binary `slowdns` (1.646.632 byte, SHA256 0a0a024f6fe98d79c2f67563b46cdfa0ac9431abef6697cd291d4c9860d71343, ELF 64-bit static), `install.sh`, `README.md`.
- Kenapa binary ini: ini server SlowDNS "Khusus HC" — mendukung tipe record **TXT, NULL, ST, FT, RX, dan VX** (bisa dipilih `auto` atau 1–6), sedangkan dnstt resmi hanya TXT. HTTP Custom 8.1.5 (942) memakai mode SlowDNS baru (API resmi menyebut `mode_v2: "ST"` untuk build 940+), jadi server dnstt resmi yang tidak mengenal tipe ST kemungkinan besar tidak menjawab query tipe itu — inilah yang paling menjelaskan timeout-nya. Installer HC juga memakai NOTRACK untuk UDP 53 agar trafik SlowDNS tidak memenuhi tabel conntrack.
- Integrasi ke paket: binary HC dipakai sebagai pengganti `slowdns/dnstt-server` (nama file dipertahankan supaya jalur install lama tetap jalan). CLI-nya kompatibel penuh dengan dnstt-server: `-gen-key`, `-privkey-file`, `-udp`, domain, upstream — ditambah `-record-type auto` (bawaan) dan `-mtu`. Kunci server TIDAK berubah format (pubkey tetap 64 karakter hex), jadi key dan akun yang sudah ada tetap jalan. Arsitektur paket dipertahankan: server tetap listen UDP :5300 (bukan :53 langsung seperti installer HC) dengan pengalihan iptables yang sudah ada, upstream tetap `127.0.0.1:443` (HAProxy → Dropbear), bukan `127.0.0.1:22` seperti contoh HC. `install.sh`/`README.md` HC TIDAK dipakai — instalasi tetap lewat `nameserver` paket. Template `slowdns/slowdns.service` kini menulis `-record-type auto` secara eksplisit di ExecStart.
- Verifikasi: `-h` menampilkan flag `-record-type`/`-mtu`/`-diagnostics`; `-gen-key` menghasilkan pubkey 64 hex; server start, log "DNS mode auto enabled", dan `ss` memastikan listen UDP *:5300. Uji terowongan ujung-ke-ujung tidak bisa di mesin build karena sandbox memblokir semua pengiriman UDP — verifikasi live harus di VPS dengan HTTP Custom.
- Pemasangan di VPS berjalan: ekstrak ZIP v46 ke /root, lalu `cp /root/vip/slowdns/dnstt-server /etc/slowdns/dnstt-server && chmod 0755 /etc/slowdns/dnstt-server`, perbarui ExecStart (`grep -q record-type /etc/systemd/system/slowdns.service || sed -i 's|-privkey-file /etc/slowdns/server.key|-privkey-file /etc/slowdns/server.key -record-type auto|' /etc/systemd/system/slowdns.service`), lalu `systemctl daemon-reload && systemctl restart slowdns && systemctl is-active slowdns`. Di HTTP Custom, pakai tipe SlowDNS **Automatic** (atau coba ST) lalu konek.
- Footer menu kini "NS TUNNELING VIP v46".

## v47 — Setup SlowDNS HC digabung ke paket VIP (multiplexer + pasang domain)
- Permintaan: setelah paket SlowDNS HC dibuat terpisah, pengguna bertanya "Apakah tidak bisa di gabungkan dengan script sebelum nya" — setup HC digabung ke paket VIP.
- Yang digabung: (1) multiplexer sebagai upstream SlowDNS, (2) fungsi pasang_domain() sebagai perintah menu.
- Multiplexer (`slowdns/multiplexer.py`, diadaptasi ke port paket VIP): SSH diteruskan ke Dropbear 127.0.0.1:109 (bukan :22), HTTP/Xray diteruskan ke nginx 127.0.0.1:1010 (bukan :80; nginx ini melayani lokasi WebSocket Xray dan portal). Unit `slowdns/slowdns-mux.service` (ExecStart python3 /etc/slowdns/multiplexer.py, Restart=always). Template `slowdns/slowdns.service` kini upstream `127.0.0.1:10053` (bukan lagi `127.0.0.1:443` HAProxy) dengan `Wants=slowdns-mux.service` + `After=slowdns-mux.service`. `setup.sh` (`ssh_slow()`) kini ikut mengambil multiplexer.py + slowdns-mux.service ke `/usr/local/lib/ns-tunneling/slowdns/`. `slowdns/nameserver` kini memasang multiplexer + service-nya, menjalankannya, dan memverifikasi mux mendengarkan di 127.0.0.1:10053 sebelum slowdns di-start (kunci server tetap dipertahankan bila sudah ada).
- Arsitektur yang DIPERTAHANKAN (tidak ikut cara HC): server tetap listen UDP :5300 dengan pengalihan iptables :53→:5300 (bukan :53 langsung seperti installer HC), supaya tidak bentrok dengan `ns-dnsfwd` yang sudah memakai :53 dan supaya perbaikan "HTTP Ping Unknown Host" tetap utuh. HAProxy tetap dipakai jalur lain; hanya upstream SlowDNS yang pindah dari HAProxy ke multiplexer.
- Pasang Domain (Cloudflare): perintah menu baru `menu/pasangdomain`, didaftarkan di MENU_FILES setup.sh + update-menu, opsi baru [12] di submenu SLOWDNS. Fungsinya sama dengan pasang_domain() standalone (subdomain acak, record A + NS, simpan ke /etc/xray/domain, /etc/xray/dns, /root/domain) tetapi kredensial Cloudflare (email + API Key) dimasukkan saat jalan — TIDAK ada yang tertulis di script. Setelah domain dibuat, jalankan menu [10] Konfigurasi NS Server (domain NS diambil dari /etc/xray/dns yang baru dibuat).
- Diuji lokal: multiplexer teradaptasi diuji dengan server tiruan di :109 dan :1010 — data SSH diteruskan ke Dropbear (banner dropbear kembali), handshake WebSocket `GET /vmess` diteruskan ke nginx (101 Switching Protocols kembali). Semua script yang diubah lolos `bash -n`; multiplexer.py lolos py_compile; render submenu SLOWDNS lebar baris [12] tepat 50 karakter seperti baris lain. Uji terowongan ujung-ke-ujung tetap harus di VPS (sandbox memblokir UDP).
- Pemasangan di VPS berjalan (UPDATE MENU saja TIDAK cukup — service slowdns + multiplexer bukan file menu): ekstrak ZIP v47 ke /root, lalu salin berkas slowdns baru ke library + perbarui helper, lalu jalankan ulang setup SlowDNS (NS domain dibaca dari /etc/xray/dns yang sudah ada), lalu UPDATE MENU:
  `cp /root/vip/slowdns/multiplexer.py /root/vip/slowdns/slowdns-mux.service /root/vip/slowdns/slowdns.service /usr/local/lib/ns-tunneling/slowdns/ && cp /root/vip/slowdns/nameserver /usr/local/sbin/ns-slowdns-setup && chmod 0750 /usr/local/sbin/ns-slowdns-setup && ns-slowdns-setup && update-menu`
  Lalu verifikasi: `systemctl is-active slowdns slowdns-mux`, `ss -ltnp | grep 10053`, `ss -ulnp | grep 5300`, lalu coba konek HTTP Custom lagi.
- Footer menu kini "NS TUNNELING VIP v47".

## v48 — Akar masalah SlowDNS TUNTAS: pola string-match pemisah DNS mengikuti domain NS saat ini
- Keluhan: setelah v47 terpasang live (binary HC 0a0a024f, mux active, menu v47), HTTP Custom tetap tidak bisa konek SlowDNS — log aplikasi hanya "SlowDNS: Memulai..." lalu "Menghentikan...", tanpa pesan error.
- Diagnosis (dari tiga output yang diminta): (1) ExecStart benar (HC, `-record-type auto`, NS ns-vip.lotnok.ccwu.cc, upstream mux :10053). (2) Log multiplexer KOSONG kecuali "Started" — mux tidak pernah menerima koneksi, jadi sesi DNS tidak pernah terbentuk. (3) Penghitung paket `iptables -t nat -L PREROUTING -v` membuktikan akar masalahnya: aturan string-match "ns-free" (0 paket) dan "nsidik99" (0 paket) TIDAK PERNAH cocok, sementara aturan tangkap-semua DNAT `:53 -> 127.0.0.1:5353` (ns-dnsfwd) sudah 2504 paket. Jadi SEMUA query :53 — termasuk query SlowDNS — dilempar ke ns-dnsfwd (forwarder DNS biasa), tidak pernah sampai ke dnstt-server di :5300. Itulah kenapa server tidak mencatat apa-apa (berbeda dengan jam 17:16 saat binary lama masih mencatat `NXDOMAIN: invalid query encoding` — saat itu query masih sampai).
- Akar masalah: `media/ns-dns53-apply` meng-HARDCODE pola string "ns-free"/"nsidik99" — label dari domain NS VPS lama (ns-free.nsidik99.us.ci). Domain NS VPS sekarang ns-vip.lotnok.ccwu.cc (label "ns-vip"/"lotnok"), jadi query SlowDNS tidak mengandung string lama itu dan jatuh ke ns-dnsfwd. Aturan REDIRECT `:53 -> 5300` (dari nameserver) juga tidak pernah jalan karena kalah urutan dengan aturan tangkap-semua.
- Perbaikan: `media/ns-dns53-apply` kini membaca domain NS saat ini dari `/etc/xray/dns` (fallback `/etc/slowdns/nsdomain`, lalu pola lama) dan memakai dua label pertamanya sebagai pola string-match (ns-vip.lotnok.ccwu.cc -> "ns-vip"/"lotnok"; domain lama tetap menghasilkan "ns-free"/"nsidik99", jadi kompatibel mundur). Saat dipasang, aturan string lama (hardcode lama maupun pola domain saat ini) dihapus dulu supaya tidak ada aturan basi. `slowdns/nameserver` kini memanggil ulang `/usr/local/sbin/ns-dns53-apply` di akhir setup, supaya setiap kali domain NS diganti, aturan pemisah ikut diperbarui (sebelumnya hanya diperbarui saat boot).
- Diuji lokal: ekstraksi label terverifikasi (ns-vip.lotnok.ccwu.cc -> ns-vip/lotnok; ns-free.nsidik99.us.ci -> ns-free/nsidik99); `bash -n` lolos untuk ns-dns53-apply dan nameserver. Uji konek live tetap harus di VPS.
- Pemasangan di VPS berjalan (cukup perbarui pemisah DNS, tidak perlu install ulang): ekstrak ZIP v48 ke /root, lalu `cp /root/vip/media/ns-dns53-apply /usr/local/sbin/ns-dns53-apply && chmod +x /usr/local/sbin/ns-dns53-apply && cp /root/vip/slowdns/nameserver /usr/local/sbin/ns-slowdns-setup && chmod 0750 /usr/local/sbin/ns-slowdns-setup && /usr/local/sbin/ns-dns53-apply && update-menu`, lalu verifikasi `iptables -t nat -L PREROUTING -v -n | grep dpt:53` menampilkan pola "ns-vip" dan "lotnok" (bukan lagi "ns-free"/"nsidik99"), lalu coba konek HTTP Custom dan periksa penghitung paket aturan "ns-vip" bertambah.
- Footer menu kini "NS TUNNELING VIP v48".

## v49 — SlowDNS memakai cara install.sh pengguna: dengar langsung di IP publik:53 (tanpa :5300 + DNAT)
- Keluhan: setelah v48 terpasang live dan pola iptables benar ("ns-vip"/"lotnok", penghitung naik 0→672 paket — query TERBUKTI sampai ke :5300), HTTP Custom tetap tidak bisa konek. Diagnosis lanjutan dengan tcpdump: aplikasi mengirim query TXT valid (base32, paket 17 byte: awalan sesi 8 byte `4605b10a2f1a30e3` + data 9 byte), query yang sama dikirim berulang (retransmisi = tidak ada balasan). Public key server masih `7bcb564a...` (cocok dengan detail akun). Server dipaksa mode TXT eksplisit (`-record-type 1`, MTU 932) — tetap gagal. Tangkap paket keluar (`udp src port 53 or 5300`) KOSONG: server TIDAK mengirim balasan apa pun, membuang query diam-diam tanpa log. Regenerasi key pair (pubkey baru `b48a5a78...`) juga TETAP gagal. Jadi bukan masalah key, bukan masalah record-type, dan bukan masalah routing — server menerima query tapi tidak membalas, kemungkinan karena lapisan DNAT/conntrack mengganggu jalur balasannya.
- Permintaan pengguna: "Apakah tidak bisa menggunakan file dan cara yang saya kirim" — pakai `install.sh` (SlowDNS-HC) yang dikirimnya 24 Nov 2026 17:53 WIB. Cara itu: dnstt-server dengar LANGSUNG di IP publik:53 (tanpa :5300 + DNAT), upstream 127.0.0.1:10053 (multiplexer), domain dibaca dari /etc/xray/dns, IP publik dideteksi via `curl https://ipv4.icanhazip.com`, dan aturan NOTRACK (tabel raw) dipasang saat service start / dihapus saat stop supaya conntrack tidak mengganggu paket DNS.
- Perbaikan v49 (mengikuti cara itu, diadaptasi ke port paket VIP):
  - Template `slowdns/slowdns.service` baru: `ExecStart=/etc/slowdns/dnstt-server -udp yyyy:53 -privkey-file /etc/slowdns/server.key xxxx 127.0.0.1:10053` (yyyy = IP publik, xxxx = domain NS; TANPA flag `-record-type` — mengikuti install.sh pengguna yang memakai default `auto`). Ditambah `ExecStartPre=+/bin/bash /etc/slowdns/slowdns-net-hook start yyyy` dan `ExecStopPost=+/bin/bash /etc/slowdns/slowdns-net-hook stop yyyy` untuk aturan NOTRACK.
  - Helper baru `slowdns/slowdns-net-hook`: memasang/menghapus aturan raw NOTRACK (`iptables -t raw ... -j CT --notrack` untuk PREROUTING `-i <iface> -d <IP> -p udp --dport 53` dan OUTPUT `-s <IP> -p udp --sport 53`, comment `slowdns-direct`), interface dideteksi dari `ip -o addr show`. Idempotent (dicek dulu sebelum tambah/hapus), validasi argumen ketat (keluar 1 bila IP tidak valid/tidak ada di host).
  - `slowdns/nameserver`: menentukan IP publik (curl icanhazip, fallback `hostname -I`), memasang net-hook ke /etc/slowdns/ (0750), menulis service dengan substitusi domain DAN IP, menghapus jejak arsitektur lama (aturan INPUT :5300 dan REDIRECT :53→:5300), memastikan INPUT menerima UDP :53, dan tetap memanggil ns-dns53-apply di akhir. Kunci server tetap dipertahankan bila sudah ada (key baru `b48a5a78...` yang dibuat saat diagnosis tetap dipakai; public key di aplikasi harus yang baru ini).
  - `media/ns-dns53-apply` ditulis ulang: SEMUA aturan PREROUTING :53 dihapus (string-match v48, tangkap-semua ke :5353, REDIRECT ke :5300) karena :53 kini milik SlowDNS langsung; aturan INPUT :5300 dihapus; INPUT UDP :53 dipastikan ACCEPT; aturan OUTPUT TCP/53 → ns-dnsfwd 127.0.0.1:53 DIPERTAHANKAN (untuk DNS-over-TCP DarkTunnel).
  - `setup.sh`: `dns_fwd()` kini menjalankan ns-dnsfwd hanya di `127.0.0.1` (IP publik:53 milik SlowDNS, :5353 tidak lagi dipakai); deskripsi service ns-dns53-split diperbarui; `ssh_slow()` ikut mengambil `slowdns-net-hook` ke library; rc.local di `profile()` ditulis ulang (hapus aturan :5300, ganti dengan INPUT :53 + panggil ns-dns53-apply).
  - Multiplexer TETAP versi adaptasi VIP (SSH→Dropbear :109, Xray→nginx :1010), bukan versi asli pengguna (:22/:80) — karena port itu milik paket VIP. Hanya listener SlowDNS yang mengikuti cara pengguna.
- Diuji lokal: semua script lolos `bash -n`; render service terverifikasi (`-udp 134.209.97.233:53 ... ns-vip.lotnok.ccwu.cc 127.0.0.1:10053`, 0 placeholder tersisa, tanpa `-record-type`); net-hook lolos validasi argumen (keluar 1 bersih untuk IP tidak valid/tidak ada). Uji konek ujung-ke-ujung tetap harus di VPS (sandbox memblokir UDP).
- Pemasangan di VPS berjalan (UPDATE MENU saja TIDAK cukup — service slowdns + ns-dnsfwd + aturan iptables bukan file menu): ekstrak ZIP v49 ke /root, lalu jalankan perintah berikut (urutan penting — ns-dnsfwd harus dilepas dari :53 publik DULU sebelum slowdns mengikatnya):
  `cp /root/vip/slowdns/nameserver /usr/local/sbin/ns-slowdns-setup && chmod 0750 /usr/local/sbin/ns-slowdns-setup && cp /root/vip/slowdns/slowdns-net-hook /root/vip/slowdns/slowdns.service /usr/local/lib/ns-tunneling/slowdns/ && cp /root/vip/media/ns-dns53-apply /usr/local/sbin/ns-dns53-apply && chmod +x /usr/local/sbin/ns-dns53-apply && systemctl stop slowdns ns-dnsfwd && cp /root/vip/media/ns-dnsfwd /usr/local/bin/ns-dnsfwd && sed -i 's|ns-dnsfwd 127.0.0.1 .*|ns-dnsfwd 127.0.0.1|' /etc/systemd/system/ns-dnsfwd.service && systemctl daemon-reload && systemctl restart ns-dnsfwd && ns-slowdns-setup && update-menu`
  Lalu verifikasi: `systemctl is-active slowdns slowdns-mux ns-dnsfwd`, `ss -ulnp | grep ':53'` harus menunjukkan dnstt-server di IP publik:53 (bukan :5300) dan ns-dnsfwd hanya di 127.0.0.1:53, `iptables -t nat -L PREROUTING -n | grep dpt:53` harus KOSONG (tidak ada lagi DNAT :53), lalu coba konek HTTP Custom (public key di aplikasi harus `b48a5a78...` yang baru).
- Footer menu kini "NS TUNNELING VIP v49".

## v50 — Akun trial di web (admin + member), batas member: IP maks 2, buat akun maks 3 per IP/device
- Permintaan pengguna (25 Nov 2026 08:53 WIB): "ada satu lagi di web untuk admin dan user/member tambahan pembuatan akun trial, dan di member buatkan juga maksimal hanya bisa untuk dua ip saja dan batas pembuatan maksimal 3 akun untuk ip address atau devis yang sama".
- Trial di web (admin dan member):
  - Form "Buat akun baru" kini punya checkbox "Akun trial" + durasi trial (menit, 1–1440, default 60). Bila dicentang, username dibuat otomatis `Trial-XXXX` dan password SSH/SlowDNS dibuat acak; masa aktif hari diabaikan. Hasil menampilkan label "TRIAL · <protokol> (X menit)" dan tanggal-jam berakhir.
  - Helper baru `trial` di `web-portal/create-account`: `trial <proto> <menit> <ip_limit> <quota_gb>`. Membuat akun lewat jalur create biasa (DB 1 hari), lalu mencatat registri trial (`proto Trial-XXXX epoch`, epoch = sekarang + menit) dan menjadwalkan penghapusan otomatis via `at` (`/usr/local/sbin/tunnel <proto> <user>`). Backstop: `do_list` sudah menghapus trial yang epoch-nya lewat saat daftar dibaca (v24/v28). Keluaran helper: `username`, `password` (SSH/SlowDNS), `expires` ("25 Nov 2026, 09:59 (60 menit)"), `trial_minutes`, plus UUID/link untuk Xray.
  - Perangkap yang ditemukan saat uji: pola `tr ... </dev/urandom | head -c4` mati SIGPIPE (exit 141) di bawah `set -Eeuo pipefail` — diperbaiki dengan `|| true` pada pembuatan username dan password trial.
- Batas member (hanya member; admin bebas):
  - Batas IP maks 2: bila member membuat akun (biasa maupun trial) dengan batas IP 0 (tanpa batas) atau > 2, server menguncinya jadi 2. Form member menampilkan `max="2"` dan petunjuk "Member: maksimal 2 IP.".
  - Batas pembuatan maks 3 akun per IP/device: portal mencatat setiap akun yang dibuat member di `/etc/ns-tunneling/portal-member-limits.json` (env `NS_PORTAL_MEMBER_LIMITS`) berisi `records` `{ip, device, member, proto, user, ts}`. IP diambil dari `X-Forwarded-For` (nginx meneruskannya dari PROXY protocol, jadi IP asli klien — bukan 127.0.0.1); device dari cookie `NSPORTALDEVICE` (token acak, Max-Age 1 tahun, HttpOnly, SameSite=Lax, dipasang saat dashboard dibuka). Sebelum membuat, portal menghitung catatan yang IP-nya ATAU device-nya sama dan akunnya masih aktif; bila sudah 3, pembuatan ditolak ("Batas pembuatan tercapai: maksimal 3 akun untuk IP atau perangkat ini (saat ini 3 akun aktif)."). Catatan akun yang sudah tidak ada (kedaluwarsa/dihapus) dibersihkan saat pengecekan, sehingga slotnya kembali bebas. Catatan: IP bersama (CGNAT/WiFi bersama) ikut dihitung — itu memang maksud batas ini.
  - Penegakan di server (bukan hanya form): member yang mengubah nilai lewat request langsung tetap dikunci/ditolak.
- Diuji lokal (semua lolos):
  - Helper: trial SSH 60 menit (Trial-MFRF, DB + registri + job `at` + IP limit 2), trial VLess 30 menit (Trial-GMCP, UUID + 3 link, DB + registri + `at` + restart xray), trial SlowDNS 120 menit (Trial-K9N4, NS/pubkey/target, penanda slowdns-users); validasi menolak menit 0/2000 dan protokol salah; `list` menampilkan 3 akun trial; trial kedaluwarsa (epoch lewat) ter-purge dari DB dan registri saat `list` dibaca.
  - Portal (port uji 8899, helper tiruan): login admin → tambah member01 → login member: device cookie terpasang; member buat trial SSH IP 5 → jadi 2; member buat VLess IP 0 → jadi 2; member buat SSH ke-3 → boleh; member buat akun ke-4 → DITOLAK ("Batas pembuatan tercapai... 3 akun aktif"); admin buat trial VLess 45 menit → IP "Tanpa batas"; admin buat SSH IP 10 → tetap 10. Member hanya melihat 3 akun buatannya (trial + VLess + SSH), tidak melihat akun admin, tanpa tombol Hapus; form trial dan `max="2"` tampil untuk member.
  - Perangkap yang ditemukan saat uji portal: skrip JS toggle trial memakai `{`/`}` yang ditafsir `.format()` sebagai placeholder → `ValueError: expected ':' after conversion specifier` dan portal menutup koneksi; diperbaiki dengan memisahkan skrip ke variabel `trial_script` (bukan bagian template `.format()`).
- Pemasangan di VPS berjalan (UPDATE MENU saja TIDAK cukup — app.py dan helper bukan file menu): ekstrak ZIP v50 ke /root, lalu jalankan:
  `cp /root/vip/web-portal/app.py /usr/local/lib/ns-tunneling-portal/app.py && chmod 644 /usr/local/lib/ns-tunneling-portal/app.py && update-menu && systemctl restart ns-tunneling-portal`
  (`update-menu` menyegarkan helper `ns-tunneling-create-user` dari paket, termasuk aksi `trial` baru; tidak perlu ubah sudoers karena helper-nya sama.) Lalu verifikasi: buka portal, centang "Akun trial" dan buat trial (harus muncul Trial-XXXX); login sebagai member, buat akun dengan IP 5 (harus jadi 2) dan buat akun ke-4 dari IP/device yang sama (harus ditolak). File batas member dibuat otomatis di `/etc/ns-tunneling/portal-member-limits.json` saat member pertama kali membuat akun.
- Footer menu kini "NS TUNNELING VIP v50".

## v51 — Link Trojan WS Non-TLS (port 80) untuk SlowDNS
- Sisa dari 25 Nov 2026 07:24 WIB: VLess/VMess lewat SlowDNS sudah bisa pakai link WS-NTLS port 80 dari portal, tapi Trojan hanya menyediakan link TLS 443 — linknya harus diubah manual ke port 80/security none, dan itu belum teruji. Padahal sisi server sudah siap: multiplexer meneruskan handshake WS `/trojan-ws` ke nginx/Xray (terverifikasi 24 Nov 2026 22:11 WIB) dan script V16 pun sudah punya pola link Trojan NTLS yang sama.
- Perbaikan: `web-portal/create-account` (`emit_links`, Trojan) kini juga mengeluarkan `link_ntls=trojan://<uuid>@<domain>:80?security=none&type=ws&host=<domain>&path=%2Ftrojan-ws#<user>-WS-NTLS`. Tidak ada perubahan di `app.py`: blok hasil buat akun sudah menampilkan `link_ntls` secara generik (juga di teks SALIN AKUN), dan `cekakun` sudah membaca `link_ntls` dari helper `links` — jadi akun Trojan lama pun langsung menampilkan Link NTLS saat dicek ulang, tanpa dibuat ulang. Akun trial Trojan juga ikut dapat link ini karena jalur trial memakai `emit_links` yang sama.
- Menu terminal `menu/addtr` juga menampilkan Link NTLS (variabel `trojanlink2`, di output terminal dan blok TEXT), sejajar dengan VLess (`addvless` sudah punya `vlesslink2` NTLS).
- Diuji lokal: `bash -n` lolos untuk `create-account` dan `addtr`; uji sandbox helper `links trojan` (domain tiruan, DB tiruan) mengeluarkan `link_ntls` port 80 `security=none` path `/trojan-ws` yang benar. Uji konek Trojan lewat SlowDNS di HP tetap harus di VPS (butuh DarkTunnel/HTTP Custom + NS `ns-vip.lotnok.ccwu.cc`).
- Pemasangan di VPS berjalan: v51 sudah mencakup semua isi v50, jadi yang belum pasang v50 bisa langsung pasang v51 (ekstrak ZIP v51 ke /root, lalu `cp /root/vip/web-portal/app.py /usr/local/lib/ns-tunneling-portal/app.py && chmod 644 /usr/local/lib/ns-tunneling-portal/app.py && update-menu && systemctl restart ns-tunneling-portal` — `update-menu` menyegarkan helper dan menu `addtr`). Yang sudah pasang v50 cukup jalankan perintah yang sama dari ZIP v51. Lalu verifikasi: buat akun Trojan di portal (harus muncul Link NTLS port 80) dan `cekakun trojan` menampilkan Link NTLS; di HP, pakai link NTLS itu di profil Trojan + mode DNSTT/SlowDNS seperti VLess kemarin.
- Footer menu kini "NS TUNNELING VIP v51".

## v52 — Link NTLS ketinggalan di menu trialtr (TRIAL TROJAN)
- Laporan pengguna 25 Nov 2026 10:06 WIB (screenshot): setelah pasang v51, buat Trial Trojan lewat menu terminal — output hanya menampilkan Link WS (443 TLS) dan Link GRPC (443 TLS), **Link NTLS (port 80) tidak muncul**. Akar masalah: v51 hanya menambahkan `trojanlink2` ke `addtr` (buat akun biasa) dan helper web, TAPI **lupa `trialtr`** (menu Trial Trojan). `trialtr` mendefinisikan link sendiri (2 blok definisi + 1 blok tampil) dan tidak memakai helper, jadi tidak ikut berubah.
- Perbaikan: `trialtr` ditambah `trojanlink2="trojan://${uuid}@${domain}:80?security=none&type=ws&host=${domain}&path=%2Ftrojan-ws#${user}-WS-NTLS"` di kedua blok definisi (setelah `systemctl restart xray` dan setelah `service cron restart`) + baris tampil `Link NTLS : ${trojanlink2}` di antara Link WS dan Link GRPC. `cektr` tidak perlu diubah (hanya menampilkan statistik akun, bukan link); `cekakun trojan` sudah benar karena memakai helper `links`. Footer menu → v52. ZIP v52: `~/workspace/Paket_ZIP_NS_TUNNELING_VIP_v52.zip`, 146 file, 4.462.076 byte, tautan sampai 27 Nov 2026 10:14 WIB.
- Diuji lokal: `bash -n` trialtr lolos; simulasi dengan nilai screenshot (uuid 75ca39f6-..., domain vip.lotnok.ccwu.cc, user Trial-TR820) menghasilkan Link NTLS `trojan://75ca39f6-...@vip.lotnok.ccwu.cc:80?security=none&type=ws&host=vip.lotnok.ccwu.cc&path=%2Ftrojan-ws#Trial-TR820-WS-NTLS` yang benar.
- Pemasangan di VPS berjalan: yang sudah pasang v51 cukup ekstrak ZIP v52 ke /root lalu jalankan perintah yang sama (`cp /root/vip/web-portal/app.py /usr/local/lib/ns-tunneling-portal/app.py && chmod 644 /usr/local/lib/ns-tunneling-portal/app.py && update-menu && systemctl restart ns-tunneling-portal` — `update-menu` menyegarkan menu `trialtr`). Lalu verifikasi: buat Trial Trojan, Link NTLS port 80 harus muncul di antara Link WS dan Link GRPC.

## v53 — Kuota data member maks 1000 GB (portal web)
- Permintaan pengguna 25 Nov 2026 10:23 WIB: "Di web bagian member buat kuota data nya maksimal 1000".
- Perbaikan (hanya `web-portal/app.py`, admin tetap bebas):
  - Konstanta baru `MEMBER_MAX_QUOTA_GB = 1000`.
  - Form jadi per-peran (`quota_field`, sejajar `ip_field`): member `max="1000" value="1000"` + petunjuk "Member: maksimal 1000 GB."; admin tetap tanpa max, `value="0"`, petunjuk "0 berarti tanpa batas kuota."
  - Penegakan di server (bukan hanya form): di blok member `create_account`, `if quota == 0 or quota > MEMBER_MAX_QUOTA_GB: quota = MEMBER_MAX_QUOTA_GB` — jadi member yang mengisi 0 (tanpa batas) atau di atas 1000, termasuk lewat request langsung, dikunci jadi 1000. Pola ini meniru batas IP v50 (0/lebih dari 2 → 2). Berlaku untuk akun biasa DAN trial (pengecekan sebelum pemanggilan helper).
- Diuji lokal (17/17 lolos, portal uji port 8899 + helper tiruan): form member menampilkan max=1000/value=1000/hint; form admin tanpa max; member SSH kuota 5000 → 1000 GB; member VLess kuota 0 → 1000 GB (bukan "Tanpa batas"); member SSH kuota 500 tetap 500 GB; admin SSH kuota 5000 tetap 5000 GB; admin kuota 0 tetap "Tanpa batas"; member trial SSH kuota 2000 → 1000 GB; DB mencatat memq1=1000 dan admq1=5000.
  - Perangkap uji: cookie sesi portal memakai flag `Secure`, jadi `http.cookiejar` urllib tidak mau mengirimnya lewat HTTP biasa dan login tampak gagal — skrip uji ditulis ulang memakai `http.client` + kelola cookie manual.
- Footer menu → v53. ZIP v53: `~/workspace/Paket_ZIP_NS_TUNNELING_VIP_v53.zip`, 146 file, 4.462.761 byte, tautan sampai 27 Nov 2026 10:27 WIB.
- Pemasangan di VPS berjalan: ekstrak ZIP v53 ke /root lalu perintah yang sama (`cp /root/vip/web-portal/app.py /usr/local/lib/ns-tunneling-portal/app.py && chmod 644 /usr/local/lib/ns-tunneling-portal/app.py && update-menu && systemctl restart ns-tunneling-portal`). Verifikasi: login sebagai member, field kuota menampilkan maks 1000; buat akun dengan kuota 5000 → hasil "1000 GB".

## v54 — Akar masalah VLess/VMess/Trojan/SS lewat SlowDNS: multiplexer tidak kirim header PROXY ke nginx:1010
- Laporan pengguna 25 Nov 2026 15:19–15:24 WIB: VMess trial (Trial-VM176) lewat SlowDNS gagal di dua aplikasi — aplikasi pertama log "VMess + TLS + DNSTT" dan NXDOMAIN, HTTP Custom mentok di "SlowDNS: Menghubungkan ke server" lalu "Gagal memulai tunnel". SSH lewat SlowDNS sendiri pernah berhasil 24 Nov 2026 19:23 WIB.
- Diagnosis lewat log VPS (screenshot pengguna):
  - Service slowdns, slowdns-mux, ns-dnsfwd semua active; dnstt-server dengar di 134.209.97.233:53, mux dengar di 127.0.0.1:10053, ns-dnsfwd di 127.0.0.1:53.
  - Log dnstt-server: sesi/stream terbentuk (query SAMPAI ke server). Log mux: `[Mux] Forwarding HTTP/WS (594 bytes) to Xray/Nginx` berulang — handshake diteruskan, tapi stream langsung `end` lalu sesi diulang.
  - Akun Trial-VM176 ADA dan BELUM kedaluwarsa (config + DB + registri trial, berakhir 2026-11-26, UUID 34adb7ba-...). `error.log` Xray tidak ada penolakan apa pun.
  - **Bukti penentu — `error.log` nginx**: `broken header: "GET /vmess HTTP/1.1" while reading PROXY protocol, client: 127.0.0.1, server: 0.0.0.0:1010` berulang di jam yang sama persis dengan forward mux.
- Akar masalah: server nginx `:1010` memakai `listen 1010 http2 proxy_protocol` (karena HAProxy di depannya mengirim PROXY protocol). Multiplexer yang terhubung LANGSUNG ke 127.0.0.1:1010 (melewati HAProxy) mengirim HTTP polos tanpa header PROXY, sehingga nginx menolaknya sebagai "broken header". Inilah kenapa SSH lewat SlowDNS bisa (ke Dropbear :109, tanpa PROXY protocol) tapi VLess/VMess/Trojan/SS tidak pernah sampai ke Xray. Uji multiplexer lokal 24 Nov 2026 22:11 tidak menangkap ini karena backend ujinya bukan nginx asli dengan proxy_protocol.
- Perbaikan (hanya `slowdns/multiplexer.py`): saat meneruskan HTTP/WS/gRPC ke nginx, multiplexer kini mengawali koneksi dengan header PROXY v1 `PROXY TCP4 127.0.0.1 127.0.0.1 <port-ephemeral> 1010\r\n` (port sumber diambil dari `sockname` koneksi; IP sumber 127.0.0.1 karena IP asli klien ada di dalam terowongan DNSTT). Jalur SSH (Dropbear) TIDAK dikirimi header PROXY. Footer menu → v54.
- Diuji lokal (7/7 lolos, backend tiruan): WS `GET /vmess` → nginx diawali PROXY v1 + diikuti GET; preface gRPC `PRI *` → nginx diawali PROXY v1; banner SSH dan VLess TCP mentah → Dropbear tanpa PROXY. nginx asli tidak tersedia di sandbox, jadi uji ujung-ke-ujung harus di VPS (format header PROXY v1 yang dikirim sudah sesuai spesifikasi yang diterima `proxy_protocol` nginx).
- Pemasangan di VPS berjalan (UPDATE MENU saja TIDAK cukup — multiplexer bukan file menu): ekstrak ZIP v54 ke /root, lalu `cp /root/vip/slowdns/multiplexer.py /etc/slowdns/multiplexer.py && systemctl restart slowdns-mux && systemctl status slowdns-mux`. Lalu coba lagi VMess trial lewat SlowDNS di HTTP Custom memakai **Link NTLS** (port 80). Verifikasi di VPS: `error.log` nginx tidak lagi menampilkan "broken header ... while reading PROXY protocol" saat konek, dan log mux tetap menampilkan forward HTTP/WS.
- **TERKONFIRMASI KONEK LIVE 25 Nov 2026 15:49 WIB** (HTTP Custom, VMess trial Trial-VM176 pakai Link NTLS): log "SlowDNS: Menghubungkan ke server" → "DNS lewat terowongan aktif" → "Mesin SOCKS aktif: BadVPN" → "UDP relay aktif" → "V2Ray: Berhasil terhubung" → "Selamat berselancar" → "Diagnostik UDP OK" → Auto Ping 125–515 ms. Jadi VMess lewat SlowDNS kini BERHASIL; VLess/Trojan/SS memakai jalur multiplexer→nginx yang sama sehingga ikut terbuka.

## v55 — Semua 8 saran web member & admin (25 Nov 2026 21:06 WIB, atas permintaan pengguna "Buatkan semua nya saja")
- **1. Batas masa aktif member maks 30 hari** (`MEMBER_MAX_DAYS = 30`): form member `max="30"` + hint "Member: maksimal 30 hari."; server mengunci hari member >30 jadi 30 (pola sama seperti IP v50 dan kuota v53), berlaku akun biasa; trial tidak kena (sudah 1 hari). Admin tetap bebas sampai 365.
- **2. Status layanan disembunyikan dari member**: kartu "Status Layanan Inti" (pill Xray/Nginx/HAProxy/Dropbear/SSH-WS/Portal/UDP Gateway/SlowDNS) dan kartu "Spesifikasi & RAM" hanya tampil untuk admin. Member hanya melihat statistik akunnya sendiri.
- **3. Member bisa perpanjang akun buatannya**: tombol +Hari (maks 30, server mengunci) muncul di tiap akun member; penegakan kepemilikan di server (perpanjang akun orang lain ditolak "Akun ini bukan milikmu." dan DB tidak berubah). Member tetap tidak bisa Hapus/Reset Kuota/Backup.
- **4. Sisa kuota & pemakaian**: tiap baris akun kini menampilkan "Sisa: X GB · Limit: Y IP" (sisa = limit − terpakai; "Unlimited" bila tanpa batas), di samping "terpakai / limit" yang sudah ada.
- **5. Statistik dashboard**: kartu baru "Mau Kedaluwarsa (7 Hari)" (akun yang berakhir dalam 7 hari; untuk member hanya akunnya); kartu Total Akun admin kini menampilkan jumlah member; member mendapat kartu "Akun Kamu" (jumlah akun buatannya).
- **6. Log aktivitas member**: `portal-activity.json` (100 entri terakhir, 0600) mencatat buat/buat-trial/perpanjang member dan nonaktifkan/aktifkan/hapus-kedaluwarsa oleh admin; admin melihat 20 entri terbaru di seksi "Log Aktivitas Member" (waktu, pelaku, aksi, akun).
- **7. Nonaktifkan member sementara**: kolom "suspended" di `portal-members.json`; tombol Nonaktifkan/Aktifkan per member (admin); member yang dinonaktifkan tidak bisa login ("Akun member ini sedang dinonaktifkan. Hubungi admin.") sampai diaktifkan lagi; akun buatannya tetap ada.
- **8. Hapus akun kedaluwarsa massal**: tombol "Hapus Kedaluwarsa" (admin, dengan konfirmasi) menghapus semua akun yang tanggal berakhirnya sudah lewat dan melaporkan jumlahnya. Implementasi membaca DB langsung (`find_expired_accounts`) karena `do_list` helper otomatis mem-purge akun kedaluwarsa saat listing sehingga pencarian lewat `fetch_accounts()` tidak akan pernah menemukannya.
- **Perbaikan bonus — bug renew SSH di helper**: `do_renew` SSH memakai `{$6 = nd}` padahal tanggal tampil ("24 Jan, 2027") menempati 3 field, sehingga bulan/tahun lama tertinggal (`... 24 Jan, 2027 Dec, 2026`). Kini baris dibangun ulang dari 5 field pertama + tanggal baru.
- Diuji lokal **36/36 lolos** (portal uji + fixture, admin + member): batas hari member 100→30 (admin tetap 100), status layanan tersembunyi dari member, +Hari member (perpanjang sendiri OK, +100 dikunci +30, DB bersih tanpa sisa tanggal lama; perpanjang akun admin ditolak + DB tak berubah), "Sisa:" tampil, statistik admin/member, log aktivitas tercatat, suspend → login 401 → aktifkan → login 303, hapus kedaluwarsa massal (1 akun terhapus), admin renew +100 tetap bebas.
- ZIP v55: 146 file, 4.467.248 byte; footer menu v55. Mencakup semua isi v54.

## v56 — Member VIP, batas khusus, masa aktif member, batas protokol, saldo, ganti password (25 Nov 2026 21:57 WIB, atas permintaan "tambahkan semuanya saja")
- **1. Member VIP vs Biasa**: dua tingkat member. Biasa = batas lama (IP 2, 3 akun, 1000 GB, 30 hari). VIP = IP 5, 10 akun, 5000 GB, 90 hari. Admin memilih tingkat saat tambah member dan bisa mengubahnya lewat "Ubah pengaturan". Tingkat tampil di daftar member (label VIP/Biasa) dan di halaman member.
- **2. Batas khusus per member**: admin bisa mengisi batas sendiri per member (IP, kuota GB, hari, maks akun) — kosong = ikut bawaan tingkat. Batas khusus mengalahkan batas tingkat. Diubah lewat form yang sama ("Ubah pengaturan").
- **3. Masa aktif member**: admin bisa mengisi tanggal berakhir member. Lewat tanggal itu member tidak bisa login ("Masa aktif member ini sudah berakhir.") dan tidak bisa buat akun. Diatur saat tambah/ubah member; kosong = tanpa batas waktu.
- **4. Batas protokol per member**: admin mencentang protokol yang boleh dibuat member itu (SSH/SlowDNS/VLess/VMess/Trojan). Dropdown "Jenis akun" di halaman member hanya menampilkan protokol yang diizinkan; percobaan membuat protokol lain ditolak di server ("tidak diizinkan"). Semua dicentang = semua boleh.
- **5. Saldo / jatah akun member**: admin memberi member jatah sejumlah akun (kosong = tanpa batas). Setiap akun yang berhasil dibuat mengurangi saldo 1; saldo 0 → member tidak bisa buat akun lagi ("Saldo/jatah akun kamu sudah habis.") sampai admin top-up lewat "Ubah pengaturan". Saldo tampil di daftar member dan di halaman member.
- **6. Ganti password**: member bisa ganti password portalnya sendiri (form "Akun Member Kamu" + "Ganti password", perlu password lama). Admin bisa reset password member dari daftar member ("Reset password"); token "ingat saya" lama dicabut saat password berubah.
- **7. (Tambahan) Batas durasi trial member maks 60 menit**: trial member dikunci jadi 60 menit bila diisi lebih; admin tetap sampai 1440 menit.
- Penegakan: semua batas di atas ditegakkan di server (bukan hanya di form) — form member menampilkan batas efektifnya (mis. VIP: hari maks 90, IP maks 5, kuota maks 5000). Member lama (tanpa field baru) otomatis dianggap Biasa, tanpa batas khusus, tanpa masa aktif, semua protokol, saldo tanpa batas.
- Diuji lokal **50/50 lolos** (portal uji + fixture): VIP 100 hari→90, biasa tetap 30, custom 100 hari→60, edit biasa→VIP, member kedaluwarsa login 401 lalu bisa login setelah diperpanjang, dropdown protokol terfilter + buat VLess ditolak + buat SSH OK, saldo 2→buat 2 akun→habis→ditolak→top-up 5→buat lagi OK, ganti password sendiri (baru OK, lama ditolak), admin reset password, trial member 120→60 vs admin 120.
- ZIP v56: 146 file, 4.472.421 byte; footer menu v56. Mencakup semua isi v55.
