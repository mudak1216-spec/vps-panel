# Panel v85 — SlowDNS Dark VPN Only backend terpisah (:5302)

Instance baru `slowdns-dark.service` (binary Dark-only vc128):

- Bind UDP `:5302`, domain nsinject dari `/etc/nsdns/nsdomain`,
  kunci `/etc/slowdns/server.key`, pubkey `/etc/slowdns/server.pub`,
  MTU 1232, upstream Dropbear `127.0.0.1:109` bila listen selain
  itu mux `127.0.0.1:10053`.
- Env `SLOWDNS_APP_LOCK=1` + `SLOWDNS_APP_LOCK_MODE=dark`
  (hanya Dark VPN; log `app-lock mode=dark`).
- Binary di `slowdns-merged/slowdns-dark-linux-amd64` +
  `slowdns-dark-linux-arm64`, terverifikasi `SHA256SUMS`
  (amd64 `3b9d9bb0…`, arm64 `3598c1e1…`), dipasang sebagai
  `/usr/local/bin/slowdns-dark` mengikuti pola binary v84.

Engine nsinject (`/etc/slowdns/engine`, default **legacy**,
fail-closed — file hilang/tidak valid = legacy):

- `legacy`: demux mengarahkan suffix nsinject/NSDNS → NSDNS
  `:15354` (rollback, tidak berubah dari v84).
- `dark1f`: demux mengarahkan suffix nsinject/NSDNS →
  `slowdns-dark :5302`. HC tetap `:5300` (relay `:15353`),
  1FTunnel/Xray tetap `:5301`, NSDNS `:15354` tetap jalan.
- Demux (`ns-dns-demux` v85, source + binary amd64/arm64
  dibangun ulang) membaca engine tiap cache 2 detik; fallback
  label `nsinject-` mengikuti engine yang sama.
- Update **tidak** switch otomatis. Instance Dark dipasang dan
  diverifikasi (hash, service, listener `:5302`, app-lock dark),
  tetapi routing baru pindah sesudah switch eksplisit:
  menu SlowDNS opsi **22** pilih `dark1f`, atau
  `ns-slowdns-setup engine dark1f`. Verifikasi gagal = switch
  ditolak dan engine tetap/dipaksa `legacy`.
- Rollback: menu SlowDNS opsi 22 pilih `legacy`, atau
  `ns-slowdns-setup engine legacy`.
- `ns-slowdns-setup dark-verify` memasang+memverifikasi Dark
  `:5302` tanpa switch; `ns-slowdns-setup engine status`
  menampilkan engine + `DARK_OK`/`NSDNS_OK`.

Menu/probe saat `dark1f` menampilkan **Dark VPN Only** dengan NS
nsinject + pubkey `/etc/slowdns/server.pub` **tanpa material**
(menu SlowDNS info, tampilan akun, `ns-slowdns-probe`).
Probe saat `dark1f` memprobe Dark `:5302` (poll TXT + publik)
dan NSDNS `:15354` backend-saja untuk rollback; saat `legacy`
Dark dicek backend-saja (siap-switch, tidak menggagalkan NSDNS).

Update VPS yang sudah v84 — jalur utama lewat menu panel:
pilih **Update Script** di menu (menjalankan `update-script`),
yang kini sekalian memasang binary+unit Dark, demux v85, dan
memverifikasi serta mencetak `ENGINE=`, `DARK_OK=`, `ONEFT_OK=`,
`HC_OK=`, `DEMUX_OK=`, `NSDNS_OK=`, `UDPGW_OK=` (UDPGW
7100/7200/7300 tetap dipastikan hidup). Kegagalan verifikasi
membuat update gagal jelas; Dark yang belum terverifikasi
memaksa engine `legacy`.

Alternatif manual (bootstrap ke `update-script` yang sama):

```bash
bash <(curl -Ls https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/update-v85.sh)
```

Sesudah update sukses (`DARK_OK=1`, engine masih `legacy`):

```bash
ns-slowdns-setup engine dark1f   # switch eksplisit ke Dark VPN Only
ns-slowdns-setup engine status   # cek ENGINE/DARK_OK/NSDNS_OK
ns-slowdns-setup engine legacy   # rollback ke NSDNS :15354
```

Catatan: belum terbukti live sampai Update Script dijalankan di
VPS, lalu switch `dark1f` dites dari Dark VPN (HC, 1FTunnel,
dan rollback NSDNS sebagai kontrol). Restart `slowdns-dark`
memutus sesi Dark aktif sesaat; switch engine mengubah routing
suffix nsinject dalam ≤2 detik (cache demux).
