# CHANGELOG v67 — WebSocket di VPS NAT (NodeKPT)

## Gejala (17 Des 2026)

Di VPS NAT NodeKPT (`indo`, publik 222.167.203.251), web hanya bisa
dibuka lewat port forwarding provider: HTTP publik 30014 -> 80,
HTTPS publik 30015 -> 443, SSH publik 10009 -> 22. Link akun panel
tetap menulis WS polos `:80` dan WS TLS `:443`, yang dari luar tidak
pernah terjangkau (IP publik dipakai bersama). Akibatnya WebSocket
polos tidak bisa dipakai; yang terlihat hanya jalur SSL/port khusus.

Selain itu location WS Xray di nginx tidak punya
`proxy_read_timeout` panjang, sehingga WebSocket putus tiap ~60
detik idle (default nginx), dan server HTTP polos (1011) tidak punya
location gRPC sehingga link gRPC non-TLS jatuh ke SSH bridge.

## Perbaikan

- Helper baru `menu/ns-nat-ports`: port publik WS polos/TLS/SSH dari
  env `NS_NAT_HTTP_PORT` / `NS_NAT_HTTPS_PORT` / `NS_NAT_SSH_PORT`
  (dikirim NS Installer v1.3.12 dari field server) atau file persisten
  `/etc/ns-panel/nat.conf`; default 80/443/22 untuk VPS IP publik
  (perilaku lama tidak berubah).
- `update-v67.sh` + `setup.sh` memersist env NAT ke
  `/etc/ns-panel/nat.conf` (update ulang tanpa env tidak menghapusnya).
- Semua pembuat link memakai port publik: menu addws/addvless/addtr/
  addss/addssh, trialws/trialvless/trialtr/trialss, cekakun, portal
  `create-account`, dan YAML Clash portal (kini ada entri WS-NTLS
  polos selain WS-TLS). Link SlowDNS tetap port 80 (di dalam tunnel).
  Tampilan "Port TLS/NTLS" di NAT hanya menampilkan port publik yang
  benar-benar terjangkau.
- nginx `media/xray.conf`: semua location WS Xray (1010 + 1011) dan
  1012 diberi `proxy_read/send_timeout 86400s` + buffering mati;
  location gRPC diberi keepalive + timeout panjang; server polos
  1011 kini punya location gRPC (link gRPC non-TLS jalan).
- `fixweb`: config nginx kuno (WS tanpa timeout panjang) dipasang
  ulang dari payload; verifikasi lokal kini termasuk upgrade
  WebSocket polos dan TLS ke `/vmess` (harus 101), keluaran
  `WS_OK=` / `WS_PLAIN=` / `WS_TLS=` / `WS_PLAIN_PORT=` /
  `WS_TLS_PORT=`. Update gagal bila `WS_OK` bukan 1, tidak lagi
  sukses palsu.

## Tes

- Sandbox `NS_UPDATE_ROOT`: update v67 sukses, `nat.conf` tertulis
  30014/30015/10009, menu + helper terpasang.
- Simulasi link: WS-TLS `:30015`, WS-NTLS `:30014`; YAML Clash portal
  port 30015 + 30014.
- Mock fixweb: `WS_OK=1 WS_PLAIN=101 WS_TLS=101` dengan port publik
  NAT terbaca benar.
- Belum dites di VPS nyata: sesudah update, buat akun VMess/VLESS
  baru, link WS polos harus `:30014` dan WS TLS `:30015`, lalu konek
  keduanya dari HP.
