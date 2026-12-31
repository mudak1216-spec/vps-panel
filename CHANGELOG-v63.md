# CHANGELOG v63 — perbaikan instal NSDNS (mux + pointing)

Perbaikan atas kegagalan nyata di VPS Ns (17 Des 2026): NSDNS aktif
tetapi instalasi dinyatakan GAGAL (exit 1) dengan
`[SELESAI DENGAN PERINGATAN] Gagal: backend multiplexer NSDNS (slowdns-mux)`
dan `NSDNS_POINTED=0`.

Akar masalah:

- VPS tersebut SlowDNS merged-nya belum pernah dikonfigurasi
  (`/etc/slowdns/nsdomain` tidak ada, log "slowdns* dilewati"), jadi
  `slowdns-mux.service` memang belum ada. `update-v62.sh` menganggap
  itu kegagalan (`fail_add`) padahal payload zip sudah memuat
  `slowdns/multiplexer.py` + `slowdns-mux.service` — hanya saja tidak
  pernah dipasang oleh jalur update.
- `NSDNS_POINTED=0`: NS Installer tidak mengirim kredensial
  Cloudflare tersimpan ke server pada instal/update panel, jadi
  server tidak bisa auto-pointing; dan record NS NSDNS juga belum
  dibuat dari HP (terverifikasi SERVFAIL dari luar, host A normal).

Perbaikan:

- `install-nsdns.sh`: `ensure_mux()` memasang multiplexer dari
  payload (`/etc/slowdns/multiplexer.py` + unit systemd), enable +
  restart, lalu verifikasi service aktif DAN port 127.0.0.1:10053
  menjawab. Kegagalan mux kini kegagalan nyata yang dilaporkan,
  bukan peringatan yang menggagalkan instalasi yang sebenarnya sehat.
  Payload mux ikut di-stage ke
  `/usr/local/lib/ns-tunneling/panel-vip/slowdns/`.
- `install-nsdns.sh`: bila pointing dari kredensial tidak jalan,
  delegasi dikonfirmasi lewat DNS-over-HTTPS publik (Cloudflare +
  Google, record NS); record yang sudah dibuat NS Installer dari HP
  kini terdeteksi sebagai `NSDNS_POINTED=1`.
- `update-v63.sh`: payload mux wajib ada + di-stage, verifikasi
  service kunci selalu mencakup `slowdns-mux` bila NSDNS dipasang
  (slowdns/slowdns-hc hanya bila merged terkonfigurasi).
  `update-v62.sh` di paket yang sama juga tidak lagi menggagalkan
  instalasi karena mux belum ada.
- `setup.sh`: payload mux ikut di-stage bersama payload NSDNS.
- NS Installer v1.3.8: kredensial Cloudflare tersimpan dikirim
  sebagai env `CF_EMAIL`/`CF_API_KEY` pada instal baru, mode update,
  dan update panel (bawaan/pilihan), sehingga server auto-pointing
  record NS NSDNS sendiri. Paket update bawaan naik ke v63.
