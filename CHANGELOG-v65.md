# CHANGELOG v65 — Perbaikan sertifikat: A record basi (IP lama)

## Gejala (17 Des 2026)

Menu fixcert gagal:

```
ogn5.nsstorevpn.pp.ua: Invalid status. Verification error details:
222.167.203.251: Fetching http://ogn5.nsstorevpn.pp.ua/.well-known/
acme-challenge/...: Timeout during connect (likely firewall problem)
Gagal menerbitkan sertifikat untuk ogn5.nsstorevpn.pp.ua.
```

Padahal VPS aktif `indo` = 103.157.146.181. A record host masih
menunjuk IP VPS lama 222.167.203.251 (terkonfirmasi DoH Cloudflare +
Google), jadi validasi standalone HTTP-01 pergi ke IP lama dan
timeout di sana. Bukan firewall VPS ini.

Penyebab urutan: `pasang_ssl` (setup) dan menu fixcert/addhost
langsung `--standalone` tanpa memastikan A host menunjuk VPS ini;
auto-pointing SlowDNS baru jalan sesudahnya (ssh_slow), dan pointing
dari aplikasi mengganti nama random bila record lama bentrok,
meninggalkan nama lama (yang dipakai panel) tetap basi.

## Perbaikan

- Helper baru `menu/ns-cert-lib` dipakai fixcert, addhost,
  `setup.sh:pasang_ssl`, dan `update-v65.sh`:
  1. Bila kredensial Cloudflare tersedia (env NS Installer
     `CF_EMAIL`+`CF_API_KEY`/`CF_API_TOKEN`, alias `CLOUDFLARE_*`/
     `SLOWDNS_CF_*`, atau prompt interaktif fixcert), auto-pointing
     dulu: **semua** record A host diperbarui ke IP publik VPS ini
     (DNS-only), di tempat, bukan ganti nama.
  2. Sertifikat diterbitkan via **DNS-01 Cloudflare** (`dns_cf`),
     tidak tergantung A record/propagasi/port 80; nginx/haproxy
     tidak dimatikan. Kredensial yang acme.sh simpan ke
     `account.conf` dihapus lagi (tidak disimpan di VPS).
  3. DNS-01 gagal → fallback standalone sesudah menunggu A terlihat
     menunjuk IP VPS ini.
  4. Tanpa kredensial dan A terbukti menunjuk IP lain → berhenti
     dengan pesan jelas + cara memperbaiki, bukan timeout standalone
     (`NS_CERT_FORCE_STANDALONE=1` untuk memaksa).
  5. `/root/.acme.sh` tidak lagi dihapus tiap fixcert; sertifikat
     lama tidak dihapus sebelum yang baru terbit (setup juga).
- `update-v65.sh`: bila kredensial Cloudflare env dikirim NS
  Installer, update langsung memperbaiki A host + menerbitkan/
  memvalidasi sertifikat domain panel, keluaran `CERT_OK=` /
  `CERT_METHOD=` / `HOST_A_POINTED=`. Tanpa kredensial: petunjuk
  menjalankan menu fixcert. `NS_CERT_SKIP=1` melewati langkah ini.
- `cf_upsert_record` (install-slowdns-merged) dan `cf_upsert_rec`
  (install-nsdns.sh) memperbarui semua record sejenis+senama, bukan
  hanya yang pertama (duplikat A berisi IP lama ikut dikoreksi).
- NS Installer v1.3.10: pointing mengoreksi record lama di tempat
  (host/tunnel) alih-alih mengganti nama random, dan upsert
  memperbarui semua record duplikat.

## Verifikasi

Mock API Cloudflare lokal: lookup zona bertingkat, upsert A lama
(2 record duplikat) → PUT keduanya ke IP VPS, DNS-01 dipilih sebelum
standalone, tanpa kredensial + A basi → berhenti exit 2 tanpa acme.
Belum dites di VPS nyata: jalankan Update Panel v65 dari NS Installer
v1.3.10 (kredensial Cloudflare tersimpan ikut terkirim) — hasil yang
diharapkan `[OK] A ogn5... -> 103.157.146.181`, sertifikat DNS-01,
`CERT_OK=1`. Atau menu fixcert lalu isi kredensial Cloudflare.
