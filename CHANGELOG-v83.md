# Panel v83 — SlowDNS 1FTunnel backend terpisah

Binary `slowdns-1ft` yang diunggah Ns kini dipakai khusus untuk jalur
1FTunnel, tanpa menggantikan jalur HC/NSDNS:

- `slowdns-1ft.service` bind UDP `:5301`, `SLOWDNS_APP_LOCK=1`, MTU 1232.
- NS 1FTunnel dan NS Xray diarahkan demux ke `:5301`.
- NS HC tetap ke dnstt merged `:5300`, lalu relay HC `:15353`.
- NS NSDNS tetap ke `:15354`.
- Kunci server tetap `/etc/slowdns/server.key`, jadi pubkey 1FTunnel
  yang sudah dibagikan tidak berubah.
- Xray route tetap panel: `/vless=10001`, `/vmess=10002`,
  `/trojan-ws=10003`.
- SSH upstream tetap Dropbear `127.0.0.1:109` bila listen, selain itu
  mux panel `127.0.0.1:10053`.
- Demux naik ke v83 dengan routing per peran NS yang eksplisit.
- Probe memeriksa backend 1FTunnel `:5301`, HC `:5300`, dan NSDNS
  `:15354`.
- Menu SlowDNS menampilkan status 1FT; toggle App Lock kini mengubah
  `slowdns-1ft.service` (`SLOWDNS_APP_LOCK=1`).

Update VPS yang sudah terpasang:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/update-v83.sh)
```

Catatan: binary `slowdns-1ft` berasal dari paket unggahan Ns dan tidak
disertai source code di repo panel. Hash-nya dicatat di
`slowdns-merged/SHA256SUMS` dan diverifikasi installer sebelum deploy.
Belum terbukti live sampai update dijalankan di VPS dan dites dari
1FTunnel, HTTP Custom, serta NSDNS.
