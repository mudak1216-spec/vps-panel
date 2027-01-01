CATATAN -- BINARY SUDAH ADA DI PAKET INI (SlowDNS MERGED v58.5)
================================================================

Binary dnstt (dnstt-server-linux-amd64 dan dnstt-server-linux-arm64)
SUDAH dibundel dalam paket ini, begitu juga binary server HC
(slowdns-hc). Dipasang sebagai /usr/local/bin/dnstt-slowdns dan
/usr/local/bin/slowdns-hc oleh install-slowdns-merged.

Asal: modul KLMPK SlowDNS yang diunggah user — dnstt-server prebuilt
v1.20260501.0+sc-fast25 (pengganti sc-fast22) + paket HC resmi vendor.
Verifikasi: `sha256sum -c SHA256SUMS` di direktori ini — ketiga baris
harus "OK" (dnstt amd64 92bc27da…, dnstt arm64 3d76fc0c…, HC slowdns-hc
4a455c89…). Binary TIDAK menyimpan rahasia apa pun; yang rahasia hanya
`server.key` milik masing-masing VPS (dibuat saat pemasangan, jangan
dibagikan).

Perbedaan dari v11: HANYA SATU dnstt yang dipasang (dnstt-slowdns,
bind :5300 semua interface, 3 jalur SSH + Xray + HC). TIDAK ADA lagi
dnstt kedua (dnstt-1ftunnel), TIDAK ADA dispatcher UDP :53 (diganti
REDIRECT :53 -> :5300), dan TIDAK ADA turunan domain nsx.<parent> /
slow.<parent> -- keempat nama (Host, ns-xxxx, slow-xxxx, nsx-xxxx)
berasal dari form awal / kontrak NS Installer (lihat MERGE_NOTES.md).

sc-fast25 vs sc-fast22 (verifikasi statis 2026-12-05, VM build):
flag sama persis + satu flag baru -seal-upstream (TIDAK dipakai panel
— tidak ada API AutoSC yang jalan); prologue Noise dan app-lock
identik; Go 1.27.3 sama. sc-fast25 TIDAK menambah apa pun untuk
browsing — perbaikan DNS tetap intersepsi di ns-udpgw (v7).

Kunci dnstt merged = kunci SlowDNS LAMA (/etc/slowdns/server.key)
yang dipakai ulang saat upgrade, supaya akun yang sudah dibuat tetap
jalan tanpa ganti pubkey. Kunci HC relay tetap terpisah
(/etc/slowdns-hc/server.key), seperti standalone.

UPDATE 2027-01-01: binary dnstt di paket ini sekarang build sendiri
(dnstt-src-patched, accept-any), BUKAN binary proprietary vendor.
Parameter unit mengikuti panduan resmi fast22: -mtu 1232 (respons
adaptif per EDNS klien), -record-queue 2048, env KCP window 2048 /
interval 10 / ACK nodelay, app-lock off (default), upstream SSH
Dropbear 127.0.0.1:109 bila listen (fallback mux 10053).

UPDATE v83 -- SlowDNS 1FTunnel backend terpisah:
Binary slowdns-1ft-linux-amd64/arm64 adalah paket slowdns-1ft yang
diunggah Ns (server khusus 1FTunnel, app-lock aktif). Dipasang sebagai
/usr/local/bin/slowdns-1ft, service slowdns-1ft.service, bind UDP :5301.
Demux mengarahkan NS 1FTunnel + NS Xray ke :5301; NS HC tetap ke dnstt
merged :5300 lalu relay HC :15353; NSDNS tetap :15354. Kunci yang dipakai
sama /etc/slowdns/server.key, jadi pubkey akun 1FTunnel tidak berubah.
SHA-256 amd64 22f26d02..., arm64 ea8928ff... (lihat SHA256SUMS).
Catatan: paket binary ini tidak disertai source code di repo panel.

UPDATE v84 -- app-lock menerima Dark VPN + 1FTunnel:
Binary slowdns-1ft-linux-amd64/arm64 kini build sendiri dari source
core/slowdns di repo Dark VPN (dnstt CC0 + fork slowdns-roodyzain
313d7d85, Go 1.23.4). SLOWDNS_APP_LOCK=1 menerima Noise_KK Dark VPN
(static keypair Dark VPN sendiri) dan 1FTunnel v1/v2; NK/IK/XK bebas
ditolak. Kunci/pubkey /etc/slowdns/server.key, MTU 1232, port :5301,
routing suffix, dan DNAT demux tidak berubah.
SHA-256 amd64 f1899d5b..., arm64 be99cb51... (lihat SHA256SUMS).

UPDATE v85 -- SlowDNS Dark VPN Only backend terpisah:
Binary slowdns-dark-linux-amd64/arm64 adalah server Dark-only vc128
yang diunggah Ns. Dipasang sebagai /usr/local/bin/slowdns-dark,
service slowdns-dark.service, bind UDP :5302, domain nsinject dari
/etc/nsdns/nsdomain, kunci /etc/slowdns/server.key (pubkey
/etc/slowdns/server.pub), MTU 1232, upstream Dropbear 127.0.0.1:109
bila listen selain itu mux 127.0.0.1:10053, env
SLOWDNS_APP_LOCK=1 + SLOWDNS_APP_LOCK_MODE=dark (hanya Dark VPN).
Engine default legacy: demux tetap mengarahkan suffix nsinject/NSDNS
ke NSDNS :15354 sampai Ns switch eksplisit ke dark1f (menu SlowDNS
opsi 22 atau `ns-slowdns-setup engine dark1f`) sesudah hash binary,
service, listener :5302, dan app-lock dark terverifikasi. Saat
dark1f demux mengarahkan suffix nsinject/NSDNS ke :5302; HC tetap
:5300, 1FTunnel/Xray tetap :5301, NSDNS :15354 tetap jalan untuk
rollback `ns-slowdns-setup engine legacy`.
SHA-256 amd64 3b9d9bb0..., arm64 3598c1e1... (lihat SHA256SUMS).
Catatan: paket binary ini tidak disertai source code di repo panel.
