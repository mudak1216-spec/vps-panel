# Panel v78 — probe publik NSDNS type61 saja, NXDOMAIN diterima

Gejala sesudah v77 (18 Des 2026, VPS 9gu1): log probe menunjukkan
`NSDNS_PROBE_BACKEND=127.0.0.1:15354 ok rcode=NOERROR`,
`SLOWDNS_PROBE_OK=1`, `SLOWDNS_RULES_OK=1`, tetapi NSDNS publik
terbaca `fail type16 NXDOMAIN` (8.8.8.8) dan `fail type16 SERVFAIL`
(1.1.1.1), `NSDNS_PROBE=fail-public`, `NSDNS_PROBE_OK=0`, dan update
v77 gagal padahal backend NSDNS sehat.

Akar masalah (dua kesalahan probe v77):

1. Fallback TXT menimpa detail percobaan poll type61, sehingga log
   menyembunyikan hasil qtype HC yang sebenarnya dan terlihat
   seolah probe publik memakai qtype yang salah.
2. Penerimaan publik NSDNS wajib NOERROR terlalu ketat. Resolver
   publik bisa menjawab NXDOMAIN untuk poll type61 (negative cache
   delegasi) padahal delegasi NS + UDP 53 + DNAT hidup. Terverifikasi
   eksternal 18 Des 2026: Google menjawab NXDOMAIN untuk
   `nsinject-9hyz.sidik76.pp.ua` dengan komentar "Response from
   152.42.224.56" (delegasi mengarah ke VPS dan authoritative
   menjawab), Cloudflare SERVFAIL "No Reachable Authority".

Perbaikan:

- **Probe** `media/ns-slowdns-probe`: publik NSDNS sekarang **hanya**
  poll frame valid **type61** (qtype HC klien asli, tanpa fallback
  TXT), 2x coba per resolver dengan clientID acak, detail semua
  percobaan dicatat (tidak tertimpa). NXDOMAIN publik diterima
  sebagai `NSDNS_PROBE=path-ok-nxdomain` seperti SlowDNS standar;
  SERVFAIL/timeout satu resolver tidak menggagalkan bila resolver
  lain menjawab, gagal hanya bila semua resolver SERVFAIL/timeout.
  Backend NSDNS tetap wajib NOERROR poll valid, jadi bukti jalur
  asli tidak dilemahkan.
- Binary nsdns-server `v72-dnsttclock-probefix`, DNAT UDP 53,
  dns53-apply, install-nsdns, dan semua perbaikan v76/v77 tetap.
  Material/kunci tidak berubah; tidak ada root.key. APK
  Inject/Tunnel tidak berubah.

Update lewat NS Installer v1.3.22 paket bawaan v78, atau manual
`bash vip/update-v78.sh`. **Wajib update VPS** (probe di server).
Keluaran wajib:

```
NSDNS_CORE=nsdns-server v72-dnsttclock-probefix
NSDNS_LISTEN=1
NSDNS_BACKEND_OK=1
SLOWDNS_RULES_OK=1
SLOWDNS_PROBE_OK=1
NSDNS_PROBE_OK=1
[SUKSES] Update v78 selesai.
```

`NSDNS_PROBE=path-ok` (NOERROR) atau `path-ok-nxdomain` (NXDOMAIN
publik, backend NOERROR) sama-sama bukti delegasi/jalur hidup.
Belum terbukti di VPS asli sampai update ini dijalankan di sana dan
baris di atas muncul.
