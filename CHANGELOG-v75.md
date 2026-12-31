# Panel v75 — perbaikan UDP 53 (cabut conntrack zone v73)

Gejala sesudah v74 (18 Des 2026): SlowDNS standar (VX) dan NSDNS
(HC) sama-sama handshake timeout di semua resolver; authoritative
menjawab NXDOMAIN. Routing UDP 53 tidak lagi sampai/ kembali dari
backend dnstt :5300 dan nsdns :15354 dengan benar.

Perbaikan:
- Aturan raw CT --zone 2 v73 DICABUT dan dibersihkan dari VPS saat
  apply; routing kembali ke cara terbukti pra-v73 (REDIRECT per
  label nsinject- di chain SLOWDNS_MERGED). NSDNS_ZONE=0 sekarang
  normal.
- ns-slowdns-rules-apply diserialisasi flock: ExecStartPre slowdns,
  nsdns, dan slowdns-rules tidak lagi balapan flush chain/hapus
  jump PREROUTING.
- Verifikasi akhir apply: jump PREROUTING + REDIRECT :15354/:5300
  di chain; bila hilang dipasang ulang sekali. Keluaran
  SLOWDNS_RULES_OK=1 wajib.
- install-nsdns memverifikasi SlowDNS standar listening :5300 +
  REDIRECT chain (SLOWDNS_LISTEN=1), restart slowdns sekali bila
  belum sehat.
- update-v75 me-restart slowdns lalu nsdns berurutan dan memverifikasi
  aturan final.
- Binary NSDNS v72-dnsttclock, sysctl, mux, OneRing, NAT WS tetap.
  Material/kunci tidak berubah; tidak ada root.key. APK tidak berubah.

Update lewat NS Installer v1.3.19 paket bawaan v75, atau manual
`bash vip/update-v75.sh`. Keluaran wajib: NSDNS_LISTEN=1,
SLOWDNS_LISTEN=1, SLOWDNS_RULES_OK=1, NSDNS_ZONE=0.
