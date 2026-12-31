# CHANGELOG v68 — WS TLS 400 (ALPN h2) di VPS NAT

## Gejala (17 Des 2026, VPS NAT NodeKPT `indo`)

Update v67 gagal exit 1: `WEB_OK=1`, `WS_PLAIN=101`, tetapi
`WS_TLS=400` (`WS_OK=0`, port publik 30014/30015). Web dan WS polos
sehat, hanya WS TLS yang ditolak.

## Penyebab

Jalur TLS: HAProxy `ssl_traffic_processor` menawarkan
`alpn h2,http/1.1`. Klien/probe yang menawarkan keduanya (curl)
mendapat HTTP/2, lalu header `Connection: Upgrade` /
`Upgrade: websocket` — terlarang di HTTP/2 — ditolak nginx
(server 1010 `http2 proxy_protocol`) dengan **400 Bad Request**.
Jalur polos tidak punya ALPN, selalu HTTP/1.1, jadi 101.
Upgrade WebSocket memang hanya ada di HTTP/1.1; klien WS Xray
memakai HTTP/1.1, sedangkan gRPC hanya menawarkan `h2`.

## Perbaikan

- `media/haproxy.cfg` + `media/haproxy-1.8.cfg`: ALPN dibalik
  menjadi `alpn http/1.1,h2`. Klien WS/browser yang menawarkan
  keduanya kini mendapat HTTP/1.1; klien gRPC yang hanya
  menawarkan `h2` tetap mendapat h2, jadi gRPC TLS tidak berubah.
- `menu/fixweb`: config HAProxy lama ber-`alpn h2,http/1.1`
  (atau tanpa `alpn http/1.1,h2`) kini terdeteksi kuno dan
  dipasang ulang dari payload (sebelumnya lolos cek
  `plain_http_handler` sehingga tidak pernah diganti).
- `menu/fixweb`: probe upgrade WebSocket memaksa `curl --http1.1`
  (seperti klien WS Xray), jadi `WS_TLS` mengukur jalur yang
  benar-benar dipakai akun, bukan negosiasi h2 curl.
- `update-v68.sh`: sama seperti v67 (NAT port publik, web,
  sertifikat, NSDNS) + perbaikan di atas. Default VPS IP publik
  tidak berubah (80/443, field NAT kosong).

## Tes

- Sandbox `NS_UPDATE_ROOT`: update v68 sukses.
- Mock fixweb dengan HAProxy config lama `alpn h2,http/1.1`:
  config dipasang ulang ber-`alpn http/1.1,h2`; probe WS tercatat
  memakai `--http1.1`; `WS_OK=1 WS_PLAIN=101 WS_TLS=101`.
- Belum dites di VPS nyata: install NS Installer v1.3.13, Update
  Panel paket bawaan v68 di server `indo` (port NAT 30014/30015
  tetap terisi) — hasil diharapkan `[SUKSES]`, `WS_OK=1`, lalu
  akun WS TLS `:30015` dan WS polos `:30014` konek dari HP.
