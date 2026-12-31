# Panel v79 — apex delegasi NOERROR + routing NSDNS case-insensitive

**Wajib update VPS** (paket UPDATE untuk panel yang sudah terinstal,
bukan instal ulang; akun & konfigurasi aman). Untuk VPS IP publik
(9gu1 DigitalOcean, field NAT kosong port 80/443). VPS NAT
(indo 30014/30015) tidak meneruskan UDP 53 publik: SlowDNS memang
tidak bisa dari internet di sana dan probe akan melaporkan gagal.

Temuan 19 Des 2026 (`ns-xmc7.sidik76.pp.ua` +
`nsinject-9hyz.sidik76.pp.ua`): delegasi Cloudflare benar, backend
hidup, poll SlowDNS standar NOERROR via Google, tetapi query apex
delegasi dijawab NXDOMAIN dari IP VPS (Google) / SERVFAIL
No Reachable Authority (Cloudflare). Resolver operator memvonis
delegasi mati. Poll NSDNS publik juga NXDOMAIN karena routing
`nsinject-` peka huruf besar-kecil: query 0x20 huruf-campur nyasar
ke dnstt merged.

Perbaikan:

- **Apex NOERROR**: query persis apex delegasi (SlowDNS standar,
  HC, Xray, NSDNS) dibelokkan string-match offset QNAME + `--icase`
  ke responder baru `ns-dns-apex` 127.0.0.1:5354 yang menjawab
  NOERROR authoritative (NS/SOA asli, qtype lain NODATA). Binary
  NSDNS baru `v79-apex` juga menjawab apex NOERROR. Query di bawah
  delegasi tetap tunnel langsung ke dnstt merged :5300 / NSDNS
  :15354, jalur data tidak berubah.
- **Routing case-insensitive**: aturan `nsinject-` kini `--icase`
  (IPv4 + IPv6).
- **Probe v79 wajib valid**: backend poll NOERROR (standar TXT +
  NSDNS type61), backend apex NOERROR (QNAME huruf-campur), publik
  apex NOERROR + poll NOERROR (domain huruf-campur). NXDOMAIN
  publik apex/poll tidak lagi diterima sebagai path-ok; tidak ada
  fallback TXT yang menimpa detail type61; detail semua percobaan
  dicatat. `[SUKSES] Update v79` hanya bila semua probe =1.
- **Tanpa secret di paket**: zip update tidak berisi `root.key`,
  `server-noise.key`, atau `server-material.json`; material NSDNS
  yang sudah terpasang di `/opt/nsdns` dipertahankan. Kredensial
  Cloudflare hanya lewat env proses update, tidak disimpan di VPS.
  Konsekuensi: paket ini tidak bisa memasang NSDNS pertama kali di
  VPS yang belum punya material NSDNS.

Update lewat NS Installer v1.3.23 paket bawaan v79, atau manual
`bash vip/update-v79.sh`. Keluaran wajib:

```
NSDNS_CORE=nsdns-server v79-apex
NSDNS_LISTEN=1
NSDNS_BACKEND_OK=1
SLOWDNS_RULES_OK=1
SLOWDNS_PROBE_OK=1
NSDNS_PROBE_OK=1
[SUKSES] Update v79 selesai.
```

Belum terbukti di VPS asli sampai update ini dijalankan di sana dan
baris di atas muncul, lalu HC/VX konek bergantian dari HP.
