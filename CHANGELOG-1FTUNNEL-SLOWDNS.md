# NS TUNNELING VIP — SlowDNS 1FTunnel (kedua)

## v11 — Port pola v9 standalone ke panel + hapus hardcode lotnok (2026-12-07)

- **Port pola v9 standalone** (fungsi `dns_tag()`, `url_encode()`,
  `ssh_link()` / `xray_link()` dari `slowdns` standalone) ke skrip panel.
  dnstt panel TETAP di loopback (dispatcher userspace) -- perbaikan bind
  `:5300` v9 standalone TIDAK berlaku di panel dan TIDAK di-port.
- **#1 Host domain di output akun:** `addslowdns`, `trialslowdns`,
  `cekakun`, `addws`, `addvless`, `addtr`, dan helper portal
  `web-portal/create-account` memakai domain Host VPS
  (`/etc/xray/domain`); bila file kosong, pakai IP VPS (curl
  icanhazip / `hostname -I`). Helper tidak lagi menimpa Host dengan
  nilai kosong.
- **#2 Judul blok info server:** judul pra-prompt di `menu/addslowdns`
  dibedakan jadi `NS TUNNELING | SLOWDNS SERVER` (blok hasil akun tetap
  `NS TUNNELING | SLOWDNS ACCOUNT`).
- **#3 Auto-pointing (menu [23] opsi 6 baru):** `menu/m-slowdns-1ftunnel`
  opsi 6 `Pointing DNS 4 Domain ke Host VPS (Cloudflare)` -- NS keempat
  domain yang sudah ada (tunnel 1FTunnel, Xray, HC, SlowDNS lama)
  diarahkan ke Host VPS. Kredensial Cloudflare dimasukkan saat jalan,
  TIDAK disimpan. Validasi dulu lewat lookup zona (timeout 15 dtk,
  retry 3x); bila kredensial/zona salah, pesan error API asli
  ditampilkan dan berhenti SEBELUM record apa pun diubah. Tiap record
  di-upsert (PUT bila sudah ada, POST bila belum) dan dilaporkan
  berhasil/gagal per record.
- **#4 systemd-resolved:** installer 1FTunnel kini mengecek idempotent
  (pola yang sama seperti `slowdns/nameserver:71-78`): bila resolved
  aktif / `resolved.conf` ada, tulis drop-in `noslowdnsconflict.conf`
  (`DNSStubListener=no`) + restart resolved. `slowdns/nameserver`
  TIDAK diubah.
- **#5 Pola DNS NS -> Host VPS (MIGRASI -- baca ini dulu):** target NS
  kini Host VPS di installer (pesan akhir), `menu/m-slowdns-1ftunnel`
  opsi 2 (`show_info`), pesan updater, dan `menu/pasangdomain`
  (NS SlowDNS -> domain Xray = Host VPS; A record `ns-xxxx` tidak lagi
  dibuat). **Record NS lama yang menunjuk ke self-NS (`ns.<parent>`)
  HARUS diganti ke Host VPS** -- jalankan menu [23] opsi 6, atau ubah
  manual di Cloudflare (NS `<tunnel>` / `<nsx>` / `<slow>` / `<ns-lama>`
  -> `<Host VPS>`). Self-NS TERBUKTI RUSAK (SERVFAIL, 2026-12-06).
- **#6 INFO SISTEM:** `menu/m-slowdns-1ftunnel` opsi 2 kini menampilkan
  seksi INFO SISTEM (Host, IP, OS, uptime, RAM, load) gaya panel --
  TANPA kotak v9.
- **#7 Host + NS Xray di blok akun:** label `Domain` -> `Host` di
  `addws`/`addvless` (`Host/IP` -> `Host` di `addtr`); baris lama
  `Xray Dns`/`Pubkey` (yang menampilkan NS/pubkey SlowDNS lama dan
  menyesatkan) diganti `NS Xray` + `Pub Key 1FTunnel`; bila 1FTunnel
  belum dipasang, nilainya `-` dan SlowDNS Link tidak ditampilkan.
- **#11 Tag DNS nama akun:** `dns_tag()` di-port ke `addws`/`addvless`/
  `addtr` + `emit_links` helper portal; dipakai di field `dns`
  (`8.8.8.8:53#<tag>`) link VMess dan baris `DNS` di blok Xray.
  (Tidak ada `idl2` di panel -- murni penambahan.)
- **#12 Link ssh:// + SlowDNS Link:** `addslowdns`/`trialslowdns`/
  `cekakun` (SlowDNS) menampilkan `SSH Link:`
  (`ssh://user:pass@host:22?slowdns=<ns>&slowdnskey=<pubkey>#user`,
  semua komponen URL-encoded, NS + pubkey SlowDNS lama);
  `addws`/`addvless`/`addtr` + helper portal (`link_slowdns`) menampilkan
  `SlowDNS Link:` (VLESS/Trojan port 80 + `slowdns`/`slowdnskey`;
  VMess JSON port 80 + `slowdns`/`slowdnskey`/`dns`).
- **#10 Hapus hardcode domain lotnok:** template
  `slowdns-1ftunnel/dnstt-1ftunnel.service` kini memakai placeholder
  `__XRAY_DOMAIN__`/`__HC_DOMAIN__`; installer + updater (c3)
  mensubstitusi ketiganya (tunnel + Xray + HC) dan GAGAL bila placeholder
  tersisa. Domain Xray/HC instalasi BARU diturunkan dari Host VPS
  (`nsx.<parent-host>` / `slow.<parent-host>`); instalasi LAMA memakai
  nilai tersimpan di `/etc/dnstt-1ftunnel/{xray,hc}-domain` (TIDAK diubah
  otomatis -- menggantinya diam-diam akan memutus DNS Xray/HC yang
  sudah terlanjur dibuat).
- **TIDAK diubah:** #8 banner SSH (panel sudah lebih kaya), #9 prompt
  day/IP/kuota Xray (sudah ada). TIDAK disentuh: `slowdns-dispatch.py`,
  `slowdns-dispatch.service`, `slowdns.service.dispatch`,
  `media/ns-dns53-apply`, `media/issue.net`, `media/sshd`,
  `slowdns/nameserver`, `setup.sh`.
- **Updater v11** memasang semua file di atas secara idempotent (backup
  sebelum timpa, TIDAK menghapus database akun, TIDAK menjalankan
  `setup.sh`) + helper portal ke
  `/usr/local/sbin/ns-tunneling-create-user` (0750) + salinan tree.

## v10 — Hapus bind PUBIP ns-dnsfwd + diagnosa cek-browsing (2026-12-06)

- **v10 adalah HARDENING + DIAGNOSA, BUKAN perbaikan browsing.** Audit
  2026-12-06 membuktikan semua hop browsing PASS di simulasi VM dengan
  v9 (rewrite DNS UDPGW, ns-dnsfwd UDP+TCP, mux/Dropbear, dnstt/mux,
  iptables/NOTRACK, OUTPUT redirect); tidak ada cacat browsing baru.
  Penentu browsing tetap tes HP (NS ns-1f -> akun `id` + v9).
- **Konflik bind laten `ns-dnsfwd` di PUBIP:53 (terbukti, tes T5
  winner-takes-all):** `install-dnsfwd.sh` dan `install-dns53-split.sh`
  (versi lama) menulis `ExecStart=... ns-dnsfwd 127.0.0.1 ${PUBIP} ...`
  sehingga ns-dnsfwd ikut mengikat IP publik VPS. Karena ns-dnsfwd
  memakai SO_REUSEADDR, bila ia restart setelah dispatcher SlowDNS,
  ia merebut PUBIP:53 dan query terowongan masuk ke forwarder DNS,
  bukan ke dnstt -- terowongan SlowDNS mati mendadak. BUKAN penyebab
  gagal browsing sekarang (terowongan konek = dispatcher sedang menang),
  tapi hazard nyata + eksposur open-resolver. (Catatan: `setup.sh` v58
  sendiri sudah loopback-only sejak awal; hanya kedua installer di atas
  yang mengikat PUBIP.)
- **Perbaikan:** kedua installer kini menulis ExecStart loopback-only
  (`ns-dnsfwd 127.0.0.1` / `ns-dnsfwd 127.0.0.1 127.0.0.1:5353`); probe
  di `install-dnsfwd.sh` kini hanya menguji 127.0.0.1. Updater v10
  menulis ulang ExecStart service ns-dnsfwd lama yang masih mengikat
  PUBIP (backup dulu, verifikasi, daemon-reload, restart).
- **Diagnosa baru `media/cek-browsing`** (hanya baca, tidak mengubah
  apa pun di VPS): 6 hop PASS/FAIL/SKIP -- (1) ketujuh service,
  (2) DNS via ns-dnsfwd, (3) DNS via UDPGW (frame BadVPN),
  (4) TCP via mux/Dropbear, (5) outbound VPS, (6) iptables + konflik
  pendengar PUBIP:53. Terpasang ke `/usr/local/bin/cek-browsing`
  (0755) + salinan tree. Jalankan `bash /usr/local/bin/cek-browsing`
  bila browsing gagal dan kirim hop yang FAIL.

## v9 — Guard connect() ns-udpgw: satu paket UDP tak-terjangkau tidak lagi membunuh sesi (2026-12-05)

- **Bug `media/ns-udpgw` (terbukti lewat tes live):** `UdpLink.__init__`
  memanggil `connect()` tanpa try/except; satu paket UDP ke destinasi
  tanpa rute (mis. QUIC Chrome ke IPv6, VPS tanpa egress IPv6) melempar
  OSError yang ditelan `except OSError: pass` di `handle_client`, lalu
  `finally` menutup SEMUA link + koneksi TCP klien — seluruh sesi UDPGW
  mati diam-diam tanpa jejak error. Gejalanya persis seperti laporan:
  konek + ping jalan, browser tidak bisa buka apa-apa, log aplikasi
  hanya ping tanpa error, journal `udp-mini-1` nol baris DNS sejak
  restart (sesi kemungkinan mati pada paket QUIC pertama).
- **Perbaikan:** `connect()` dibungkus try/except — link yang gagal
  connect ditandai mati saja (paketnya dibuang), sesi tetap hidup;
  pembuatan `UdpLink` di `handle_client` juga dibungkus (sabuk
  pengaman) — paket dilewati, loop lanjut. Rewrite DNS v7, cleanup
  NOTRACK v8, dan perilaku lain tidak berubah. Salinan heredoc di
  `install-udpgw-python.sh` disinkronkan byte-identik.

## v8 — Cleanup NOTRACK raw UDP 53 + redirect ns-dnsfwd dipertahankan (2026-12-05)

- **Cleanup NOTRACK raw UDP 53 sisa instalasi HC lama:** `media/ns-dns53-apply`
  kini menghapus aturan NOTRACK (tabel raw) untuk UDP port 53 sebelum
  memasang aturan DNS. NOTRACK melewati conntrack, sedangkan REDIRECT
  (nat) butuh conntrack — jadi NOTRACK membuat REDIRECT tidak pernah
  terpakai (query nyasar ke socket lama). Rule HC lama memakai qualifier
  `-i`/`-d` dan sintaks `-j CT --notrack`, sehingga cek exact-match
  `-C ... -j NOTRACK` tidak menangkapnya; cleanup ini membaca daftar
  aturan mentah (`iptables -t raw -S`) dan menghapus baris yang cocok
  port 53 + NOTRACK/CT --notrack (PREROUTING dport 53, OUTPUT sport 53),
  rule lain tidak disentuh. Idempotent; berjalan tiap boot lewat service
  `ns-dns53-split` (yang menjalankan `/usr/local/sbin/ns-dns53-apply`,
  disalin updater dari `media/ns-dns53-apply` yang baru).
- **TIDAK ada OUTPUT redirect ke dnstt di panel (diverifikasi):** seluruh
  tree diperiksa (grep OUTPUT + REDIRECT di `media/`, `setup.sh`, dan
  updater) — satu-satunya redirect OUTPUT port 53 di panel menuju
  `ns-dnsfwd` 127.0.0.1:53 (lihat bawah). Tidak ada yang dihapus.
- **Redirect OUTPUT ke ns-dnsfwd DIPERTAHANKAN — dan alasannya:** redirect
  itu menuju forwarder DNS ASLI (`ns-dnsfwd`, meneruskan ke 8.8.8.8 /
  1.1.1.1), BUKAN ke engine dnstt. dnstt hanya menjawab nama yang
  berakhiran domain terowongan (NXDOMAIN untuk sisanya) — itulah cacat
  yang diperbaiki fungsi user di script standalone/KLMPK. ns-dnsfwd
  menjawab nama apa pun via DNS publik, jadi redirect ke sana TIDAK
  punya cacat itu; ia berfungsi sebagai safety net untuk DNS HP lewat
  UDPGW dan query DNS operator. Menghapusnya bukan bagian dari perbaikan
  ini dan berisiko regresi, jadi dipertahankan (TCP/53 + UDP/53, dengan
  RETURN exclusion 127.0.0.1/8.8.8.8/1.1.1.1).
- Selain itu v8 sama dengan v7 (binary sc-fast25, jalur HC, jalur Xray,
  intersepsi DNS ns-udpgw, CEK AKUN). Tidak ada file lain yang berubah
  kecuali `media/ns-dns53-apply`, `update-1ftunnel-slowdns.sh`, dan
  changelog ini. `media/ns-dns53-apply` kini identik di semua tree
  (sebelumnya tree v58.2 tidak punya bagian redirect UDP v6).

## v7 — Binary sc-fast25 + jalur HC + intersepsi DNS + CEK AKUN (2026-12-05)

- **Binary dnstt diganti ke sc-fast25** (dari modul KLMPK SlowDNS yang
  diunggah user; dnstt v1.20260501.0 + 1FORCR sc-fast25, Go 1.27.3).
  Kunci/path/flag sama; flag baru `-seal-upstream` TIDAK dipakai (tidak
  ada API AutoSC yang jalan). Verifikasi statis: flag = sc-fast22 +
  satu flag baru, prologue Noise dan app-lock identik, Go sama. Binary
  lama dicadangkan updater ke
  `/usr/local/bin/dnstt-1ftunnel.sc-fast22.bak` (rollback: stop service,
  salin kembali, start service). **CATATAN: sc-fast25 TIDAK mengubah
  hasil browsing** — tidak ada fitur DNS baru di dalamnya; perbaikan
  DNS tetap intersepsi ns-udpgw di bawah.
- **Jalur HC / HTTP Custom aktif:** server HC resmi vendor (binary
  `slowdns-hc`) dipasang sebagai relay loopback 127.0.0.1:15353 dengan
  upstream mux 127.0.0.1:10053, domain `slow.lotnok.ccwu.cc`, kunci
  SENDIRI di `/etc/slowdns-hc/` (bukan kunci 1FTunnel). Dispatcher
  merutekan suffix `slow` (file `/etc/dnstt-1ftunnel/hc-domain`) ke
  backend yang sama 127.0.0.1:5300; dnstt-1ftunnel meneruskan sesi HC
  lewat `-hc-upstream`. HC TIDAK bind UDP 53 langsung dan TIDAK
  menambah aturan NAT/firewall. **Masih dibutuhkan:** record NS di
  Cloudflare `slow.lotnok.ccwu.cc -> id.lotnok.ccwu.cc` (DNS only)
  sebelum tes HC. Tes: HTTP Custom mode SLOWDNS Automatic dengan NS
  slow.lotnok.ccwu.cc + pubkey HC.
- **Intersepsi DNS di ns-udpgw (best-effort):** tujuan port 53 dari
  terowongan kini ditulis ulang ke 8.8.8.8:53 (IPv4) di dalam gateway
  UDP, sementara alamat tujuan asli tetap dipakai untuk atribusi
  balasan. Ini menutup celah IPv6/DNS64 yang tidak dicakup redirect v6
  (DNS operator HP tidak bisa keluar dari VPS tanpa egress IPv6).
  Hanya port 53 yang ditulis ulang. CATATAN: belum terbukti memperbaiki
  browsing — tes dari HP tetap penentu.
- **Persistensi boot + verifikasi gateway UDP:** updater kini menyalin
  `media/ns-dns53-apply` ke `/usr/local/sbin/ns-dns53-apply` (dijalankan
  service ns-dns53-split saat boot), memastikan ns-dns53-split
  di-enable, dan menjalankan `netfilter-persistent save` bila ada.
  Updater juga memverifikasi udp-mini-1/2/3 menjalankan ns-udpgw
  (bukan binary udp-mini lama) dan memperbaikinya bila perlu.
- **CEK AKUN bisa daftarkan ulang akun sistem:** bila database
  `/etc/ssh/.ssh.db` kosong tapi ada akun sistem (UID >= 1000) di
  `/etc/passwd`, cekakun kini menawarkan "Daftarkan ulang akun sistem
  ke database? [Y/n]". Per akun: tanya password (wajib, kosong =
  lewati; password tidak bisa dibaca dari sistem), tanya masa aktif
  (default 365 hari), tulis baris `#ssh#` baru (kuota 0, IP 0 = tanpa
  batas), sinkronkan `chage -E`, dan atur penanda SlowDNS bila
  proto slowdns (supaya muncul di daftar helper). Setelah itu daftar
  diambil ulang dan alur normal dilanjutkan. Bila ditolak, panduan
  lama (restore via menu [09] / buat akun baru) tetap ditampilkan.
- **Tampilan akun:** blok info akun SlowDNS (addslowdns, trialslowdns,
  cekakun) kini juga menampilkan NS HC + Pub Key HC bila HC terinstal,
  di bawah blok 1FTunnel. Tidak ada baris lama yang diubah.
- Chain iptables KLMPK (`SCKLMPK_SLOWDNS`) TIDAK dipakai — akan merusak
  ns-dnsfwd + redirect v6. Layout standalone KLMPK TIDAK dipakai —
  integrasi panel, dispatcher, jalur Xray, dan dual SlowDNS tetap.

## v6 — Jalur Xray + aturan DNS UDP/53 permanen (2026-12-05)

- **Jalur Xray aktif** pada server sc-fast22 yang sudah ada (binary TIDAK
  diganti — sc-fast22 sudah punya flag `-xray-domain` / `-xray-route`).
  Domain Xray: `nsx.lotnok.ccwu.cc` (kunci sama dengan kunci 1FTunnel).
  Rute: `/vless=127.0.0.1:10001` (VLESS), `/vmess=127.0.0.1:10002`
  (VMess), `/trojan-ws=127.0.0.1:10003` (Trojan) — sesuai inbound Xray
  WS loopback tanpa TLS di `media/config.json` (JANGAN pakai contoh
  PANDUAN mentah: contoh itu menukar port vmess/vless dan memakai
  `/trojan` bukan `/trojan-ws`). Service `dnstt-1ftunnel.service`
  ditambah flag Xray sebelum domain SSH; dispatcher merutekan suffix
  `nsx` (file `/etc/dnstt-1ftunnel/xray-domain`) ke backend yang sama
  127.0.0.1:5300. **Masih dibutuhkan:** record NS di Cloudflare
  `nsx.lotnok.ccwu.cc -> vip.lotnok.ccwu.cc` sebelum tes Xray.
- **Aturan DNS UDP/53 permanen (best-effort):** `media/ns-dns53-apply`
  kini juga mengalihkan outbound UDP/53 ke ns-dnsfwd 127.0.0.1:53
  (RETURN untuk 127.0.0.1/8.8.8.8/1.1.1.1 lalu REDIRECT; satu `-d` per
  aturan). CATATAN: redirect ini TIDAK terbukti memperbaiki browsing —
  tes manual 2026-12-05 tidak dengan sendirinya membuat browser bisa
  dibuka. Tidak ada aturan ip6tables (VPS tanpa egress IPv6).
- Jalur HC TIDAK disentuh. Domain SSH, kunci, mux, akun, dan SlowDNS
  lama TIDAK disentuh.

## Ringkas

Panel kini punya **dua SlowDNS yang jalan berdampingan**:

|  | SlowDNS lama | SlowDNS 1FTunnel (baru) |
|---|---|---|
| Server | dnstt biasa (`/etc/slowdns/dnstt-server`) | dnstt + patch 1FORCR sc-fast25 (`/usr/local/bin/dnstt-1ftunnel`) |
| Dengar | 127.0.0.1:5301 (dulu PUBIP:53) | 127.0.0.1:5300 |
| NS domain | `/etc/slowdns/nsdomain` | `/etc/dnstt-1ftunnel/tunnel-domain` |
| Kunci publik | `/etc/slowdns/server.pub` | `/etc/dnstt-1ftunnel/server.pub` |
| Service | `slowdns.service` | `dnstt-1ftunnel.service` |
| Klien | semua klien dnstt | 1FTunnel 0.7.22+ (atau semua klien bila App Lock OFF) |

Keduanya berbagi **akun SSH yang sama** (dibuat di menu [05]) dan **multiplexer
yang sama** (127.0.0.1:10053 → Dropbear :109 / nginx :1010). Yang membagi
port UDP 53 adalah **dispatcher baru** `slowdns-dispatch.service`: ia membaca
QNAME tiap query dan meneruskan datagram utuh ke backend yang suffix-nya
cocok; suffix tidak dikenal di-DROP (sama seperti dnstt sekarang).

Kenapa perlu server kedua: klien 1FTunnel 0.7.22+ memakai handshake khusus +
tipe record ekstra yang hanya ada di server patch 1FORCR sc-fast25 — server
dnstt biasa tidak memahaminya, sehingga SlowDNS panel tidak konek di 1FTunnel
(padahal akun lain konek). File server berasal dari modul KLMPK SlowDNS yang
diunggah user (dnstt v1.20260501.0 + 1FORCR sc-fast25; sha256 amd64
`92bc27da…`, arm64 `3d76fc0c…`); sebelumnya sc-fast22 dari paket
`1FTunnel-SlowDNS-server-sc-fast22.tar.gz` (amd64 `4a18b708…`, arm64
`e8ff391a…`). Server HC (`slowdns-hc`, sha256 `4a455c89…`) berasal dari
paket HC resmi vendor di modul yang sama.

## File baru / berubah

- `slowdns-1ftunnel/slowdns-dispatch.py` — dispatcher UDP :53 (baru)
- `slowdns-1ftunnel/slowdns-dispatch.service` — unit dispatcher (baru)
- `slowdns-1ftunnel/dnstt-1ftunnel.service` — unit server 1FTunnel (baru)
- `slowdns-1ftunnel/slowdns.service.dispatch` — template unit SlowDNS lama
  versi loopback :5301 (baru)
- `slowdns-1ftunnel/install-1ftunnel-slowdns` — installer on-demand via menu
  (baru; dipasang ke `/usr/local/sbin/ns-1ftunnel-slowdns-setup`)
- `slowdns-1ftunnel/SHA256SUMS` — hash kedua binary (baru)
- `slowdns-1ftunnel/dnstt-server-linux-{amd64,arm64}` — binary server
  (DITAMBAHKAN TERPISAH setelah konfirmasi user; lihat BINARIES-README.txt)
- `menu/m-slowdns-1ftunnel` — menu baru (baru)
- `menu/menu` — entri baru [23] SLOWDNS 1FTUNNEL (nomor lain tidak digeser;
  di VPS ditambal DI TEMPAT oleh update installer, bukan ditimpa utuh)
- `menu/update-menu`, `setup.sh` — `m-slowdns-1ftunnel` ditambah ke MENU_FILES
  (juga ditambal di tempat oleh update installer)
- `update-1ftunnel-slowdns.sh` + `update-1ftunnel-slowdns.zip` — update ini
- v7: `slowdns-1ftunnel/slowdns-hc` (binary HC) + `slowdns-1ftunnel/slowdns-hc.service`
  (unit HC) — baru; `slowdns-1ftunnel/SHA256SUMS` kini 3 baris; `media/ns-udpgw`
  (intersepsi DNS) + `media/ns-dns53-apply` (tetap, kini juga disalin ke
  /usr/local/sbin/ saat update); `update-1ftunnel-slowdns.sh` diperluas (tukar
  binary + pasang HC + persistensi boot + verifikasi gateway UDP).

## Cara pasang di VPS

```bash
unzip -o update-1ftunnel-slowdns.zip -d update-1ftunnel-slowdns
cd update-1ftunnel-slowdns
bash update-1ftunnel-slowdns.sh   # hanya menyalin file; TIDAK menyentuh service
menu                               # [23] SLOWDNS 1FTUNNEL -> opsi 1, isi tunnel domain
```

Update installer memverifikasi sha256 kedua binary dulu; bila binary tidak
ada / hash tidak cocok, ia berhenti sebelum mengubah apa pun.

## Cara tes dari HP

1. Di 1FTunnel (>= 0.7.22), Metode koneksi SlowDNS: NS = tunnel domain,
   Public key = isi `/etc/dnstt-1ftunnel/server.pub`, Resolver otomatis,
   Tipe Otomatis, akun SSH seperti biasa.
2. Konek. Di VPS: `journalctl -u dnstt-1ftunnel -f` harus menampilkan
   `begin session`, lalu di HP `CONNECTED`.
3. SlowDNS lama harus tetap jalan: konek dengan NS lama di aplikasi lain
   (mis. NS Tunnel Pro / Injector) seperti biasa.

Perintah verifikasi di VPS:

```bash
systemctl status slowdns slowdns-dispatch dnstt-1ftunnel slowdns-mux --no-pager
ss -ulnp | grep -E ':53 |:5300|:5301'
dig NS <tunnel-domain> +short   # harus jawab ns.<parent-domain>.
```

## Batas yang diketahui

- **VPS jawa (`vip.jawa.indevs.in`)**: DNS publiknya RUSAK (delegasi
  `indevs.in` ke ns1/ns2/ns3.stackryze.com mati, SERVFAIL). SlowDNS
  1FTunnel di sana JUGA tidak akan bisa di-resolve sampai nameserver
  dikembalikan ke Cloudflare. Di lotnok (DNS jalan) seharusnya bisa.
- **Belum dites di HP / VPS asli** — verifikasi di VM hanya: bash -n,
  py_compile, harness dispatcher (UDP loopback), dan `sha256sum -c`
  kedua binary. Tes `begin session` + CONNECTED dari HP masih menunggu.
- Binary SUDAH dibundel dalam zip ini (ditambahkan 2026-12-05 atas izin
  user; `sha256sum -c SHA256SUMS` OK; binary amd64 diuji jalan di
  loopback :5300 di VM build). Uji sesi penuh tetap harus dari HP karena
  UDP sendto diblokir di VM build.
- Setelah `setup.sh` penuh dijalankan ulang, salinan lib
  `slowdns.service` kembali ke template direct-:53; ulangi menu [23]
  opsi 1 untuk menerapkan migrasi loopback lagi.
- App Lock default OFF. ON = hanya 1FTunnel >= 0.7.22 (menu [23] opsi 4).

## Perbaikan 2026-12-05 — cek sha256 palsu-GAGAL (SIGPIPE + pipefail)

Gejala: di VPS, menu [23] opsi 1 selalu berhenti "Verifikasi sha256
dnstt-server-linux-amd64 GAGAL" walau `sha256sum -c SHA256SUMS` manual
menunjukkan kedua binary OK. Penyebab: installer memakai pola
`sha256sum -c ... | grep -q` di bawah `set -o pipefail` — grep -q
keluar begitu baris pertama cocok, sha256sum kena SIGPIPE (exit 141)
saat menulis baris kedua, dan pipefail menganggap cek GAGAL. File-nya
tidak pernah rusak. Perbaikan: output ditangkap dulu baru di-grep
(pola yang sama seperti update script); pola `ss | grep -q` yang sama
di langkah verifikasi akhir juga diperbaiki. Zip update dan zip panel
gabungan sesudah tanggal ini sudah berisi installer yang diperbaiki.

## Perbaikan 2026-12-05 (2) — cek :5301 gagal palsu karena race

Gejala: di VPS lotnok, installer berhenti "SlowDNS lama tidak
mendengarkan di 127.0.0.1:5301" padahal sedetik kemudian `ss`
menunjukkan dnstt-server sudah mendengarkan di :5301 (dan unit-nya
sudah benar). Penyebab: cek `ss` dilakukan SATU kali langsung setelah
`systemctl restart` — dengan Type=simple, restart kembali begitu proses
di-spawn, padahal socket baru ter-bind beberapa milidetik kemudian.
Perbaikan: ketiga cek sesudah restart (:53, :5301, :5300) memakai
fungsi `wait_listen` yang mencoba ulang sampai ~5 detik. Zip sesudah
tanggal ini sudah berisi installer yang diperbaiki.

## Perbaikan 2026-12-05 (3) — info 1FTunnel tampil bersama info akun SlowDNS

Saat membuat akun SlowDNS (addslowdns, trialslowdns) atau mengecek
akun (cekakun slowdns), blok info akun kini sekaligus menampilkan
NS 1FTunnel dan Public Key 1FTunnel — di blok yang sama dengan NS lama
+ Pub Key lama, bukan di menu terpisah. Baris 1FTunnel hanya muncul
bila 1FTunnel terinstal di VPS itu (server.pub ada dan tidak kosong);
bila belum terinstal, output akun tetap seperti sebelumnya (tidak ada
baris 1FTunnel, tidak ada error). Tidak ada baris lama yang diubah
dan tidak ada logika pembuatan akun yang berubah. Update script kini
juga menyalin ketiga skrip akun itu ke /usr/local/sbin/ + tree panel.

## Perbaikan 2026-12-05 (4) — prompt Limit IP + Limit Quota saat buat akun SlowDNS

Saat membuat akun SlowDNS (menu/addslowdns), kini ditanya Limit IP dan
Limit Quota (GB) setelah Expired (Days) — pola yang sama seperti
menu/addssh: kosong = tanpa batas (0); Limit IP harus angka 0-1000;
Limit Quota harus angka 0-100000; input salah ditolak dan diminta
ulang. Nilai yang diisi diteruskan ke helper (sebelumnya hardcode 1 IP
dan kuota 0), dan blok info akun menampilkan "Batas IP" ("N IP" atau
"Tanpa batas") dan "Kuota" ("N GB" atau "Tanpa batas") di bawah Target.
Trial (trialslowdns) tidak berubah — tetap 1 hari / 1 IP / tanpa kuota.
