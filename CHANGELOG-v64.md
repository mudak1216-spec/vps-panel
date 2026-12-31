# CHANGELOG v64 — Perbaikan auto-pointing Cloudflare 404

## Gejala (NS Installer v1.3.8, 17 Des 2026)

Kredensial valid dan zona ditemukan, lalu `curl: (22) ... error: 404`
beruntun dan `GAGAL A <host>`, semua record gagal dibuat.

## Penyebab

Di `install-slowdns-merged`, `cf_zone_lookup()` hanya mengisi
`CF_ZONE_ID_FOUND`, sedangkan `cf_upsert_record()` membangun URL dari
`CF_ZONE_ID` yang masih kosong: `/zones//dns_records` -> 404 dari API
Cloudflare (3 percobaan x GET+POST = 6 baris 404 per record).
`curl -f` juga membuang body error sehingga alasannya tidak terlihat.

## Perbaikan

- `cf_zone_lookup()` kini mengisi `CF_ZONE_ID` + `CF_ZONE_NAME`.
- `cf_upsert_record()` menolak jalan bila zone ID kosong dan
  menyimpan pesan error API ke `CF_LAST_ERROR`; baris `GAGAL ...`
  menampilkan alasannya.
- `cf_api()` (install-slowdns-merged + cf-lib.sh) tidak lagi memakai
  `curl -f`, jadi body error JSON bisa dibaca dan tidak ada spam 404.
- `install-nsdns.sh` menampilkan alasan bila record A/NS gagal.

## Verifikasi

Mock API Cloudflare lokal: lookup zona mengisi zone ID, upsert A dan
NS POST ke `/zones/<id>/dns_records` berhasil. Belum dites di VPS
nyata; jalankan Update Panel v64 / NS Installer v1.3.9 lalu ulangi
auto-pointing — record A host + NS SlowDNS/NSDNS harus terbuat.
