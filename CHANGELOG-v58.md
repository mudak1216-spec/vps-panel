# NS TUNNELING VIP v58 — Changelog

## v58.6 — Akun Xray menampilkan NS Xray + pubkey di cekakun (2026-12-09)

Alasan: di `cekakun` untuk VMess/VLESS/Trojan, info SlowDNS tidak tampil sebagai baris "NS Xray" + "Pub Key" — hanya ada SlowDNS Link (base64) di bawah — padahal datanya sudah tersedia lewat helper `ns-slowdns-display` (NSD_XRAY + NSD_PUB). Di `cekakun`, baris NS + pubkey + seksi 3-path hanya dicetak bila proto == "slowdns". Perbaikan ini menambahkan baris yang sama untuk ketiga proto Xray; pembuatan akun (addws/addvless/addtr) sudah mencetak seksi 3-path "NS Xray" + pubkey sejak v58.5 (dibuktikan sim-test) dan tidak diubah. Pubkey yang tampil adalah pubkey dnstt yang SAMA dengan NS 1FTunnel (bukan kunci terpisah). Bila SlowDNS belum terpasang, baris tidak dicetak sama sekali (tanpa "-").

- `menu/cekakun`: blok baru untuk vmess/vless/trojan — "NS Xray" (NSD_XRAY) + "Pub Key" dengan pubkey 64-hex di baris sendiri, gaya yang sama seperti cabang slowdns ("NS 1FTunnel"); masing-masing baris hanya dicetak bila nilainya ada. Cabang ssh/slowdns, seksi 3-path, Ports & Spec, parser block, SlowDNS Link, SSH Link, dan trial scripts tidak diubah.
- Update untuk panel yang sudah terpasang: `update-xray-display-v58.6.zip` (patch-only: backup + pasang `cekakun` baru + verifikasi, tanpa setup.sh, tanpa restart service). Full zip `vps-panel-v58.6.zip` HANYA untuk VPS baru/kosong — jangan jalankan setup.sh di atas panel yang sudah ada.
- Batas: belum dijalankan di VPS asli (hanya mirror test + sim-test fake-root).

## v58.5 — SlowDNS merged: alur + struktur standalone v9.9 (2026-12-08)

Alasan: panel v11 memakai DUA dnstt (lama + 1FTunnel) + dispatcher UDP :53, tunnel domain diketik manual di menu [23] opsi 1, dan domain Xray/HC diturunkan jadi `nsx.<parent>`/`slow.<parent>` -- TIDAK cocok dengan nama random auto-pointing (`ns-xxxx`/`nsx-xxxx`) sehingga NS 1FTunnel dan NS Xray tidak terpasang. Revisi ini menggabungkan alur + struktur SlowDNS standalone v9.9 ke panel: SATU dnstt sc-fast25 bind `:5300` semua interface (3 jalur SSH + Xray + HC), SATU kunci (kunci lama dipakai ulang supaya akun lama tetap jalan), 4 nama random (Host + `ns-xxxx` + `slow-xxxx` + `nsx-xxxx`), satu form + ringkasan + konfirmasi di awal, auto-pointing di AKHIR sebagai pilihan 1 Manual / 2 Auto-pointing. Menu [23] dihapus, fungsinya pindah ke menu [05]. Dirilis sebagai zip `vps-panel-v58.5.zip` (menggantikan build background-pass 2026-11-30 yang belum diserahkan); nomor changelog mengikuti urutan isi tree ini (v58.3 speedtest + v58.4 1FTunnel sudah masuk). Detail lengkap di `MERGE_NOTES.md`. Footer tetap "NS TUNNELING VIP v58". Perbaikan 2026-12-08 ~14:50 WIB (sebelum instal sukses pertama, nomor tetap v58.5): pola cek listen `:5300` diubah dari `"0.0.0.0:5300"` ke pola yang cocok dengan format `ss` asli `*:5300` — updater pertama di Linode gagal palsu di cek ini walau service sudah jalan dan kunci lama diterima. Perbaikan 2026-12-08 ~15:05 WIB (nomor tetap v58.5): tampilan akun dirapikan — label atas `NS SlowDNS` menjadi `NS 1FTunnel`, pubkey 64-hex dicetak di baris sendiri supaya tidak membungkus melewati tepi kotak; kotak atas tetap ada.

- `slowdns-merged/`: installer inti `install-slowdns-merged` (install/render-units/auto-point/status, fungsi Cloudflare dari standalone), `cf-lib.sh`, template unit `slowdns.service` / `slowdns-hc.service` / `slowdns-rules.service`, `ns-slowdns-rules-apply` (REDIRECT `:53 -> :5300`, chain `SLOWDNS_MERGED`), binary dnstt sc-fast25 amd64/arm64 + `slowdns-hc` + `SHA256SUMS` (hash terverifikasi OK), `BINARIES-README.txt`.
- `update-slowdns-merged.sh`: jalur update untuk VPS yang sudah terinstal v58.2+v11 (backup ke `/root/slowdns-merge-backup-<timestamp>/`, kunci lama dipakai ulang, 4 file domain ditulis dari nama yang sudah ada/baru, hapus unit v11 + dispatcher, verifikasi `ss` + `systemctl`, cetak info koneksi, tawar reboot default Tidak). Ada juga sebagai zip update terpisah.
- `setup.sh`: form 4 domain (`input_domain_ns`/`pasang_domain`), `ssh_slow()` merged, MENU_FILES tanpa `m-slowdns-1ftunnel`; kontrak NS Installer: file `/root/ns-installer-domains` (0600, `HOST`/`NS_TUNNEL`/`NS_HC`/`NS_XRAY`), env `NS_MERGED_TUNNEL`/`NS_MERGED_HC`/`NS_MERGED_XRAY` (+ legacy `DOMAIN_VIP`/`NS_VIP`), stdin 4 baris (Host, NS tunnel, NS HC, NS Xray); prioritas env > file kontrak > stdin > prompt interaktif.
- `menu/m-slowdns`: satu menu SlowDNS (opsi 1-9 akun, 10 konfigurasi 3 domain, 11 cek akun, 12 pasang domain, 13 info koneksi, 14 status/restart, 15 auto-pointing, 16 toggle App Lock). `menu/menu`: entri [23] dihapus. `menu/m-slowdns-1ftunnel`, `slowdns-1ftunnel/`, `slowdns/dnstt-server`, `slowdns/nameserver`, `slowdns/slowdns-net-hook`, template `slowdns/slowdns.service` lama, `update-1ftunnel-slowdns.sh` + zip v6-v11: DIHAPUS.
- `menu/ns-slowdns-display`: helper tampilan bersama (3-path + parser + ports + footer, brand NS TUNNELING VIP; 2 pubkey: dnstt + HC relay; NS Xray memakai pubkey dnstt yang sama dengan tunnel). Dipakai `addssh`, `addslowdns`, `trialslowdns`, `cekakun`, `addvless`, `addws`, `addtr` -- semua pembuatan akun kini menampilkan info NS SlowDNS lengkap (Host, NS 1FTunnel/HC/Xray, pubkey, parser, ports, masa aktif, footer). `web-portal/create-account`: `xray_ns`/`ft_pub` ke path merged (fallback v11); portal API tidak disentuh.
- `menu/pasangdomain`: ditulis ulang ke skema 4 domain (7 record: A Host + A/NS x 3, NS -> Host VPS), tawar pasang SlowDNS merged langsung.
- `media/ns-dns53-apply`: JANGAN hapus REDIRECT `:53 -> :5300` bila marker `/etc/slowdns/merged` ada. `media/cek-browsing`: hop 1 + 6c disesuaikan ke struktur merged.
- Perbaikan saat verifikasi: pola grep verifikasi REDIRECT (`dport 53.*redir.*5300` di PREROUTING) tidak pernah cocok -- iptables mencetak `REDIRECT` huruf besar dan aturannya tinggal di chain `SLOWDNS_MERGED`, bukan di PREROUTING langsung. Updater + status installer kini memeriksa chain + jump PREROUTING.
- Perbaikan saat verifikasi (sim-test fake-root): `install-slowdns-merged` menghitung `LIB_DIR` dari lokasi script -- saat terpasang di `/usr/local/sbin`, binary/template dicari di `/usr/local/sbin` dan installer gagal. Kini fallback ke `/usr/local/lib/ns-tunneling/slowdns-merged` bila `SHA256SUMS` tidak ada di sebelah script (override env `NS_MERGED_LIB_DIR`).
- Batas: belum dites di VPS/HP asli (hanya `bash -n` + sim-test fake-root). Pertanyaan terbuka: apakah kunci lama (dari dnstt lama) diterima sc-fast25 -- updater/installer membuktikannya saat service pertama start (`ss :5300` + `systemctl is-active`); bila gagal, laporkan, jangan diam-diam buat kunci baru.

## v58.4 — SlowDNS 1FTunnel kedua, berdampingan dengan SlowDNS lama (2026-12-05)

Alasan: SlowDNS panel (dnstt biasa) tidak konek di 1FTunnel 0.7.22+, padahal akun lain konek — klien 1FTunnel memakai handshake khusus + tipe record ekstra yang hanya ada di server patch 1FORCR sc-fast22. Revisi ini menambah server SlowDNS kedua (dnstt + 1FORCR sc-fast22) TANPA menghapus SlowDNS lama: keduanya berbagi akun SSH dan multiplexer yang sama, dan port UDP 53 dibagi oleh dispatcher baru yang membaca QNAME. Detail lengkap di `CHANGELOG-1FTUNNEL-SLOWDNS.md`; pemasangan lewat `update-1ftunnel-slowdns.zip` lalu menu utama [23] SLOWDNS 1FTUNNEL. Footer tetap "NS TUNNELING VIP v58".

- `slowdns-1ftunnel/`: dispatcher UDP :53 (`slowdns-dispatch.py` + unit), unit `dnstt-1ftunnel.service` (dengar 127.0.0.1:5300, upstream mux 127.0.0.1:10053), template `slowdns.service.dispatch` (SlowDNS lama pindah ke 127.0.0.1:5301), installer on-demand `install-1ftunnel-slowdns` (verifikasi sha256 binary dulu, kunci dibuat sekali saja, restart berurutan + verifikasi `ss`), `SHA256SUMS`.
- `menu/m-slowdns-1ftunnel`: menu baru (pasang/konfigurasi, info koneksi, status/restart, toggle App Lock, cek akun via `cekakun slowdns`); akun tetap dibuat di menu [05].
- `menu/menu`: entri baru [23] SLOWDNS 1FTUNNEL (nomor lain tidak digeser); `menu/update-menu` + `setup.sh`: `m-slowdns-1ftunnel` ditambah ke MENU_FILES.
- Batas: binary dnstt-1ftunnel TIDAK dibundel dalam zip ini (lihat `slowdns-1ftunnel/BINARIES-README.txt`); di VPS jawa DNS publiknya masih rusak (SERVFAIL) sehingga SlowDNS 1FTunnel di sana tidak akan bisa di-resolve sampai DNS diperbaiki; belum dites di HP/VPS asli.

## v58.3 — Speedtest pindah ke arsip resmi Ookla (2026-11-30)

Alasan: pemasangan Speedtest stuk tanpa kabar, lalu log `apt-get update` menunjukkan repo packagecloud Ookla mengembalikan `404 Not Found` untuk Ubuntu 24.04 (noble) — repo itu memang tidak punya paket `speedtest` untuk noble, jadi `apt-get install speedtest` tidak akan pernah berhasil di VPS ini. Revisi ini mengganti cara pasang ke arsip resmi Ookla (tarball, teruji di Ubuntu 24.04, versi 1.2.0.84) dan menghapus file repo mati supaya `apt-get update` tidak lagi error 404. Footer tetap "NS TUNNELING VIP v58".

- `menu/speedtest`: pemasangan dari tarball resmi `https://install.speedtest.net/app/cli/ookla-speedtest-1.2.0-linux-<arch>.tgz` (x86_64/aarch64 otomatis) ke `/usr/local/bin/speedtest`; file repo `ookla_speedtest-cli.list` dihapus + `apt-get update` sekali; progres 0/5–4/5 terlihat, tiap perintah dibatasi timeout (60/120 dtk), cek kunci apt di awal, 20 baris log ditampilkan bila gagal.
- `setup.sh` `install_speedtest_ookla()`: cara pasang yang sama (tarball + timeout + hapus repo mati); instalasi tidak lagi berhenti di langkah Speedtest — bila unduhan gagal, lanjut ke langkah berikut dengan pesan peringatan.
- Catatan: binary dari tarball tidak diperbarui otomatis oleh apt; bila Ookla merilis versi baru, ulangi dengan nama file baru dari halaman Speedtest CLI.

## v58.2 — Instal ulang aman, hitungan disamakan, detail Hysteria, audit penuh (2026-11-30)

Alasan: menu menampilkan SSH:7 tapi `cekakun ssh` bilang "Belum ada akun SSH" — menu menghitung dari /etc/passwd sedangkan cekakun membaca /etc/ssh/.ssh.db; jejak di VPS (uptime 29 menit, VMESS/VLESS/TROJAN/SS:0, SLOWDNS:2, HY:2) menunjukkan setup.sh penuh pernah dijalankan ulang dan menghapus semua DB + config.json tanpa restore. Revisi ini membuat instal ulang memulihkan akun secara otomatis, menyamakan sumber hitungan, melengkapi detail akun Hysteria, menambah helper pemulihan backup, dan mengaudit penuh semua script yang tersisa. Footer tetap "NS TUNNELING VIP v58".

### A. setup.sh aman instal ulang
- `make_folder_xray`: backup diperluas ke 10 file (+ config/DB Hysteria + portal.json + portal-credentials.txt), nama folder diberi `-$$` anti-tabrakan, path disimpan di `NS_RESTORE_BACKUP` dan dicetak. Tanpa `--fresh`, DB **tidak** dihapus dan dipulihkan dari backup; dengan `--fresh`, perilaku lama (hapus DB). Blok touch/header DB dibuat kondisional (tidak ada header ganda di DB yang dipertahankan).
- Baru: `restore_xray_config()` dipanggil di akhir `install_xray` (setelah template menimpa config.json) — config lama dipulihkan otomatis.
- `install_hysteria2` tiga cabang: config+DB ada → dipertahankan; hanya config → DB dibangun ulang dari password config; hanya DB/tidak ada → config dari template dengan password DB atau seed acak baru, DB tidak pernah ditimpa. `--fresh` hanya menghapus DB Xray/SSH; Hysteria tidak pernah ditimpa.
- Flag baru: `--fresh` (instal benar-benar baru) dan `--help`; tanpa flag = aman (default). Argumen tak dikenal → exit 2.
- Teruji sandbox (fungsi asli diekstrak verbatim, stub systemctl/curl): 5/5 skenario lolos — tanpa `--fresh` (DB + config.json + Hysteria byte-identik, backup 10 file, instal Hysteria kedua tidak mengubah apa-apa), `--fresh` (DB header-only, config = template, seed Hysteria baru cocok config+DB), hanya-config, hanya-DB, tidak-ada. Alur `instal()` penuh tidak bisa disimulasikan tanpa VPS asli (butuh apt, systemd, acme, reboot).

### B. Hitungan menu disamakan dengan cekakun
- `menu/menu`: SSH dihitung dari baris `#ssh#` di /etc/ssh/.ssh.db dikurangi penanda SlowDNS; SLOWDNS dari baris `#ssh#` yang ada di slowdns-users; VLESS/VMESS/TROJAN dari `^### ` di `.db` masing-masing; SS dari `^### ` di .shadowsocks.db; HY tetap dari .hysteria.db. Semua hitungan kini memakai sumber yang sama dengan cekakun/helper.
- `menu/cekakun`: bila DB kosong tapi ada user sistem (UID≥1000), tampil pesan bantuan yang jelas (N akun sistem tidak ada di database — kemungkinan database terhapus saat instal ulang — pulihkan dari /root/ns-tunneling-db-backup-*/ via menu [09] BACKUP/RESTORE → restore-backup), bukan sekadar "Belum ada akun".

### C. Detail akun Hysteria
- `menu/cekakun`: picker baru `[7] Hysteria2`, cabang proto, back_to_menu → m-hy, parsing kunci bare `link=`, detail lewat helper `links` — tampil Host/Username/Password/Berakhir/Batas IP/Kuota + link `hysteria2://` (kuota dari /etc/hysteria/&lt;user&gt; dalam byte, batas IP dari /etc/kyt/limit/hysteria/ip/&lt;user&gt; bila ada).
- `menu/cekhy`: daftar + status service dipertahankan; lalu tanya username dan tampilkan kartu detail lengkap yang sama (baca DB langsung, tanpa tergantung helper). Semua exit kembali ke m-hy (dulu ke menu).

### D. Audit penuh — web-portal / slowdns / media (20 perbaikan)
| File | Bug | Perbaikan |
|---|---|---|
| `web-portal/app.py` | `parse_qs max_num_fields=16` — form tambah/edit member punya 17–18 field, selalu 400 bila semua protokol dicentang | Batas → 32 |
| `web-portal/app.py` | 6 fungsi `save_*` menulis JSON langsung (torn write → member/token hilang) | `_atomic_write_json()` (mkstemp + os.replace, chmod 0600), tetap di bawah `state_lock` |
| `web-portal/app.py` | `find_expired_accounts` tidak pernah menghapus trial menit (hanya tanggal DB) | Scan registry trial-expire (epoch ≤ now) |
| `web-portal/app.py` | `send_bytes` tanpa `X-Content-Type-Options` | Tambah `nosniff` |
| `web-portal/create-account` | `sed /\buser\b/d` di DB Xray bisa menghapus baris user lain (segmen UUID dipisah "-") | awk berjangkar kolom (`$1=="###" && $2==u`), sama seperti jalur SS/Hysteria |
| `web-portal/create-account` | `trial_epoch`/`trial_forget` pakai glob/regex tak berjangkar (`*?[]` di username cocok baris lain) | Perbandingan `==` eksak + awk |
| `web-portal/create-account` | `extend_expiry` mati diam-diam di bawah `set -e` untuk akun kedaluwarsa (`date -d "+-N days"` gagal) | Sisa hari dijepit ke 0, tanggal divalidasi |
| `web-portal/create-account` | Cek duplikat sebelum `flock` (dua create bersamaan bisa sama-sama lolos) | Cek ulang segera setelah `flock -x 9` (SS, Hysteria, Xray) |
| `web-portal/create-account` | `do_backup` tidak menyertakan `ns-tunneling/slowdns-users` (restore kehilangan penanda SlowDNS) | Ditambahkan |
| `media/shadowsocks` | `exp` berisi array SEMUA username (bukan tanggal) — akun SS kehabisan kuota tidak pernah dihapus | `exp` dari marker `#!#` user itu (`sort -u \| head -n 1`) |
| `media/shadowsocks` | Hanya menghapus `sodosokws-$user.txt`, bukan `sodosokgrpc-$user.txt` | Keduanya dihapus |
| `media/tunnel` | Case hapus trial tidak mengenal `ss\|hysteria` (create-account menjadwalkan `tunnel $proto $user` untuk semua trial) | Ditambahkan |
| `media/vless` | Hapus DB pakai tag config `#&` (tag DB adalah `###`); `exp` tanpa `head -n 1` | Tag `###` + `head -n 1` |
| `media/trojan` | Hapus DB pakai tag `#!` (tag DB `###`); `grep '^#!'` ikut menangkap baris SS `#!#`; `exp` tanpa `head -n 1` | Tag `###`, pola `'^#! '`, `head -n 1` |
| `media/ipserver` | Aturan iptables REDIRECT:53→:5300 + ACCEPT:5300 tersimpan (arsitektur v48; v49 SlowDNS langsung :53) | Aturan dihapus; guard `interface` kosong |
| `media/limit-ip` | `grep "$user"` tanpa `-w` menghitung IP user lain (test vs test123 → hapus akun salah) | `grep -w`; baris exp + `head -n 1` |
| `media/vless`, `media/trojan`, `media/shadowsocks` | Typo path `/etc/funny/limit/...` (file limit-IP tidak pernah dihapus saat hapus kuota) | → `/etc/kyt/limit/...` |
| `media/ns-onering-bridge` | `read_ws_frame` memakai panjang header tanpa batas (hang/OOM); shebang ganda | Batas frame 16 MB; shebang ganda dihapus |

### D. Audit penuh — menu/ (32 perbaikan)
| File | Bug | Perbaikan |
|---|---|---|
| `menu/addvless`, `addws`, `addtr` | Cek duplikat `== '1'` tidak pernah benar (tiap akun cocok 4 baris); tanpa validasi masa aktif/kuota/IP; tanpa cek marker; restart xray tidak dicek; cleanup DB `\b` bisa menghapus user lain | Pola `addss`: hitung berjangkar (`!= '0'`), validasi (hari 1–365, kuota 0–100000, IP 0–1000), cek marker dulu, restart dicek + rollback, cleanup DB pakai awk |
| `menu/addss` | Cleanup DB `\b` (kelas bug yang sama dengan A9) | awk berjangkar |
| `menu/delvless`, `delws`, `deltr` | `NUMBER_OF_CLIENTS`/list tanpa guard; username tanpa validasi; `exp` multi-baris; `delvless` tidak pernah cocok tag DB (`#&` vs `###`); hapus DB bisa mengosongkan file (pola sed range tanpa batas); file kuota/IP ditulis sebelum akun dipastikan ada | Guard + validasi + `sort -u \| head -n 1` + "Akun tidak ditemukan" + hapus DB satu baris berjangkar + tulis file limit hanya setelah akun dipastikan ada + restart dicek |
| `menu/renewvless`, `renewws`, `renewtr` | Masalah yang sama + DB tidak diperbarui saat renew + baris `/root/akun/...` mati + `>>` append (bukan overwrite) untuk file limit | Pola `renewss`: validasi, sed config berjangkar, DB diperbarui via awk, hapus baris mati, `>` overwrite |
| `menu/trial` (SSH) | `masaaktif` tidak pernah di-set (hanya `hari="1"`); baris DB salah format (`### Login` kosong); blok `c`/`d` mati menulis file kuota kosong; tanpa cek duplikat Trial-XXXX; `pup` tanpa validasi; useradd/passwd tanpa quote | `masaaktif=1`, validasi pup 1–1440, loop duplikat ≤10x (pola trialss), format DB `#ssh# user pass 0 0 expe`, blok mati dihapus, quote |
| `menu/trialvless`, `menu/trialtr` | Baris DB `#&` (vless) tidak dikenal cekakun/xp; "Menit" diklaim tapi trial-expire/`at` tidak pernah dicatat (akun hidup 1 hari); tanpa cek duplikat/marker/restart | Tag DB `###`, validasi pup, catat trial-expire + `at tunnel <proto>`, loop duplikat ≤10x, cek marker, restart dicek + rollback |
| `menu/trialws`, `menu/trialslowdns` | `pup` tanpa validasi; trialws tanpa cek duplikat Trial-VM + kolom kuota/IP DB kosong | Validasi pup 1–1440; trialws: loop duplikat + DB `${Quota} ${iplimit}` |
| `menu/delexp` | `/usr/local/bin/alluser` + `deleteduser` append-only, membesar selamanya (duplikat tiap run) | Dikosongkan sekali di awal run |
| `menu/tendang` | `userdel -f $user` di awal (user masih kosong) dan di akhir (user TERAKHIR dari loop /etc/passwd — user tak bersalah ikut terhapus); tanpa log auth, `cat $LOG` membaca stdin (menggantung) | Semua `userdel` dihapus (tendang hanya kill sesi + catat); default OS=0 + LOG file kosong; validasi MAX |
| `menu/asu` | Baris terakhir memanggil `asu` yang tidak ada; update DB menulis $exp/$uuid/$iplimit yang tidak pernah diisi (baris rusak) + kuota dalam byte (DB memakai GB); kuota tanpa batas atas; user tanpa validasi | Panggil `change_vmess_quota`; baca baris DB lama, ubah hanya kolom kuota (GB); batas ≤100000; validasi user + cek akun di DB; tampilkan daftar akun dulu |
| `menu/m-vmess` | `userws()`: config 2 baris/user vs DB 1 baris — UUID/exp baris ke-N salah untuk pilihan ≥3, daftar ganda, hitungan 2x; `CLIENT_NUMBER` kosong → noise stderr; `editlimit()` menulis ke `/etc/vmess/limit-ip/` yang tidak dibaca apa-apa | Hitung + tampilkan user unik (`sort -u`); UUID/exp dicari berdasarkan username; `${CLIENT_NUMBER:-0}`; editlimit menulis ke `/etc/kyt/limit/vmess/ip/` + validasi IP + cek akun |
| `menu/autokill` | Cron `/usr/sbin/tendang` (salah — menu terpasang di /usr/local/sbin/); `max` tanpa validasi; `rm -rf /root/log-limit.txt` di awal menghapus riwayat tiap buka menu; opsi 3 `read …menu` menyatu (tidak kembali ke menu); opsi 5 tanpa case | Path diperbaiki; validasi max 1–100; reset log pindah ke opsi 4 (off); newline diperbaiki; case `5)` → menu; `grep -c` + `2>/dev/null` |
| `menu/addssh` | Tanpa cek duplikat/validasi; useradd gagal tapi script jalan terus dan MERESET password + masa aktif akun lama; file limit ditulis sebelum useradd | Validasi (username, password non-kosong, IP 0–1000, kuota 0–100000, hari 1–365); tolak bila `id` sudah ada; cek sukses useradd; file limit setelah useradd; cleanup DB awk |
| `menu/renewssh` | `egrep "^$User"` tanpa `:` — renew `ali` lolos bila `alice` ada lalu usermod gagal diam-diam tapi layar klaim sukses; perpanjang dari HARI INI (sisa hari hilang); `passwd $User` dengan `$Pass` yang tidak pernah di-set | Cek `^${User}:` + validasi regex; hari 1–365; dasar = max(tanggal lama, hari ini) + hari; baris passwd mati dihapus; quote |
| `menu/cekws`, `cekvless`, `cektr` | Mekanisme `/tmp/other.txt` mati (sed multi-baris selalu gagal, file tidak pernah ditampilkan); grep tak berjangkar (`###`/`#&`/`^#!` ikut menangkap SS); `cat` tanpa `2>/dev/null` | Mekanisme dihapus; grep `^### ` / `^#& ` / `^#! `; `2>/dev/null` |
| `menu/addhost`, `menu/fixcert` | `pasang_ssl`: sertifikat dihapus SEBELUM diterbitkan (bila acme gagal, VPS tanpa cert); `systemctl stop $STOPWEBSERVER` tanpa quote/cek; unduhan acme.sh tanpa cek; domain tanpa penjaga/quote | Domain divalidasi dulu; stop hanya bila non-kosong; curl dicek; `--issue` dicek; sertifikat lama dihapus SETELAH sertifikat baru terbit |
| `menu/addhost` (`pasang_domain`) + `menu/pasangdomain` | Domain tanpa validasi (dipakai di URL Cloudflare + ditulis ke /etc/xray/domain) | Validasi hostname regex (loop) |
| `menu/m-system` | `asu()`: domain tanpa validasi merusak sed `s/xxx/.../g`; `hapus()`: `rm config.json` tanpa konfirmasi; `ngik()`/`cok()`: fetch gagal diabaikan setelah config lama dihapus | Validasi domain; `hapus()` konfirmasi ketik YA + DB Xray ikut dibersihkan (agar tidak ada akun hantu) + verifikasi fetch sebelum restart; `fetch_m` kini verifikasi file hasil (`-s`) dan pemanggil membatalkan bila gagal |
| `menu/lock`, `menu/unlock` | Hasil `egrep` diabaikan — passwd -l/-u tetap jalan untuk user tak ada lalu klaim sukses; loop daftar berisik bila ID kosong | Validasi regex + `getent passwd` sebelum passwd; `${ID:-0}` + quote |
| `menu/delssh` | `rm ssh-${selected_Login}.txt` (variabel tak pernah di-set) di DALAM loop daftar; cabang hapus tidak membersihkan DB/kuota/IP-limit; `userdel` tanpa `--force`/quote; sed slowdns-users tanpa validasi (injeksi regex) | Baris stray dihapus; hapus `ssh-<user>.txt` di cabang hapus; bersihkan DB + kuota + IP-limit + penanda SlowDNS (grep -vxF); `userdel --force` + quote |
| `menu/clearlog` | Glob `find -name *.log` mengembang di CWD; `echo > $log` tanpa quote; memanggil `notif_clearlog` yang tidak ada; tidak kembali ke menu | Glob dikutip; `"$log"`; pemanggilan mati dihapus; kembali ke menu |
| `menu/clearcache` | Memanggil `green` yang tidak ada; fungsi notif hanya membangun TEXT yang tidak pernah dikirim | Fungsi + pemanggilan mati dihapus |
| `menu/cekssh` | Tanpa log auth, `cat $LOG` membaca stdin (menggantung); dicek `/var/log/secure` tapi dipakai `/var/log/secure.log`; `ps aux \| grep` menangkap proses grep sendiri | Default LOG file kosong + path diperbaiki; `grep -v grep` |
| `menu/xp` | Bila satu user punya tanggal berbeda di WS vs gRPC, hapus berbasis `$exp` (head -n 1) hanya menghapus satu blok — sisanya hantu; baris sed ganda redundan | Satu range sed berjangkar tanpa `$exp` per user (menghapus semua blok user itu) |
| `menu/update-menu` | `set -e` membatalkan update di tengah jalan bila satu cp/wget gagal (menu setengah ter-update, tanpa ringkasan) | `set -e` dihapus; kegagalan dikumpulkan ke `$FAILED` dan dilaporkan di akhir; `MENU_FILES` kini mencakup `restore-backup` |
| `menu/autobackup` | `start()` append blok cron tiap kali (entri ganda menumpuk); `stop()`: sed pola regex dengan email tak tervalidasi; `exit 0` tanpa kembali ke menu | Guard `grep -q` sebelum append; hapus email pakai `grep -vxF` + guard kosong; `start()`/`stop()` kembali ke menu; `testemail()` tidak lagi memanggil `start()` (yang akan melompat ke menu) |
| `menu/limitspeed` | `down`/`up` tanpa validasi → wondershaper gagal diam-diam tapi `/home/limit` tetap ditulis "start" (status ON palsu); `$NIC`/`$down`/`$up` tanpa quote; `cek` tanpa `2>/dev/null` | Validasi numerik 1–10000000 Kbps; "start" hanya bila wondershaper sukses; quote; `2>/dev/null` |
| `menu/delexpslowdns` | Loop membaca marker sementara helper `delete` menulis ulang marker yang sama — user berikutnya bisa terlewat | Snapshot `mapfile` dulu, loop dari array |
| `menu/kacuk` | Typo `/tmp/login-udp-db1.txtt` (filter kedua tidak pernah jalan); `sed -i "d"` sebagai truncate; titik IP tidak di-escape di grep; tidak kembali ke menu | Nama file diperbaiki; `: > file`; escape titik; kembali ke menu |
| `menu/member` (+ loop daftar delssh/renewssh/lock/unlock) | `[[ $ID -ge 1000]]` dengan ID kosong (nobody) → noise stderr tiap run | `${ID:-0}` + quote `$AKUN` |
| `menu/ceklimslowdns` | `grep -w -F -f "$MARKER"` cocok semua baris bila marker punya baris kosong | Marker disaring baris kosong dulu (file temp) |

**Dicek, tidak diubah (keputusan):** `menu/kontol`, `menu/udepe` — TIDAK disentuh sama sekali (pemeriksaan keamanan gagal pada hasil baca; butuh keputusan user terpisah). `setup.sh` bagian cron `limit_ip` + `media/limmit` — TIDAK disentuh (pemeriksaan yang sama; masalah cron mati dilaporkan di bawah, menunggu keputusan). `pasangdomain`: inkonsistensi tampilan NS dicek — `/etc/xray/dns` berisi domain SlowDNS (`slow-*.`) sedangkan `/etc/slowdns/nsdomain` berisi nameserver (`ns-*.`); keduanya nilai berbeda yang benar, bukan bug — tidak diubah. `m-system hapus()`: diputuskan DB ikut dibersihkan (lihat tabel). Sisa audit v58 yang sengaja tidak diperbaiki: jendela deteksi limit-ip ~1 detik, `send_log()` yang tidak pernah mengirim (butuh token+chat-id), race pembuatan member di app.py (sudah dimitigasi rotasi CSRF), `limmit` chmod terlalu luas, `int(os.environ...)` tanpa validasi (localhost-only), fallback binary GitHub slowdns, handler gRPC mati di config haproxy, `do_list` restart xray per akun kedaluwarsa (tidak efisien tapi benar), kode mati `if [ $MYIP = $MYIP ]` di limitspeed.

### E. Helper pemulihan akun
- Baru: `menu/restore-backup` (342 baris) — daftar folder `/root/ns-tunneling-db-backup-*/` (terbaru dulu, tanpa `*-before-restore-*`) dengan tanggal/ukuran/isi; pilih nomor atau nama, 0 = batal; ringkasan jumlah akun per DB; validasi SEBELUM menulis (config.json harus JSON valid, .db tidak kosong — gagal → batal, tidak ada yang berubah); backup kondisi saat ini dulu ke `/root/ns-tunneling-db-backup-before-restore-<waktu>/`; konfirmasi eksplisit y/Y; tulis atomik (`.tmp.$$` + `mv`) di bawah flock; restart xray bila config.json dipulihkan, hysteria-server bila file Hysteria dipulihkan; ringkasan hasil + kembali ke menu-backup. 8 file dipulihkan: 6 dari backup setup.sh + `.hysteria.db` + `config.yaml`.
- `menu/menu-backup`: opsi baru `[5] Pulihkan Akun (Backup Instal Ulang)` → `restore-backup`; opsi `[2] Restore Data` tidak diubah.
- `setup.sh` + `menu/update-menu`: `MENU_FILES` kini mencakup `restore-backup` (agar ikut tersalin saat instal/update).

### F. Upgrade
- Script `upgrade-v58.2.sh` (di samping `upgrade-v58.1.sh`): salinan upgrade-v58.1.sh dengan pesan diperbarui ke v58.2; daftar salin mencakup `cekakun`, `cekhy`, `create-account`, `menu`, `restore-backup` (dan semua file menu lain). Logika upgrade sama (backup pengaman → salin file → restart portal → instal Hysteria2 bila belum ada, tanpa menimpa config/DB yang sudah ada).

### Batasan yang masih berlaku
- Belum dites di VPS asli: instal ulang + restore otomatis, restore-backup, cekakun/cekhy Hysteria, semua perbaikan audit menu/web — semua verifikasi di bawah ini memakai data palsu + stub di VM.
- Cron `limit_ip` masih mati (ditemukan saat audit, TIDAK diperbaiki di v58.2): setup.sh menulis `/etc/cron.d/limit_ip` → `/usr/local/sbin/limit-ip` (tidak pernah dipasang) dan `/etc/cron.d/limit_ip2` → `/usr/bin/limit-ip` (dipasang media/limmit) — tapi `limit-ip` tanpa argumen tidak berbuat apa-apa (hanya mendispatch bila $1 = vmip/vlip/trip). Penegakan nyata berjalan lewat service systemd vmip/vlip/trip (Restart=always). Perlu keputusan: pasang ke /usr/local/sbin + tambah argumen, atau hapus kedua file cron mati itu.
- `menu/kontol` dan `menu/udepe` tidak diaudit (lihat di atas).

## v58.1 — Penomoran menu diurutkan ulang (revisi 2026-11-30)

Alasan: user bertanya "masa hysteria di nomor 23" — di v58 Hysteria ditempel di nomor 23 di luar urutan, padahal nomor 15 sudah kosong sejak v56. Penomoran baru mengisi celah itu dan menempatkan Hysteria di kelompok AKUN, sehingga semua nomor berurutan 01–22 tanpa lompatan.

| Kelompok | Nomor lama → baru | Menu | Perintah |
|---|---|---|---|
| AKUN | [01] tetap | SSH MENU | `m-sshws` |
| AKUN | [02] tetap | VMESS MENU | `m-vmess` |
| AKUN | [03] tetap | VLESS MENU | `m-vless` |
| AKUN | [04] tetap | TROJAN MENU | `m-trojan` |
| AKUN | [05] tetap | SLOWDNS MENU | `m-slowdns` |
| AKUN | [06] tetap | SS-LIBEV | `m-ssws` |
| AKUN | **[23] → [07]** | HYSTERIA | `m-hy` |
| SISTEM | [07] → [08] | UDP INSTALL | `udepe` |
| SISTEM | [08] → [09] | BACKUP/RESTORE | `menu-backup` |
| SISTEM | [09] → [10] | GOTOP/RAM | `gotop` |
| SISTEM | [10] → [11] | RESTART ALL | `restart` |
| SISTEM | [11] → [12] | COLOUR | `change-color` |
| SISTEM | [12] → [13] | UPDATE MENU | `update-menu` |
| ALAT | [13] → [14] | RUNNING | `run` |
| ALAT | [14] → [15] | INFO PORT | `prot` |
| ALAT | [16] tetap | CHANGE DOMAIN | `addhost` |
| ALAT | [17] tetap | FIX CERT | `fixcert` |
| ALAT | [18] tetap | CHANGE BANNER | `nano /etc/issue.net` |
| ALAT | [19] tetap | RESTART BANNER | `/etc/init.d/dropbear restart` |
| ALAT | [20] tetap | SPEEDTEST | `speedtest` |
| ALAT | [21] tetap | EXTRAS | `m-system` |
| ALAT | [22] tetap | WEB PORTAL | `web-accounts` |

**Susulan penomoran (verifikasi akhir):** 6 pesan lama yang masih menyebut "menu [23] NS SLOWDNS" (sisa skema pra-v58 — sudah salah sejak v58) diperbaiki menjadi "menu [05] SLOWDNS MENU" di `menu/addslowdns`, `setup.sh` (2 tempat), `web-portal/create-account` (2 tempat), dan `README-NS-TUNNELING.md`. Daftar `MENU_FILES` di `menu/update-menu` juga disamakan dengan daftar v58 di `setup.sh` (sebelumnya masih daftar v57 — file Hysteria dan `ui-theme` tidak ikut ter-update bila UPDATE MENU dijalankan).
| — | [00] tetap | KELUAR | `exit` |

- `vip/menu/menu` — satu-satunya file yang berubah untuk penomoran ini: `menu_ids` menjadi `(01 … 22 00)` berurutan (indeks grup tetap 0–6 AKUN, 7–12 SISTEM, 13–22 ALAT — jumlah item per grup tidak berubah, jadi `group_start`/`group_end` tidak disentuh), prompt `[00–23]` → `[00–22]`, dan handler `case` dipetakan ulang sesuai tabel di atas (diperiksa satu per satu; tidak ada handler tertukar). Footer tetap "NS TUNNELING VIP v58" (ini revisi penomoran, bukan versi baru).
- Script upgrade `upgrade-v58.1.sh` (di luar zip, di samping `upgrade-v58.sh`): pesan akhir diperbarui `[23] HYSTERIA` → `[07] HYSTERIA`; logika upgrade tidak berubah.
- TIDAK ada perubahan lain di v58.1: Hysteria2, Shadowsocks di web, audit bug, dan kedua redesign tampilan v58 tetap apa adanya.
- Catatan: referensi lama "menu [23] NS SLOWDNS" masih ada di `menu/addslowdns`, `setup.sh`, `web-portal/create-account`, dan `README-NS-TUNNELING.md` — itu sisa skema pra-v58 (SlowDNS dulu di [23]) dan sudah tidak benar sejak v58 (SlowDNS kini [05]); belum diubah di revisi ini, akan diperbaiki terpisah. `PERBAIKAN-WEB-VIP.md` sengaja tidak diubah karena dokumen riwayat perbaikan lama.

## A. Audit Bug (diperbaiki)

Audit paket A (v58): `bash -n` pada semua file bash (88 file, 0 gagal setelah perbaikan) dan `python3 -m py_compile` pada `web-portal/app.py` + `slowdns/multiplexer.py` (0 gagal). Dua "gagal" awal adalah false positive: `slowdns/multiplexer.py` (Python, dicek via `py_compile`) dan `slowdns/slowdns-mux.service` (unit systemd) — keduanya bukan bash. Perbaikan di bawah diuji fungsional dengan config/DB palsu + stub perintah sistem (bukan di VPS asli): create/renew/delete/reset-quota/trial/list helper portal, 5 create paralel + 3 renew paralel (terkunci benar, tanggal terakumulasi), logika sed/awk menu, dan smoke test server portal (login 200/401/303, tolak angka raksasa).

| File | Lokasi | Bug | Perbaikan |
|---|---|---|---|
| `web-portal/create-account` | `do_renew` (~baris 255–290), `do_delete` (~baris 305–340) | `do_renew`/`do_delete` menulis DB/config yang sama dengan jalur create TANPA `flock`, sementara create memakai `.ssh.db.lock` / `.portal.lock`; dua proses bersamaan bisa saling menimpa file `.tmp` (renew hilang, DB rusak). Tes: 3 renew paralel akun yang sama menghasilkan +10 hari sekali, bukan +30. | Ambil kunci yang sama dengan create (`exec 9>…lock; flock -x 9`) — dan kunci diambil SEBELUM membaca tanggal/DB, supaya baca-ubah-tulis atomik. Tes ulang: 3 renew paralel +10 hari terakumulasi benar (29 Jan 2027). |
| `web-portal/create-account` | `do_trial` (~baris 400–401), create (~baris 482–483) | `ip_limit`/`quota_gb` hanya dicek `^[0-9]+$` tanpa batas atas. `quota_gb * 1024^3` di bash meluber untuk angka besar (teruji: `9999999999 GB` → `-7709325834783293440` byte negatif) sehingga file kuota berisi angka negatif; `ip_limit` 20 digit juga lolos. | Batas atas: `ip_limit ≤ 1000`, `quota_gb ≤ 100000` (pakai `10#` supaya `08`/`09` tidak dianggap oktal). |
| `web-portal/create-account` | create Xray (~baris 578) | Cek duplikat `grep -wq "$username" config.json` cocok di mana saja sebagai kata — termasuk potongan UUID (teruji: username `a4dc` cocok di dalam UUID seed) atau kata lain — sehingga pembuatan akun gagal tanpa alasan. | Cek duplikat hanya pada baris marker protokol itu: `grep -qE "^${tag} ${username} "`. Dipindah ke setelah `tag` ditentukan. |
| `web-portal/create-account` | `do_reset_quota` (~baris 360–369) | Reset kuota tidak memeriksa akun ada atau tidak — username salah ketik diam-diam membuat file limit baru berisi `0` dan menjawab sukses. | Periksa keberadaan dulu (SSH: `id` atau baris DB; Xray: baris DB atau marker config), gagal `Account not found.` bila tidak ada. |
| `web-portal/app.py` | `create_account` (~baris 33–34, ~baris 1589–1591), `parse_member_settings` | Jalur admin tidak membatasi `ip_limit`/`quota_gb` (angka raksasa lolos ke helper bash → meluber, lihat di atas); batas khusus member juga tanpa batas atas sehingga member bisa menyimpan limit di luar kemampuan helper. | Konstanta `ADMIN_MAX_IP = 1000`, `ADMIN_MAX_QUOTA_GB = 100000`; admin ditolak bila melewati; batas khusus member dipotong ke batas yang sama (`ip ≤ 1000`, `kuota ≤ 100000`, `hari ≤ 365`, `maks akun ≤ 1000`). Teruji live: create admin `ip_limit=99999999999999999999` dan `quota_gb=9999999999` ditolak dengan pesan batas. |
| `web-portal/app.py` | `state_lock` (~baris 61), `save_remember`/`save_members`/`save_owners`/`save_member_limits`/`save_activity`/`set_portal_disabled` | Server multi-thread menulis file JSON state (`portal-members.json` dll.) dengan `open("w")` tanpa kunci — dua request bersamaan bisa menyilang (torn JSON) dan `load_*` berikutnya mengembalikan `{}`/`[]` sehingga semua member/token hilang. | `state_lock` diubah `Lock` → `RLock` (pemanggil login/logout sudah memegangnya) dan semua fungsi simpan menulis di bawah `with state_lock:`. |
| `web-portal/app.py` | `change_own_password`, cabang admin (~baris 1395–1415) | Ganti password admin menulis `portal.json` langsung. Portal jalan sebagai `www-data`, file milik `root:www-data 0640` (tanpa hak tulis) → tulis SELALU gagal (`OSError` → "Gagal menyimpan password baru"). Helper sudo `ns-tunneling-portal-update-auth` sudah terpasang + tercantum di sudoers tapi tidak pernah dipanggil. | Cabang admin kini memanggil helper sudo (`/usr/bin/sudo -n …update-auth`, JSON via stdin, harap `OK`), yang memverifikasi password lama dan menulis atomik sebagai root. Teruji live: gagal sopan dengan pesan jelas saat helper tidak ada; sukses di VPS bila helper terpasang. |
| `web-portal/app.py` | `change_own_password` (~baris 1420–1424), `reset-member-password` (~baris 1329–1332) | Ganti/reset password hanya mencabut token "ingat saya"; sesi aktif (in-memory) tetap berlaku sampai kedaluwarsa 30 menit. (`session_secret` di config tidak pernah diverifikasi terhadap sesi, jadi rotasinya saja tidak cukup.) | Cabut juga semua sesi in-memory milik user+role itu di bawah `state_lock`. Pesan "Silakan login ulang" sudah sesuai. |
| `web-portal/app.py` | `handle_login` (~baris 1082) | `load_config()` tanpa `try` — bila `portal.json` rusak/hilang saat runtime, thread handler mati dan koneksi putus tanpa respons. | Bungkus `try/except (OSError, ValueError, RuntimeError)` → halaman login 500 "Portal belum siap". |
| `menu/addss` | ~baris 55 | Cek duplikat `[[ ${CLIENT_EXISTS} == '1' ]]` tidak pernah benar: akun SS yang sudah ada muncul 4 baris di config (2 marker + 2 `email`), sehingga pesan "sudah dibuat" tidak pernah tampil dan admin hanya di-prompt ulang tanpa penjelasan. | Ubah ke `!= '0'` + guard regex sebelum `grep` + kutip `"$user"`. Teruji: `alice` yang sudah ada → count 4 → pesan tampil. |
| `menu/addss` | ~baris 74–82 | `masaaktif`/`Quota` tanpa validasi: kosong/garbage → `date -d` gagal → `exp` kosong (marker tanpa tanggal, DB tanpa tanggal); kuota `abc` → error aritmetika; kuota raksasa → meluber negatif. | Loop validasi: `masaaktif` 1–365 hari, `Quota` angka 0–100000 GB (kosong = 0). |
| `menu/addss` | ~baris 95 | `sed` sisip diam-diam tidak berbuat apa-apa bila marker `#ssws`/`#ssgrpc` hilang dari config — akun hanya tercatat di DB (hantu). | Periksa marker dulu; bila hilang, batal + pesan + kembali ke menu. |
| `menu/addss` | ~baris 106, ~baris 113–119 | Kredensial base64 lewat file tetap `/tmp/log` + `/tmp/log1` (tabrakan antar proses bersamaan; terbaca semua user). `systemctl restart xray` tidak dicek — gagal pun skrip lanjut dan mengklaim sukses. | Base64 via pipeline `printf … \| base64 -w 0` (teruji identik); restart gagal → kembalikan 2 entri config (rollback), pesan, kembali ke menu. |
| `menu/delss` | ~baris 20, ~baris 45–61 | Username tanpa validasi langsung masuk `grep`/`sed` (regex `.*` bisa menghapus entri lain); akun tidak ada → `exp` kosong → tetap restart + klaim "Deleted Successfully"; baris DB `.shadowsocks.db`, file kuota, dan file txt tidak dihapus → akun hantu tetap muncul di `cekakun`. | Validasi regex + kutip `[ -z "$user" ]`; akun tidak ada → pesan + batal (tanpa restart); hapus baris DB + `/etc/shadowsocks/$user` + 2 file txt + file limit; peringatan bila restart xray gagal; guard `NUMBER_OF_CLIENTS` bila config hilang. |
| `menu/cekss` | ~baris 16–53 (lama) | `sed -i "/$jum2/d" /tmp/other.txt` dengan `$jum2` = isi file multi-baris (atau kosong) → pola sed rusak/gagal diam-diam; titik IP tidak di-escape (regex). File `/tmp/other.txt` sendiri tidak pernah ditampilkan. | Mekanisme `/tmp/other.txt` dihapus seluruhnya (hanya `/tmp/ipshadowsocks.txt` yang ditampilkan); `cat` log/config diberi `2>/dev/null` bila file hilang. |
| `menu/renewss` | ~baris 51–68 | (1) `sed "/#!# $user/c\…"` tanpa anchor: renew `ali` ikut menulis ulang baris `alice` (prefix) dan mengganti namanya — teruji merusak. (2) `masaaktif` tanpa validasi: garbage → renew 0 hari diam-diam. (3) Akun tidak ada → `exp` kosong → tetap "sukses". (4) `.shadowsocks.db` tidak diperbarui → `cekakun` tampil tanggal lama, `xp` bisa menghapus akun yang baru diperpanjang. (5) `sed` ke `/root/akun/shadowsocks/.shadowsocks.conf` — file itu tidak pernah dibuat di mana pun di paket, selalu error. | (1) Pola berjangkar `"/^#!# ${user} /c\…"` (teruji: `alice` utuh). (2) Validasi `masaaktif` 1–365 + validasi username. (3) `exp` kosong → "Akun tidak ditemukan", batal. (4) Perbarui field tanggal DB via `awk` (teruji). (5) Baris `sed` mati dihapus. + peringatan bila restart gagal + guard `NUMBER_OF_CLIENTS`. |
| `menu/trialss` | ~baris 47–57, ~baris 75, ~baris 86, ~baris 93–99 | Username `Trial-SS` + 3 digit acak tanpa cek duplikat (1000 kemungkinan) → trial kedua bisa menimpa trial pertama (marker ganda). Masalah yang sama dengan `addss`: tanpa cek marker, `/tmp/log`, restart tak dicek. | Loop hingga 10x sampai nama belum dipakai di config (batal bila gagal); cek marker; base64 via pipeline; restart gagal → rollback + pesan. |
| `menu/xp` | 4 blok Xray (~baris 19–74) | (1) `exp2 -le 0` menghapus akun DI hari berakhirnya — tidak konsisten dengan portal (`do_list`/`find_expired_accounts`: hapus bila `exp < hari ini`; portal menampilkan "Hari terakhir"). (2) `exp` multi-baris (dua tanggal berbeda WS/gRPC) → `date` gagal → `sed` error → akun tidak pernah ter-purge. (3) Blok trojan `grep '^#!'` ikut menjaring baris SS `#!#`. (4) Entri config dihapus tapi baris DB + file kuota/limit tertinggal → akun hantu (khususnya SS, DB-nya tidak pernah dibersihkan portal). | (1) `-le 0` → `-lt 0` (akun berlaku sampai hari berakhirnya; teruji: hari ini TAHAN, kemarin HAPUS). (2) `head -n 1` + lewati bila `exp` kosong/tanggal tak terbaca. (3) Trojan memakai `'^#! '`. (4) Helper baru `purge_db` (hapus baris DB + file kuota/limit) dipanggil tiap blok. + peringatan bila restart xray gagal. |
| `menu/xp`, `menu/delexp` | bagian SSH (`xp` ~baris 85–115, `delexp` ~baris 28–60) | `userdel` tanpa membersihkan DB `.ssh.db` + file limit/kuota + penanda `slowdns-users`; `userdel $username` tanpa kutip pada nama yang sudah diisi spasi (padding tampilan) dan tanpa `--force` di `delexp` (gagal diam-diam bila user sedang login). | Tangkap nama asli ke `rawuser` sebelum padding; `userdel --force "$rawuser"`; hapus baris DB + file kuota/limit + penanda SlowDNS. (Bagian SSH tetap menghapus tepat di hari berakhir, karena `chage` sudah mengunci akun hari itu — berbeda dengan Xray.) |
| `menu/menu` | ~baris 79 | `sld="$(grep -c . slowdns-users 2>/dev/null \|\| echo 0)"`: file kosong → grep mencetak `0` lalu exit 1 → `echo 0` menambah baris → `sld="0\n0"` → baris hitungan menu rusak. Teruji. | `grep … \|\| true` + `${sld:-0}` (teruji: kosong/hilang → `0`, 3 baris → `3`). |
| `menu/menu` | ~baris 150 | Label versi masih `v57`. | Diubah ke `v58`. |
| `setup.sh` | ~baris 163, 172, 177 | Typo `${EROR}` (variabel tak terdefinisi) → pesan error kehilangan prefix `[ERROR]`. | Ganti `${EROR}` → `${ERROR}` (3 tempat). |
| `setup.sh` | `input_domain_ns` (~baris 132–148) | Validasi domain/NS hanya `*.*` — karakter `/`, `&`, `\` lolos lalu merusak `sed "s/xxx/${domain}/g"` (di `s///`, `&` = teks yang cocok; `/` memutus pola) sehingga `haproxy.cfg`/`xray.conf` korup, dan dipakai sebagai CN sertifikat. | Validasi regex hostname ketat (label huruf/angka/`-`, dipisah `.`) + pesan + prompt ulang. |
| `setup.sh` | `fetch_file` (~baris 222) | Unduhan gagal bisa meninggalkan file kosong/setengah; pemanggil yang mengabaikan kode kembali tetap memasangnya. | Verifikasi `[[ -s "$dst" ]]`; gagal → hapus file + `return 1`. |
| `setup.sh` | `make_folder_xray` (~baris 477–484) | Instalasi ulang menghapus SEMUA DB akun + `config.json` tanpa jejak. | Cadangkan dulu DB + `config.json` yang ada ke `/root/ns-tunneling-db-backup-<waktu>/` sebelum dihapus. |
| `setup.sh` | `pasang_ssl` (~baris 440–453) | `systemctl stop $STOPWEBSERVER` tanpa kutip dan tanpa cek kosong (error bila tidak ada); `domain=$(cat /root/domain)` tanpa guard — domain kosong → `acme.sh` gagal lalu self-signed dengan CN kosong. | Guard `[[ -n … ]]`, domain kosong → pesan + `return 1` (tanpa sertifikat CN kosong). |
| `setup.sh` | `ins_swab` (~baris ~950-an) | `dd` menimpa `/swapfile` aktif + `sed` menambah baris fstab di tiap instalasi ulang (duplikat); `gotop` di-`dpkg` tanpa cek unduhan (API gagal → `.deb` kosong/rusak). | Swap hanya dibuat bila belum ada di fstab dan file belum ada; gotop hanya bila versi terdeteksi dan file `.deb` tidak kosong. |
| `setup.sh` | `ins_Fail2ban` (~baris 987) | `echo "Banner …" >> sshd_config` di tiap instalasi ulang → baris duplikat menumpuk. | Guard `grep -qxF … \|\| echo … >>`. |
| `setup.sh` | `ins_epro` (~baris 1010) | 11 aturan `iptables -A` tanpa cek → tiap instalasi ulang menggandakan semuanya. | Loop dengan guard `iptables -C … \|\| iptables -A …` (aturan sama persis). |
| `setup.sh` | `ins_restart` (~baris 1060), `profile` (~baris 1285), `profile` cron (~baris 1263) | `echo "unset HISTFILE" >> /etc/profile`, `echo … >> /etc/shells`, dan `echo … >> /etc/cron.d/log.xray` menambah duplikat di tiap instalasi ulang. | Guard `grep -qxF` untuk profile/shells; `>>` → `>` untuk `log.xray`. |
| `setup.sh` | `profile` `rc.local` (~baris 1290–1292) | `profile()` menimpa seluruh `/etc/rc.local` yang ditulis `ssh()`, sehingga baris `disable_ipv6` yang ditambahkan `ssh()` hilang. | Baris disable IPv6 digabung ke `rc.local` versi `profile()`. |
| `setup.sh` | `install_web_portal` (~baris 1154–1160) | `portal.json` baru ditulis via `mktemp` lalu langsung `mv` menimpa yang lama — bila heredoc python gagal / hasil bukan JSON, portal mati (file kosong/rusak). | Cek exit python + validasi `python3 -m json.tool` sebelum `mv`; gagal → file lama dipertahankan + `return 1`. |
| `setup.sh` | `menu()` (~baris 1074–1087) | Loop pemasangan menu mengabaikan kegagalan `fetch_file` — file hilang/rusak tidak ketahuan, menu memanggil perintah yang tidak ada. | Kumpulkan yang gagal, tampilkan daftarnya. |
| `setup.sh` | `install_web_portal` fetches (~baris 1099–1102), `instal()` (~baris 1364) | 4 `fetch_file` kritikal portal (app.py, create-account, update-admin, service) tanpa cek; `install_web_portal` dipanggil tanpa cek hasil — gagal pun instalasi lanjut lalu reboot. | Tiap fetch kritikal `|| return 1` dengan pesan; `instal()` menghentikan instalasi bila portal gagal (pola sama dengan `install_xray`). |

### Diperiksa tapi bukan bug (tidak diubah)
- `web-portal/create-account` `do_renew`: `sed … c\…` dengan `tag=#&` (vless) — diduga `&` mengembang seperti di `s///`, tapi teks perintah `c\` bersifat literal; teruji langsung menghasilkan `#& alice <tanggal-baru>` yang benar.
- `web-portal/create-account` `do_renew`/`do_delete` memakai `grep -wE "^#& …"` — teruji cocok dengan benar.
- `menu/xp`: baris `sed` yang digandakan per pengguna — redundan (satu `sed` sudah menghapus kedua rentang) tapi tidak berbahaya; dibiarkan.
- `web-portal/app.py` `client_ip()` mempercayai `X-Forwarded-For` — benar pada konfigurasi terpasang karena nginx (`media/xray.conf`) menimpa header itu dengan `$remote_addr` untuk lokasi portal. Hanya jadi masalah bila portal dijalankan langsung tanpa nginx.
- `menu/menu`: `menu_ids` memang melompati `15` (sesuai panel v57) — bukan bug.

## B. Hysteria2 (baru)

Hysteria2 (server QUIC/UDP) ditambahkan sebagai protokol ke-6 di grup AKUN
(menu 23). Sebelum v58, NOL referensi Hysteria di panel — tidak ada binary,
config, service, maupun menu.

### Port yang dipilih + alasan
- **UDP 443.** Verifikasi dari `vip/media/haproxy.cfg` + `vip/media/nginx.conf`:
  haproxy bind `*:443`, `*:8443`, `*:2087`, `*:2096` semuanya **TCP**
  (`mode tcp`, tanpa `bind ... udp`); nginx hanya listen 1010/1012/81/1013
  dan tidak bind 443 sama sekali. Jadi **tidak ada yang bind UDP 443** —
  Hysteria2 listen UDP 443 tanpa bentrok dengan haproxy/nginx/Xray.
- TCP 443 tetap milik haproxy (frontend `main_port_443_listener`); Hysteria2
  hanya memakai UDP di port yang sama, yang di Linux tidak bentrok dengan
  listener TCP.

### File yang dibuat
- `vip/media/hysteria-config.yaml` — template config server: `listen: :443`,
  TLS cert/key `/etc/xray/xray.crt` + `/etc/xray/xray.key` (pakai ulang
  sertifikat Xray dari `setup.sh`, tidak buat sertifikat baru),
  `alpn: h3`, auth `type: userpass` dengan map `userpass`
  (seed user `admin`, password acak 16 karakter diganti saat instalasi dari
  placeholder `__HY_SEED_PASSWORD__` — TIDAK ada password hardcode).
  Masquerade/proxy MATI secara default (Hysteria2 menjawab 404 untuk HTTP
  biasa).
- `vip/menu/addhy` — buat akun: username (regex `[a-zA-Z0-9_]+`, cek duplikat
  berjangkar di config + DB), masa aktif 1–365 hari, kuota 0–100000 GB,
  password acak 16 karakter huruf+angka (aman YAML + link), sisip ke map
  `userpass`, validasi YAML (PyYAML bila ada, kalau tidak cek dasar),
  restart `hysteria-server` dengan rollback (hapus baris config) bila restart
  gagal atau YAML tidak valid, tulis DB + file kuota, tampilkan link.
- `vip/menu/delhy` — hapus dari config.yaml + DB + file kuota, restart
  service; akun tidak ada dilaporkan apa adanya (bukan sukses palsu).
- `vip/menu/cekhy` — daftar akun dari DB (user + expired + kuota tercatat)
  + status service `hysteria-server`.
- `vip/menu/renewhy` — tambah 1–365 hari; hanya update DB (config.yaml
  tidak menyimpan tanggal), jadi TIDAK perlu restart service.
- `vip/menu/trialhy` — akun `Trial-HYxxx` 1 hari, kuota default 5 GB,
  loop ≤10x sampai nama unik (pola `trialss`).
- `vip/menu/m-hy` — submenu: [1] Create [2] Trial [3] Delete [4] Renew
  [5] Cek Akun [0] Back (gaya `m-ssws`).

### File yang diubah
- `vip/setup.sh` — fungsi baru `install_hysteria2` (unduh binary resmi
  `apernet/hysteria` rilis stabil **app/v2.14.0**, asset `hysteria-linux-amd64`
  untuk x86_64; unduhan gagal → instalasi BERHENTI dengan pesan jelas,
  tidak lanjut diam-diam; verifikasi binary bisa jalan via `hysteria version`;
  tulis `/etc/systemd/system/hysteria-server.service`, tulis config dari
  template via `fetch_file`, seed user acak ke config + DB, enable + restart
  dengan cek `is-active`); dipanggil dari `instal()` tepat setelah
  `install_xray`. `MENU_FILES` ditambah: `addhy delhy cekhy renewhy trialhy m-hy`.
- `vip/menu/menu` — `HYSTERIA` nomor **23** di akhir grup AKUN (indeks 6);
  nomor lama TIDAK digeser: `group_start` SISTEM 6→7, ALAT 12→13;
  `group_end` (7, 13, 23); prompt `[00–22]` → `[00–23]`; handler
  `23) clear; m-hy ;;`; baris statistik tambah hitungan HY dari DB
  (`grep -c '^### ' /etc/hysteria/.hysteria.db`). Footer sudah tertulis
  "NS TUNNELING VIP v58" (dari audit Paket A) — tidak diubah.
- `vip/menu/xp` — blok Hysteria2 setelah blok SS: baca DB, hapus yang
  kedaluwarsa (patokan sama seperti Xray: hapus bila tanggal berakhir SUDAH
  lewat) dari config.yaml + DB + file kuota (pakai `purge_db hysteria`),
  restart `hysteria-server` SEKALI di akhir blok bila ada yang dihapus.
  Logika SSH/Xray tidak diubah.
- `vip/menu/delexp` — pembersihan Hysteria2 yang sama bila dipanggil manual
  (DB + config.yaml + file kuota, restart sekali bila ada yang dihapus).
  Logika SSH tidak diubah.
- `vip/menu/restart` (RESTART ALL) — `hysteria-server` ditambah ke daftar
  restart, daftar `enable --now`, dan daftar status ON/OFF.

### Format link
`hysteria2://user:pass@domain:443?sni=domain&insecure=0#user`
(userpass, SNI = domain, ALPN h3, `insecure=0` — sertifikat Xray yang sama
dengan domain, jadi verifikasi TLS jalan; format yang dipakai NS Tunnel Pro).

### Format DB / config
- DB `/etc/hysteria/.hysteria.db`: `### user exp password`
  (4 field, pola sama seperti `.shadowsocks.db`; `exp` format `YYYY-MM-DD`).
- Config `/etc/hysteria/config.yaml`: map `auth.userpass` — satu baris per
  user, `    <user>: <password>` (indent 4 spasi, di bawah `  userpass:`).
- File kuota `/etc/hysteria/<user>`: byte (`GB * 1024^3`), pola `addss`.
- Seed: user `admin`, masa aktif 365 hari sejak instalasi, tercatat di DB
  seperti akun biasa (ikut dihapus `xp` bila kedaluwarsa).

### Batas yang jujur (jangan dilebih-lebihkan)
- **Kuota/IP limit Hysteria2 TIDAK ditegakkan server.** Hysteria2 tidak
  punya limit native per-user; kuota hanya TERCATAT di DB/file untuk
  tampilan (`cekhy`, menu utama) — tidak ada pemutusan saat kuota habis.
  (Beda dengan Xray yang punya limit-ip service; Hysteria2 tidak punya
  padanannya di paket ini.)
- **Belum dites di VPS asli.** Yang sudah diuji di VM kerja: `bash -n`
  semua file baru/diubah, validasi YAML template + hasil sisip user
  (PyYAML), dan simulasi alur add/del/renew/trial/cek/xp dengan config +
  DB palsu + stub `systemctl` (lihat laporan Paket B). Belum teruji:
  unduhan binary dari GitHub di VPS, start service nyata, koneksi klien
  Hysteria2/NS Tunnel Pro, dan restart service di VPS produksi.
- Seed `admin` kedaluwarsa setelah 365 hari seperti akun biasa; bila
  terhapus `xp`, buat ulang lewat `addhy` (nama `admin` bebas dipakai lagi
  setelah terhapus dari DB).
- Hysteria2 butuh sertifikat Xray (`/etc/xray/xray.crt` + `.key`);
  `install_hysteria2` berhenti bila sertifikat tidak ada (sertifikat dibuat
  `pasang_ssl` sebelum `install_xray`, jadi normalnya sudah ada).

## C. Web Portal — Shadowsocks & Hysteria

Portal web kini mengenal 7 protokol: SSH, SlowDNS, VLess, VMess, Trojan,
**Shadowsocks (ss)** dan **Hysteria2 (hysteria)**. Semua aksi portal
(list/links/renew/delete/reset-quota/trial/backup/info) mendukung keduanya;
perilaku 5 protokol lama tidak diubah (regresi VLess create/list/delete
teruji di sandbox).

### File yang diubah
- `vip/web-portal/create-account` (669 → 964 baris)
- `vip/web-portal/app.py` (ALL_PROTOCOLS, form, daftar, hasil, statistik,
  member, hapus-kedaluwarsa, + redesign — lihat bagian D)

### `create-account` — yang ditambah
- `xray_tag`: ss → `#!#`. Pola grep/sed selalu berjangkar penuh
  (`^#!# <user> `) supaya tidak pernah cocok dengan baris trojan
  (`#! <user>`) — dan sebaliknya.
- `emit_links`: cabang ss — 4 link gaya `addss` (WS TLS :443, WS non-TLS
  :80, gRPC TLS :443, gRPC non-TLS :80), kredensial = UUID, method
  `aes-128-gcm`, path `/ss-ws`, serviceName `ss-grpc`.
- `hy_config_valid()`: validasi YAML Hysteria2 (PyYAML bila ada, kalau tidak
  cek dasar: map `userpass` ada + `listen: :443`). Hanya memeriksa struktur
  (bukan user tertentu) supaya tetap lolos saat akun terakhir dihapus.
- **create ss**: cek marker `#ssws`/`#ssgrpc` dulu (tanpa marker, batal —
  akun hantu dicegah); cek duplikat berjangkar; sisip `#!# user exp` +
  client JSON sesudah kedua marker (fragment TANPA kurung tutup — baris
  `}` asli sesudah marker yang menutup objek baru; dengan `}` tambahan,
  JSON jadi tidak valid — teruji saat dry-run); `xray_validate`, tulis
  `.shadowsocks.db` (`### user exp uuid`), file kuota
  `/etc/shadowsocks/<user>` + ip-limit
  `/etc/kyt/limit/shadowsocks/ip/<user>`; restart xray gagal → rollback
  config + DB + file kuota.
- **create hysteria**: cek map `userpass`, cek duplikat berjangkar di
  config + DB; password acak 16 karakter huruf+angka; sisip
  `    <user>: <password>` di bawah `userpass:`; validasi YAML + grep
  baris user; restart `hysteria-server` gagal → rollback config; tulis
  `.hysteria.db` (`### user exp password`), file kuota
  `/etc/hysteria/<user>` + ip-limit; keluarkan
  `hysteria2://user:pass@domain:443?sni=domain&insecure=0#user`.
- **do_list**: ss dibaca dari `.shadowsocks.db` (4 field, kuota/ip `0`),
  hysteria dari `.hysteria.db` (4 field, kuota/ip `0`); format 8 field
  SAMA seperti protokol lain; pemakaian/limit ss memakai direktori
  `shadowsocks` (bukan `ss`), sesuai `addss`/`delss`. Akun kedaluwarsa
  tetap di-purge (purge trial kedaluwarsa teruji: akun hanya-di-DB ikut
  terhapus).
- **do_links**: ss → `protocol/domain/username/uuid/expires` + 4 link;
  hysteria → `protocol/domain/username/password/expires` + 1 link.
- **do_renew**: ss → update kedua baris `#!#` di config + DB + restart
  xray (pola `renewss`; renew `ali` terbukti tidak menyentuh `alice`);
  hysteria → update tanggal DB saja, TANPA restart (config tidak
  menyimpan tanggal; teruji: tidak ada panggilan `systemctl` saat renew).
  Keduanya memakai `flock` sebelum baca (pola audit Paket A).
- **do_delete**: ss → hapus 2 blok config + DB + file kuota/limit/ip +
  2 file txt `sodosokws/grpc-<user>.txt` + restart xray bila berubah;
  hysteria → hapus baris config.yaml + DB + file kuota/limit/ip +
  restart `hysteria-server`. Akun tidak ada → `Account not found.`
  (exit 3), bukan sukses palsu.
- **do_reset_quota**: ss + hysteria, cek keberadaan akun dulu (pola audit
  Paket A); ss menulis `/etc/limit/shadowsocks/<user>`, hysteria
  `/etc/limit/hysteria/<user>`.
- **do_trial**: ss + hysteria (`Trial-XXXX`, jalur create biasa +
  registri trial); cek tabrakan nama juga di config.yaml + DB Hysteria
  (tidak tercatat di xray config).
- **do_info**: tambah `svc_hysteria=ON/OFF` (service `hysteria-server`).
- **do_backup**: tambah `.shadowsocks.db`, `.hysteria.db`,
  `hysteria/config.yaml`.
- Batas audit Paket A ikut berlaku untuk protokol baru: `ip ≤ 1000`,
  `kuota ≤ 100000 GB`, cek duplikat berjangkar, `flock` sebelum baca.

### `app.py` — yang ditambah
- `ALL_PROTOCOLS` tambah `"ss"`, `"hysteria"` — otomatis ikut di:
  dropdown buat akun, filter daftar, checkbox protokol member
  (`member_settings_fields`, `parse_member_settings`,
  `member_allowed_protocols`), dan validasi create/`account_action`.
- `account_result_block` + `yaml_block`: SS tampil UUID + 4 link + YAML
  Clash `ss` (v2ray-plugin websocket TLS, path `/ss-ws`); Hysteria2
  tampil password + 1 link + YAML Clash `hysteria2` (port 443, SNI =
  domain, ALPN h3).
- `stats_block`: hitungan per protokol sebagai chip badge di kartu Total
  Akun + pil layanan Hysteria2 (lihat bagian D).
- `find_expired_accounts`: ss + hysteria ikut dihitung untuk
  "Hapus Kedaluwarsa" (baca DB langsung, pola yang sama).
- `do_GET`: filter `?proto=ss` / `?proto=hysteria` diterima.

### Cara pakai
- Web: login portal → dropdown "Jenis akun" pilih Shadowsocks atau
  "Hysteria2 (QUIC/UDP)" → isi seperti biasa → hasil menampilkan link
  (SS: 4 link; Hysteria2: 1 link) + tombol Salin. Daftar akun bisa
  difilter per protokol; renew/reset-kuota/hapus/trial berlaku sama.
- CLI (helper langsung, perlu root):
  `create-account ss <user> <hari> <ip> <kuota_gb>`,
  `create-account hysteria <user> <hari> <ip> <kuota_gb>`,
  `create-account list|links ss|hysteria <user>|renew …|delete …|reset-quota …|trial ss|hysteria <menit> <ip> <kuota>`.
- Member: admin bisa mencentang SS/Hysteria2 di pengaturan member;
  member yang tidak dicentang tidak bisa membuat protokol itu.

### Batas yang jujur (jangan dilebih-lebihkan)
- **Belum dites di VPS asli.** Yang sudah diuji di VM kerja: `bash -n`,
  dry-run helper dengan `NS_PORTAL_ETC` ke folder temp (config + DB
  palsu, stub `systemctl`/`curl`): create/list/links/renew/delete/
  reset-quota/trial/backup/info untuk ss DAN hysteria (26 langkah, semua
  lolos — termasuk jebakan prefix `ali`/`alice`, jebakan potongan UUID
  `a4dc`, duplikat, akun hantu, purge trial kedaluwarsa, dan regresi
  VLess), plus smoke test server portal lokal (login 200/401/303,
  dashboard render, filter `?proto=ss|hysteria` 200, POST create ss
  lolos validasi protokol). Belum teruji: pembuatan akun lewat portal
  di VPS produksi (butuh sudoers helper `ns-tunneling-create-user`
  yang sudah terpasang), restart `xray`/`hysteria-server` nyata,
  dan koneksi klien SS/Hysteria2 dari link portal.
- Kuota/IP limit Hysteria2 TIDAK ditegakkan server (sama seperti Paket B:
  hanya tercatat). Kuota SS tercatat di file seperti protokol Xray lain;
  penegakannya mengikuti mekanisme limit yang sudah ada di paket.
- SS di portal memakai method `aes-128-gcm` + WS/gRPC via Xray (sama
  seperti `addss`); tidak ada mode SS direct-TCP di portal.

## D. Redesign Tampilan Web

Tampilan portal (`app.py`: `page_shell`/`dashboard_html`/`login_html` +
`index.html`) diubah total — HANYA tampilan (CSS + struktur HTML).
Fungsi, endpoint, nama field form, dan nama parameter TIDAK diubah:
login, buat akun, renew, delete, reset-kuota, trial, filter, member,
dan logout tetap memakai form/action yang sama (teruji lewat smoke test
server lokal + pemanggilan fungsi langsung).

### Tema & struktur baru
- Tema mewah gelap **navy + cyan + emas** (seperti aplikasi NS Tunnel):
  latar navy gelap (`#060b1a` → `#081026`) dengan glow cyan di kiri atas
  dan glow emas di kanan bawah; kartu navy bergradasi dengan garis atas
  cyan-emas; aksen cyan `#22d3ee` untuk judul/aksen, emas `#d9b66d`
  untuk badge VIP/tag; tombol utama gradasi cyan.
- **Kartu statistik** (4 kartu, grid responsif): Spesifikasi & RAM,
  Total Akun (angka besar + chip hitungan per protokol), Mau Kedaluwarsa
  (angka kuning), Status Layanan Inti (pil dengan **dot ON hijau /
  OFF merah**, termasuk Hysteria2). Member tetap hanya melihat 2 kartu
  miliknya sendiri (tanpa info server/layanan).
- **Tabel akun rapi**: `Daftar akun aktif` kini `<table>` sungguhan
  (kolom Protokol / Akun / Kuota / Berakhir / Aksi) dengan **badge
  protokol berwarna** (SSH biru, SlowDNS ungu, VLess cyan, VMess teal,
  Trojan rose, Shadowsocks emas, Hysteria2 fuchsia) dan hover baris;
  di HP tabel bisa di-scroll horizontal di dalam `.table-wrap` supaya
  tidak pecah. Tab filter memakai pil (aktif = cyan penuh).
- **Form buat akun berkelompok**: 3 seksi berlabel — "1 · Identitas
  akun" (jenis/username/password), "2 · Masa aktif & batas"
  (hari/IP/kuota), "3 · Trial (opsional)" — plus hint yang menyebut
  SS (UUID otomatis) dan Hysteria2 (password otomatis).
- **Navigasi rapi**: pil "BUAT AKUN" (aktif cyan) + tombol Keluar di
  kanan; header memakai tombol Backup + Refresh ghost; login menyebut
  semua 7 protokol.
- **Responsif**: grid statistik 4 → 2 → 1 kolom (≤900px / ≤420px),
  form 2 → 1 kolom, hero menumpuk, dan pil VIP disembunyikan di layar
  kecil (≤640px).
- `index.html` (landing statis): tambah chip **Hysteria2**, CTA menyebut
  "SSH · Shadowsocks · Hysteria2 · Member Area", dan panel menyebut
  semua 8 layanan termasuk "Hysteria2 (QUIC/UDP 443)".

### File yang diubah
- `vip/web-portal/app.py` — CSS `page_shell` ditulis ulang;
  `header_block`, `stats_block`, `list_block`, `nav_block` ditulis
  ulang (kelas CSS baru, markup sama); `dashboard_html` (seksi form +
  hint); `login_html` (teks).
- `vip/web-portal/index.html` — chip + penyebutan Hysteria2.

### Batas yang jujur
- Tampilan baru baru diperiksa lewat render HTML server lokal
  (dashboard 200, semua string/kelas baru ada di HTML) dan pemanggilan
  fungsi langsung (`list_block`/`stats_block`/`yaml_block`/
  `account_result_block` dengan akun SS + Hysteria2 palsu).
  Belum dilihat di browser HP asli — periksa di layar kecil sungguhan
  (terutama tabel akun + grid statistik) sebelum dipakai luas.

---
Catatan untuk tim berikutnya:
- Format DB Shadowsocks berbeda dari protokol Xray lain: `/etc/shadowsocks/.shadowsocks.db` berisi `### user exp uuid` (4 field), sementara `.vless.db`/`.vmess.db`/`.trojan.db` berisi `### user exp uuid quota ip` (6 field). `cekakun` dan `renewss` memakai format 4 field; portal (`do_list`) belum membaca SS sama sekali.
- `do_renew` memperpanjang dari tanggal berakhir LAMA (bila akun sudah kedaluwarsa, hasil akhirnya lebih pendek dari jumlah hari yang diminta). Ini konsisten dengan semua skrip `renew*` menu — sengaja tidak diubah di paket ini; bila mau diubah, ubah serentak di helper + menu.
- File yang tidak diperbaiki tapi mencurigakan (lihat laporan koordinator): cron `/etc/cron.d/limit_ip` → `/usr/local/sbin/limit-ip` (jalur instalasi belum terverifikasi), `delexp` menulis log append-only ke `/usr/local/bin/alluser` + `deleteduser`, TOCTOU batas member (cek lalu buat, tanpa kunci antar-proses), `do_list` membaca DB tanpa kunci (bisa membaca sesaat saat create menulis ulang), `find_expired_accounts` tidak mencakup trial berbasis menit (ditangani `do_list` saat listing).

## E. Redesign Tampilan Menu Terminal (CLI)

## Pendekatan: satu helper bersama + fallback

- **Baru: `vip/menu/ui-theme`** — fungsi `ui_title`, `ui_end`, `ui_sep`,
  `ui_section`, `ui_row`, `ui_center`, `ui_item`, `ui_kv`, `ui_kv_plain`,
  `ui_divider`, `ui_ok`, `ui_err`, `ui_note`.
  - Lebar kotak adaptif mengikuti terminal, dijepit **54–60 kolom** (pola
    `menu/menu`).
  - Warna hanya diisi default bila variabel belum diset, jadi tema
    `[11] COLOUR` (`menu-color.conf`) selalu menang; tidak ada warna baru
    yang di-hardcode.
  - Setiap script memuat helper secara aman (`[[ -f ... ]] && . ... || true`)
    dan membawa **blok fallback** berisi fungsi yang sama dengan gaya polos
    (tanpa kotak) bila helper tidak ditemukan — script tetap jalan di
    instalasi lama. Sudah dibuktikan dengan uji render tanpa `ui-theme`.
- **`vip/setup.sh`**: `ui-theme` ditambahkan ke `MENU_FILES` (satu baris).
- Link panjang (`vmess://`, `vless://`, `trojan://`, `ss://`, `hysteria2://`)
  tetap di luar kotak (unboxed), dipisah `ui_divider`, karena ~400 karakter
  akan meluber dari kotak mana pun.
- Baris yang di-`tee` ke `/etc/user-create/user.log` (Remarks/Domain/Password/
  Link/Expired): label + nilai dipertahankan persis; hanya bingkai/pembatas/
  spasi di sekitarnya yang berubah (diverifikasi label-per-label di `addss`:
  18 baris KV identik).

## File yang diubah (48 diubah + 1 baru + 1 baris setup.sh)

- **Helper baru**: `menu/ui-theme`.
- **Submenu (8)**: `m-sshws`, `m-vmess`, `m-vless`, `m-trojan`, `m-slowdns`,
  `m-ssws`, `m-hy`, `m-system`.
- **Buat akun (7)**: `addssh`, `addws`, `addvless`, `addtr`, `addslowdns`,
  `addss`, `addhy`.
- **Cek (11)**: `cekakun`, `cekssh`, `cekws`, `cekvless`, `cektr`, `cekss`,
  `cekhy`, `cekloginslowdns`, `ceklim`, `ceklimslowdns`.
  (File `cekslowdns` tidak ada di `menu/`; yang ada hanya `cekloginslowdns`.)
- **Hapus (9)**: `delssh`, `delws`, `delvless`, `deltr`, `delss`, `delslowdns`,
  `delhy`, `delexp`, `delexpslowdns`.
- **Perpanjang (7)**: `renewssh`, `renewws`, `renewvless`, `renewtr`,
  `renewss`, `renewslowdns`, `renewhy`.
- **Trial (7)**: `trial`, `trialws`, `trialvless`, `trialtr`, `trialss`,
  `trialhy`, `trialslowdns`.
- **`setup.sh`**: `ui-theme` di `MENU_FILES`.

## Contoh sebelum / sesudah

### Menu utama — TIDAK DIUBAH (sudah memenuhi target)

`menu/menu` sudah memakai lebar adaptif, header/footer seragam, nomor sejajar,
dan seksi AKUN/SISTEM/ALAT; dijadikan referensi gaya seluruh Paket E.
Mengubahnya berisiko merusak entri HYSTERIA nomor 23 (Paket B).

```
╔════════════════════════════════════════════════════════════════════════════╗
║                            ✦ NS TUNNELING VIP ✦                            ║
║ ════════════════════════════════ ◆ AKUN ◆ ════════════════════════════════ ║
║ [01] SSH MENU                       [05] SLOWDNS MENU                      ║
║ [02] VMESS MENU                     [06] SS-LIBEV                          ║
║ [03] VLESS MENU                     [23] HYSTERIA                          ║
║ [04] TROJAN MENU                                                           ║
```

### Layar buat akun — `addssh` (sebelum → sesudah)

Sebelum (kotak 39 kolom, nilai di luar kotak, tanpa pemisah):

```
╔═════════════════════════════════════╗
║ ✦ NS TUNNELING | SSH OVPN ACCOUNT ✦ ║
╚═════════════════════════════════════╝
Username         : ujicoba
Password         : ********
Host             : domain.contoh
```

Sesudah (kotak 60 kolom seragam, `ui_kv` label rata kiri 15 kolom, nilai di
dalam kotak):

```
╔══════════════════════════════════════════════════════════╗
║           ✦ NS TUNNELING | SSH OVPN ACCOUNT ✦            ║
╠══════════════════════════════════════════════════════════╣
║ Username        : ujicoba                                ║
║ Password        : ********                               ║
║ Host            : domain.contoh                          ║
║ Port OpenSSH    : 443, 80, 22                            ║
║ Port SSH WS     : 80, 8080, 8880, 2082                   ║
╚══════════════════════════════════════════════════════════╝
```

Pesan duplikat kini satu gaya: `[ERROR] Username sudah dipakai, pilih nama lain.`

### Layar cek — `cekakun vmess` (sebelum → sesudah)

Sebelum (daftar + detail tanpa bingkai, baris polos):

```
Akun VMESS yang tersedia:
 ujivm
 Host         : domain.contoh
 Username     : ujivm
 UUID         : 11111111-1111-1111-1111-111111111111
```

Sesudah (judul kotak + `ui_kv` sejajar, link di luar kotak):

```
╔══════════════════════════════════════════════════════════╗
║                    ✦ CEK AKUN VMESS ✦                    ║
╠══════════════════════════════════════════════════════════╣
║ Host            : domain.contoh                          ║
║ Username        : ujivm                                  ║
║ UUID            : 11111111-1111-1111-1111-111111111111   ║
║ Berakhir        : 2026-12-30                             ║
║ Batas IP        : 2 IP                                   ║
║ Kuota           : 5 GB                                   ║
╚══════════════════════════════════════════════════════════╝
────────────────────────────────────────────────────────────
Link TLS : vmess://...
```

### Submenu — `m-vmess` (sebelum → sesudah)

Sebelum: kotak hardcode 52 kolom, nomor `[1]` tidak sejajar dengan `[10]`.
Sesudah: kotak 60 kolom via `ui_title`/`ui_item`, nomor `[ 1]`..`[ 0]` sejajar,
`[ 0]` merah seperti menu utama.

## Bug tampilan lama yang ikut diperbaiki

- `trial`, `trialws`, `trialvless`: judul kotak secara harfiah menampilkan
  perintah `read -p " Menit : " pup` (baris `║ ✦ read -p ... ✦ ║` lebar 41
  kolom di dalam kotak 60) — baris itu dihapus; kini hanya satu kotak
  `SET EXPIRED IN MINUTES` dengan prompt `read -p " Menit : " pup` tetap di
  dalamnya. `trialtr`/`trialslowdns` disamakan polanya.
- `m-vmess`: blok helper + fallback tidak pernah tersisip saat transformasi
  (script memakai `ui_*` tanpa definisi → `ui_title: command not found` saat
  opsi [6] Cek User Vmess) — blok disisipkan; kotak menu utama 52 kolom dan
  kotak header `userws` 42 kolom ikut diganti `ui_*`.
- Blok fallback di 7 submenu memakai bentuk
  `: "${RD:='\033[38;5;196m'}"` yang menyimpan kutip literal dalam nilai,
  sehingga render tanpa `ui-theme` menampilkan `''[ 0]` — diperbaiki ke
  `: "${RD:=\033[38;5;196m}"` di semua file.
- `m-trojan`: baris kotak nyasar sebelum menu dihapus. `m-slowdns`: item
  `[10]Konfigurasi` tanpa spasi disejajarkan. `m-ssws`: "Renew shadow
  Account" → "Renew Shadow Account". `m-system`: "CREAT SLOWDNS" →
  "CREATE SLOWDNS", "MONITOR BANWITH" → "MONITOR BANDWIDTH". `cekssh`:
  header OVPN UDP `"sername"` → `"Username"`. `ceklimslowdns`: baris penutup
  korup (mojibake) diganti `ui_divider`. Semua `renew*`: header tabel
  `User/Expired` ditambahkan.

## Yang sengaja TIDAK diubah

- `menu/menu` (sudah sesuai target; melindungi HYSTERIA 23 Paket B), `xp`
  (bukan layar menu; blok expiry Hysteria Paket B utuh — 8 kemunculan
  `hysteria` sama sebelum/sesudah), `member`/`memberslowdns` (di luar
  cakupan), `change-color` (pengatur tema).
- Semua `read` prompt, urutan input, nama perintah/file, format `.db`/
  config/link, logika, dan teks kunci baris `tee` — diverifikasi dengan
  `diff`: 0 perintah `read` berubah, 0 baris logika
  (`grep`/`sed -i`/`systemctl`/`useradd`/`userdel`/`passwd`/`chage`/`awk`)
  berubah.
- File di luar cakupan yang masih memakai kotak hardcode (`bw`, `kontol`,
  `pasangdomain`, `prot`, `tendangslowdns`, `web-accounts`, `menu-backup`)
  tidak disentuh.

## Verifikasi

- `bash -n`: lolos untuk **semua 83 file** di `menu/` + `setup.sh`.
- Uji render: 57 layar dijalankan di namespace palsu (fake VPS root:
  `/etc/xray`, `/etc/hysteria`, `.db`, `access.log`, `auth.log` palsu;
  stub `curl`/`systemctl`/`useradd`/`passwd`/`chage`/`column`/
  `ns-tunneling-create-user`) — menu utama, 8 submenu (+ opsi [6]/[8]
  `m-vmess`, opsi [10] `m-slowdns` kosong & terisi), 7 `add*`, 12 `cek*`
  (termasuk picker `cekakun`), 9 `del*` (+ `delexp`/`delexpslowdns`), 7
  `renew*`, 7 `trial*`, dan 1 tes fallback tanpa `ui-theme` — semua
  exit 0, kotak 60 kolom konsisten, tanpa error perintah.
- Sisa baris >62 kolom yang dibiarkan: kalimat status asli (`delexpslowdns`
  69 karakter, pesan error NS `m-slowdns` 72 karakter), baris data yang
  wajib utuh (Payload `trial` 88 karakter), link `vmess://` (unboxed
  sesuai desain), dan menu utama 78 kolom (adaptif, tidak diubah).
- **Belum dites di VPS asli.**
