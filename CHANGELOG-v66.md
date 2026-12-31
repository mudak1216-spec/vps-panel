# CHANGELOG v66 — Web portal timeout: listening + firewall

## Gejala (17 Des 2026)

Sertifikat `ogn5.nsstorevpn.pp.ua` valid via DNS-01 Cloudflare dan
terpasang (`[OK] Sertifikat ... terbit/valid`), tetapi web tidak bisa
dibuka: `https://ogn5.nsstorevpn.pp.ua/` dan `http://.../` timeout
dari luar (terkonfirmasi curl dari jaringan lain, 0 byte).

Koreksi diagnosis v65: IP VPS `indo` memang `222.167.203.251` dan
A record `ogn5` sudah cocok. Standalone HTTP-01 timeout bukan karena
A basi, melainkan port 80 tidak terjangkau dari luar.

Akar masalah: panel lama tidak pernah membuka firewall dan tidak
pernah memverifikasi listening. Web hanya bisa dibuka bila HAProxy
listen 80/443, nginx listen 1010/1011, portal listen 127.0.0.1:8188,
dan firewall mengizinkan port web. Salah satu mati/tertutup =
timeout diam, sertifikat sebagus apa pun tidak menolong. `fixcert`
juga hanya restart service tanpa mengecek hasilnya.

Catatan: port 1011 adalah nginx `proxy_protocol` khusus HAProxy
lokal — membuka/mengetesnya langsung dari luar memang tidak bisa;
jalur publiknya 80 (→1011) dan 443 (→1010→portal 8188).

## Perbaikan

- Menu baru `fixweb` (juga dijalankan otomatis oleh update v66,
  `setup.sh` enable_services, dan sesudah `fixcert`):
  1. Sinkronkan `/etc/haproxy/hap.pem` dari `/etc/xray/xray.{crt,key}`.
  2. Perbaiki config HAProxy/nginx yang hilang/rusak/kuno (backend
     `plain_http_handler`/portal 1011/8188 tidak ada) dari payload
     panel, backup + validasi + rollback; selaraskan `server_name`.
  3. Pasang unit `ns-tunneling-portal` + halaman fallback bila hilang.
  4. Firewall: iptables ACCEPT paling atas INPUT untuk port web
     publik (80 443 81 8443 2087 2096 55 8880 2082 8080), hapus
     DROP/REJECT per-port yang bentrok, ufw/firewalld bila aktif,
     persist via netfilter-persistent. Port internal 1010–1013
     ditutup dari luar (hanya lokal). `rc.local` menjalankan
     `fixweb --firewall-only` saat boot.
  5. Enable + restart portal → nginx → haproxy; jurnal ditampilkan
     bila gagal start.
  6. Verifikasi lokal: listening 80/443/1010/1011/8188 + curl
     `http://127.0.0.1/` (Host domain), https `--resolve` ke
     127.0.0.1, portal 127.0.0.1:8188. Keluaran `WEB_OK=` /
     `WEB_HTTP=` / `WEB_HTTPS=` / `WEB_PORTAL=` / `FIREWALL_OK=`.
- `update-v66.sh` = v65 + stage payload media/web-portal + fixweb;
  update gagal (exit 1) bila web belum menjawab lokal, supaya tidak
  lagi `[SUKSES]` padahal web mati. `NS_WEB_SKIP=1` untuk melewati.
- Menu `restart` kini verifikasi web sesudah restart semua service.
- NS Installer v1.3.11: paket bawaan v66, ringkasan `WEB_OK=` di log.

## Batas yang jujur

Bila `WEB_OK=1` (lokal menjawab) tetapi dari HP/luar masih timeout,
yang menutup adalah firewall provider VPS (security group di panel
provider) — buka TCP 80+443 di sana; dari dalam VPS tidak bisa dibuka.

## Verifikasi

Sandbox lokal dengan mock systemctl/iptables/ss/curl: config kuno
diperbaiki, aturan DROP 443 dihapus, ACCEPT 80/443 dipasang, restart
berurutan, `WEB_OK=1`. Update v66 mode `NS_UPDATE_ROOT` sukses.
Belum dites di VPS nyata: install NS Installer v1.3.11, Update Panel
pakai paket bawaan v66 — hasil yang diharapkan `WEB_OK=1`,
`[SUKSES]`, lalu `https://ogn5.nsstorevpn.pp.ua/` terbuka dari HP.
