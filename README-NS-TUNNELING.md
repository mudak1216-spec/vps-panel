# NS TUNNELING

Paket ini memperbarui banner dan menu terminal, serta menambahkan portal web administrator untuk membuat akun SSH/OpenVPN.

## Portal akun

Setelah installer selesai dan server kembali aktif, buka `https://DOMAIN-ANDA/` (HTTPS port 443, tanpa path). DNS domain harus mengarah ke VPS dan sertifikat TLS harus mencakup domain tersebut. URL lama `https://DOMAIN-ANDA:81/account/` tetap tersedia sebagai jalur kompatibilitas. Kredensial admin dibuat otomatis saat pemasangan dan disimpan di `/etc/ns-tunneling/portal-credentials.txt` dengan izin root-only. Saat pembaruan dari paket sebelumnya, file root lama disalin ke lokasi aktif jika belum ada; salinan lama dapat tertinggal dan tidak diperbarui setelah penggantian kredensial. Pilihan `[22] WEB AKUN PORTAL` pada menu utama menampilkan URL, status layanan, dan kredensial tersebut.

Portal hanya membuat akun SSH/OpenVPN, sesuai alur menu `addssh` yang sudah ada. Akun mengikuti masa aktif, batas IP, kuota, dan database SSH yang dipakai skrip yang ada. Username admin dan kata sandi portal dapat diubah dari bagian **Pengaturan admin** setelah login; masukkan kata sandi saat ini, dan isi kata sandi baru jika ingin menggantinya. Semua sesi portal akan diminta login kembali setelah perubahan. Kredensial aktif tetap disimpan hanya pada file root-only `/etc/ns-tunneling/portal-credentials.txt`; jangan membagikannya kepada pengguna akun VPN.

## Domain NS SlowDNS

Installer tetap meminta domain utama. Saat diminta memasukkan NS SlowDNS, tekan Enter untuk melewatinya. Installer tidak akan mengaktifkan aturan pengalihan DNS atau layanan SlowDNS jika NS dilewati. Setelah instalasi, buka menu utama dan pilih `[05] SLOWDNS MENU`, lalu masukkan domain NS untuk memasang atau memperbarui konfigurasinya.

Pemasangan ulang konfigurasi NS mempertahankan pasangan kunci server yang sudah ada, agar klien SlowDNS yang telah dibuat tidak kehilangan kunci publiknya. Pastikan record DNS untuk NS tersebut diarahkan sesuai konfigurasi VPS di panel DNS Anda.

## File akun publik

File akun yang tetap tersedia pada web root hanya berisi informasi non-rahasia. Password, UUID, kunci, serta tautan koneksi tidak lagi ditulis ke file yang bisa diunduh publik. Administrator tetap melihat detail akun pada keluaran menu atau portal yang memerlukan login.

## Backup dan restore

Backup baru, termasuk arsip yang mencakup `/etc/shadow`, dienkripsi dengan AES-256-CBC/PBKDF2 dan dilindungi pemeriksaan integritas HMAC sebelum diunggah. Kunci pemulihan hanya disimpan di VPS sumber pada `/root/.ns-tunneling-backup-key` dengan izin root-only; salin dan simpan kunci itu di lokasi aman yang terpisah jika backup akan dipulihkan ke VPS lain. Kunci tidak dikirim bersama tautan arsip.

Menu Restore menerima arsip terenkripsi baru dan tetap dapat membaca backup ZIP lama, dengan peringatan bahwa arsip lama tidak dienkripsi.

## Keamanan dan operasional

Portal berjalan sebagai `www-data` hanya pada `127.0.0.1:8188`; HTTPS publik di port 443 diterminasi HAProxy lalu rute domain utama `/` diteruskan melalui Nginx ke portal. Jalur lama Nginx port 81 tetap dipertahankan. Login memakai kata sandi acak, hash PBKDF2, sesi berumur 30 menit, token CSRF, dan pembatasan percobaan login. Pembuatan akun dan perubahan kredensial diteruskan ke helper root terpisah dengan validasi; perubahan admin memerlukan kata sandi saat ini.

Kunci privat TLS disetel agar hanya root dan grup layanan Xray yang dapat membacanya; file PEM gabungan HAProxy dibatasi untuk root. Installer mengambil skrip resmi Xray, memeriksa hasil instalasi `/usr/local/bin/xray`, dan menghentikan pemasangan jika biner tidak valid. Pastikan DNS domain pada sertifikat mengarah ke VPS dan TCP port 443 dapat dijangkau. Installer tetap menyiapkan layanan VPN yang ada; ia tidak menghapus isi `/root`.
