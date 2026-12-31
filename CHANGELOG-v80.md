# Panel v80 — demux UDP53 satu DNAT (anti pinning conntrack)

**Wajib update VPS** (paket UPDATE untuk panel yang sudah terinstal,
bukan instal ulang; akun & konfigurasi aman). Untuk VPS IP publik
(9gu1 DigitalOcean, field NAT kosong port 80/443). VPS NAT
(indo 30014/30015) tidak meneruskan UDP 53 publik: SlowDNS memang
tidak bisa dari internet di sana dan probe akan melaporkan gagal.
APK log ikut: NS Tunnel Pro v1.3.26 + NS Inject Pro v1.7.34
(APK saja untuk log; konek ns-xmc7 butuh update VPS ini).

Temuan 19 Des 2026: Satella konek ping ratusan ms, akun sendiri
`ns-xmc7.sidik76.pp.ua` handshake timeout berulang. Eksternal:
apex NOERROR dari IP VPS (v79 live), poll frame valid type64/16/65
NOERROR via Google, tetapi poll yang sama SERVFAIL via Cloudflare
dan AdGuard. Backend dnstt hidup; domain ns-xmc7 benar (domain SSH
merged :5300).

Akar: pinning conntrack DNAT. v79 punya tiga tujuan DNAT
string-match (apex :5354, `nsinject-` :15354, umum :5300). Tabel
nat hanya dievaluasi paket pertama flow; resolver yang memakai
ulang tuple sumber yang sama mem-pin poll berikutnya ke backend
salah (relay apex python timeout 4 dtk satu respons, atau dibuang
NSDNS). Google tuple egress-nya bervariasi sehingga terlihat sehat.
CT --zone tidak dipasang lagi (v75 terbukti merusak).

Perbaikan:

- **Satu DNAT** UDP 53 -> `127.0.0.1:5353` **ns-dns-demux** (Go
  static amd64/arm64, source `media/ns-dns-demux.go` ikut paket).
  Routing per paket QNAME: apex persis NOERROR inline (NS/SOA/
  NODATA, case-insensitive), label `nsinject-` case-insensitive
  -> NSDNS :15354, lain -> dnstt merged :5300. Relay per query
  deadline 60 dtk (long-poll), respons tambahan jendela idle
  250 ms, batas pending 16384, teruji lokal 600 query campuran
  konkuren + long-poll 6 dtk + respons ganda.
- `ns-dns-apex` v79 dimatikan; flow conntrack UDP 53 lama dibuang
  best-effort (`conntrack -D`) supaya pinning v79 lepas seketika.
- **Probe v80 wajib**: backend poll NOERROR, publik apex+poll
  NOERROR, publik tuple sama apex->poll satu resolver, demux tuple
  sama apex->poll standar->poll NSDNS->apex satu socket, chain
  tepat satu DNAT :5353 tanpa DNAT backend lama.
- **Tanpa secret di paket**; material NSDNS terpasang dipertahankan.

Update lewat NS Installer v1.3.24 paket bawaan v80, atau manual
`bash vip/update-v80.sh`. Keluaran wajib:

```
SLOWDNS_DEMUX_CORE=ns-dns-demux v80
NSDNS_CORE=nsdns-server v79-apex
NSDNS_LISTEN=1
NSDNS_BACKEND_OK=1
SLOWDNS_RULES_OK=1
SLOWDNS_PROBE_OK=1
NSDNS_PROBE_OK=1
SLOWDNS_DEMUX_OK=1
[SUKSES] Update v80 selesai.
```

Belum terbukti di VPS/HP asli sampai update ini dijalankan di sana,
baris di atas muncul, lalu ns-xmc7 konek dari HP dan Satella tetap
ping ratusan. Jangan klaim stabil sebelum tes HP Ns.
