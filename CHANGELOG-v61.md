# CHANGELOG v61 — NSDNS server v4

Full script panel VPS v61. Isi sama dengan v60 (webfix) ditambah:

- **Server NSDNS v4** (`vip/nsdns/nsdns-server`, SHA-256
  `dc3b870cbf92aa31d21199f1f91381af5a58c7f134a64f73adf602e35b4f9af6`):
  polling adaptif hemat rate-limit resolver, handshake/auth retransmit,
  watchdog sesi + reconnect sendiri, batch downstream tahan paket hilang.
  Pasangan client: NS Inject Pro v1.7.0 / NS Tunnel Pro v1.2.92
  (client baru juga kompatibel server lama; akun/NS/pubkey tidak berubah).
- **Installer NSDNS auto-pointing**: `bash install-nsdns.sh` kini membuat
  record NS `nsinject-XXXX` otomatis di Cloudflare bila kredensial
  diberikan (pola sama auto-point SlowDNS merged); tanpa kredensial,
  delegasi manual seperti sebelumnya.

Perbaikan v60 yang tetap termasuk:

- Web portal: cookie sesi dual (Secure + non-Secure), HSTS hanya HTTPS,
  skema asli dari header `X-NS-Scheme`.
- HAProxy: backend `plain_http_handler` (fix `haproxy -c` gagal/rollback).
- nginx: server HTTP polos port 1011, HTTPS tetap 1010.
- acme.sh: `-k ec-384` di setup, menu fixcert/addhost, dan script update
  (ec-256 ditolak acme.sh baru).
- NSDNS berdampingan SlowDNS lama: UDP :15354, routing label
  `nsinject-`, backend multiplexer 127.0.0.1:10053, output akun
  SlowDNS menampilkan NS/pubkey NSDNS.

## Install baru

```bash
unzip -o vps-panel-v61-nsdns-v4.zip
cd vip
bash setup.sh
bash install-nsdns.sh   # auto-pointing Cloudflare bila kredensial diisi
```

## Update VPS yang sudah terpasang (akun/config aman)

```bash
unzip -o vps-panel-v61-nsdns-v4.zip
bash vip/update-web-portal-fix.sh
```

Script update memasang portal/nginx/HAProxy terbaru, sertifikat
Let's Encrypt ec-384 bila perlu, dan mengganti `/opt/nsdns/nsdns-server`
dengan v4 lalu restart service `nsdns`. Bila NSDNS belum pernah
terpasang di VPS itu, jalankan juga `bash vip/install-nsdns.sh`.
