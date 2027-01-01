# Panel v84 — SlowDNS app-lock menerima Dark VPN + 1FTunnel

Hanya binary `slowdns-1ft` yang diganti; tidak ada perubahan
service, routing, kunci, atau port:

- Binary server dibangun sendiri dari source di repo Dark VPN
  `core/slowdns` (dnstt CC0 + fork slowdns-roodyzain
  `313d7d85dcbf112e3433645c63ba60eae9b2453e`, Go 1.23.4).
- `SLOWDNS_APP_LOCK=1` di `:5301` kini menerima Noise_KK Dark VPN
  (static keypair Dark VPN sendiri) **dan** 1FTunnel v1/v2.
  NK dan IK/XK bebas ditolak saat app-lock aktif.
- Kunci server tetap `/etc/slowdns/server.key`, pubkey akun tidak
  berubah. MTU 1232, NS 1FTunnel/Xray → `:5301`, HC → `:5300` →
  relay `:15353`, NSDNS → `:15354`, DNAT demux tidak berubah.
- SHA-256 amd64 `f1899d5b…`, arm64 `be99cb51…`
  (lihat `slowdns-merged/SHA256SUMS`).

Update VPS yang sudah v83 — jalur utama lewat menu panel:
pilih **Update Script** di menu (menjalankan `update-script`),
yang kini sekalian memasang binary app-lock v84, memverifikasi
hash + `slowdns-1ft` aktif/app-lock/:5301 listen/demux, dan
memasang/menghidupkan UDPGW dengan output `UDPGW_OK=1`.

Alternatif manual:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/update-v84.sh)
```

- UDPGW dipastikan hidup oleh menu `update-script` dan `update-v84.sh`: `ns-udpgw` +
  unit `udp-mini-1/2/3` dipasang ulang, di-enable, di-restart, dan
  diverifikasi listen `127.0.0.1:7100/7200/7300` (`UDPGW_OK=1`).
  Ini menutup celah update lama yang hanya me-restart UDPGW bila
  sudah aktif, sehingga service mati tidak pernah hidup lagi
  (log Dark VPN 2027-01-01: UDPGW tidak tersedia).

Catatan: belum terbukti live sampai update dijalankan di VPS lalu
dites dari 1FTunnel dan Dark VPN (HC/NSDNS sebagai kontrol).
Restart `slowdns-1ft` memutus sesi 1FTunnel/Xray aktif sesaat;
HC/NSDNS tidak disentuh update ini.
