# CHANGELOG v62 — NSDNS auto-pointing end-to-end

Isi sama dengan v61 (NSDNS server v4) ditambah perbaikan supaya
auto-pointing NS Installer mencakup NSDNS (SlowDNS sendiri) penuh.
Sebelumnya `setup.sh` tidak pernah menjalankan `install-nsdns.sh` dan
paket update lama tidak memasang NSDNS, jadi NSDNS hanya hidup bila
dipasang manual sesudah instalasi.

## Kontrak NS Installer

- Domain NSDNS: env `SLOWDNS_NSDNS_DOMAIN=nsinject-XXXX.<zona>`
  (alias `NSDNS_DOMAIN`, `NS_INSTALLER_NS_NSDNS`), atau baris ke-5
  stdin setup (Host, NS tunnel, NS HC, NS Xray, NS NSDNS), atau kunci
  `NS_NSDNS=` di `/root/ns-installer-domains`. Kosong = server membuat
  `nsinject-XXXX.<host>` otomatis dan menulis nama finalnya balik ke
  kontrak + keluaran `NSDNS_NS=` / `NSDNS_PUBKEY=` / `NSDNS_POINTED=`.
- Kredensial Cloudflare untuk pointing dari server: `CF_API_TOKEN`,
  atau `CF_EMAIL` + `CF_API_KEY` (alias `CLOUDFLARE_*`;
  `CF_AUTH_MODE=token|key` opsional, disimpulkan dari kredensial).
  Bila APK membuat record NS NSDNS sendiri, kirim nama yang sama
  persis lewat `SLOWDNS_NSDNS_DOMAIN` dan kredensial tidak perlu.
- `SLOWDNS_NSDNS_SKIP=1` melewati pemasangan NSDNS.

## Install baru

```bash
unzip -o vps-panel-v62-nsdns-autopoint.zip
cd vip
bash setup.sh   # NSDNS kini terpasang otomatis di dalam setup
```

`setup.sh` men-stage payload NSDNS ke
`/usr/local/lib/ns-tunneling/panel-vip` (0700), menjalankan installer
NSDNS dengan nama dari env/kontrak/otomatis, memverifikasi delegasi
NS NSDNS, dan bila kredensial Cloudflare ada di env langsung
auto-pointing semua domain (termasuk record NS NSDNS) tanpa tawaran
Manual yang dulu selalu menang di stdin pipa.

## Update VPS yang sudah terpasang (akun/config aman)

```bash
unzip -o ns-panel-update-v62.zip
bash vip/update-v62.sh
# atau dengan nama/kredensial dari NS Installer:
SLOWDNS_NSDNS_DOMAIN=nsinject-ab12.zona CF_API_TOKEN=... bash vip/update-v62.sh
```

Update memasang menu + web portal terbaru (NS/pubkey NSDNS tampil di
output akun terminal dan web), helper merged yang auto-point-nya
mencakup NSDNS, rules-apply terbaru, lalu memasang NSDNS itu sendiri.
Tanpa instal ulang, tanpa hapus akun, tanpa reboot.

## Lainnya

- Menu [05] opsi 21: pasang/update NSDNS + auto-pointing; info/status
  SlowDNS menampilkan NS/pubkey/service NSDNS. Opsi 15 auto-pointing
  kini ikut membuat record NS NSDNS.
- Menu Pasang Domain membuat 5 domain (termasuk `nsinject-XXXX`) dan
  langsung memasang NSDNS dengan kredensial yang dimasukkan.
- Web portal: hasil akun SSH/SlowDNS menampilkan NS NSDNS + pubkey
  (sebelumnya `create-account` mengeluarkannya tapi `app.py` tidak
  menampilkannya); status layanan memuat NSDNS.
- `ns-slowdns-rules-apply`: redirect umum UDP 53 -> :5300 hanya bila
  SlowDNS merged terkonfigurasi, supaya instalasi NSDNS-saja tidak
  mengalihkan query ke port yang mati.
- `install-nsdns.sh`: menerima env domain, validasi hostname
  `nsinject-XXXX.<zona>` ketat, fallback lokasi cf-lib, membuat
  record A Host + NS NSDNS, keluaran mesin, exit non-zero bila
  service/routing gagal.
- Keamanan material tidak berubah: paket berisi material server yang
  sama seperti v61 (`server-material.json` + `server-noise.key` di
  `vip/nsdns/`); `root.key` tidak ada di paket dan update menolak
  payload yang mengandungnya.
