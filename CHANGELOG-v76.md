# Panel v76 — DNAT UDP 53 + probe nyata SlowDNS/NSDNS

Gejala sesudah v75 (18 Des 2026, VPS 9gu1.sidik76.pp.ua): instalasi
selesai + reboot, NSDNS aktif, WEB_OK/WS_OK=1, tetapi tidak ada
SLOWDNS_RULES_OK di log setup, SlowDNS standar (ns-xmc7) dan NSDNS
(nsinject-9hyz) handshake timeout di semua resolver, DoH eksternal
NXDOMAIN (Google, dari IP VPS) / SERVFAIL no-reachable-authority
(Cloudflare). Service aktif + aturan ada ternyata tidak membuktikan
query resolver sampai dan kembali dari backend.

Perbaikan (semua kandidat akar ditangani):

- **Urutan boot**: `ns-dns53-apply` tidak pernah lagi menghapus
  chain/jump `SLOWDNS_MERGED`, ada/tidaknya marker
  `/etc/slowdns/merged` (marker juga diterima dari
  `/etc/slowdns/nsdomain` / `/etc/nsdns/nsdomain`); hanya aturan
  PREROUTING langsung lama yang dibersihkan. Di akhir ia menjalankan
  ulang `ns-slowdns-rules-apply`, jadi hasil tidak bergantung urutan
  `ns-dns53-split` vs `slowdns`/`slowdns-rules`/`nsdns`. rc.local
  juga menjalankan keduanya.
- **Backend iptables**: backend terdeteksi dan dicatat
  (`IPTABLES_BACKEND=nf_tables|legacy`). Sisa chain/jump/aturan
  langsung di backend lain (`iptables-legacy` vs `iptables-nft`)
  dibersihkan. ufw/firewalld aktif dibuka UDP 53/5300/15354
  (firewalld tanpa `--reload`); ruleset nft mentah yang men-drop
  UDP 53 terdeteksi dan diberi accept di `inet filter input`.
  Counter paket chain dicetak tiap apply/status/probe.
- **OUTPUT UDP 53**: REDIRECT ke ns-dnsfwd **dihapus** (TCP 53
  dipertahankan). Aturan itu menangkap query lokal/probe ke resolver
  selain pengecualian dan membelokkannya ke forwarder, membuat
  verifikasi dan resolusi tidak deterministik. DNS browsing HP lewat
  intersepsi slowdns-udpgw, bukan OUTPUT VPS. ns-dnsfwd dipastikan
  hanya dengar `127.0.0.1:53`; listener publik :53 dilaporkan keras.
- **DNAT loopback**: chain kini `DNAT 127.0.0.1:15354` (string-match
  `nsinject-` tetap pertama) lalu `DNAT 127.0.0.1:5300`, menggantikan
  REDIRECT yang memilih IP primer interface. Ditambah
  `route_localnet=1` (runtime + persist) dan INPUT accept loopback
  (`-d 127.0.0.1` dan `-i lo`) untuk kedua port. Cermin IPv6 DNAT
  `[::1]`.
- **Probe nyata** `media/ns-slowdns-probe` (python3 stdlib): backend
  langsung `127.0.0.1:5300` TXT `x.<nsdomain>` dan
  `127.0.0.1:15354` type61 `x.<nsinject-...>` (respons apa pun =
  hidup), plus jalur publik lewat 8.8.8.8 dan 1.1.1.1 label acak
  (rcode != SERVFAIL = jalur hidup; NXDOMAIN dicatat
  `SLOWDNS_PROBE=path-ok-nxdomain`; SERVFAIL/timeout = gagal).
  Keluaran `SLOWDNS_PROBE_OK=` / `NSDNS_PROBE_OK=` /
  `SLOWDNS_RULES_OK=` + counter chain. Dipakai di `update-v76`,
  akhir `setup.sh` sebelum reboot, dan `ns-slowdns-rules-apply
  status`.
- **Gagal berarti gagal**: update yang probe-nya gagal sesudah satu
  retry perbaikan (dns53-apply + restart slowdns lalu nsdns
  berurutan + rules-apply + probe ulang) exit nonzero tanpa
  `[SUKSES]`. `setup.sh` yang probe-nya gagal **tidak reboot** dan
  mencetak error + langkah periksa. Pengecualian VPS NAT (UDP 53
  publik tidak diteruskan provider): probe dicetak
  (`SLOWDNS_PROBE_NAT_SKIP=1`), web/panel tetap dilanjutkan.
- Binary NSDNS v72-dnsttclock, material/kunci, OneRing, NAT WS tidak
  berubah; tidak ada root.key. APK Inject/Tunnel tidak berubah.

Update lewat NS Installer v1.3.20 paket bawaan v76, atau manual
`bash vip/update-v76.sh`. Keluaran wajib:

```
SLOWDNS_RULES_OK=1
SLOWDNS_PROBE_OK=1
NSDNS_PROBE_OK=1
[SUKSES] Update v76 selesai.
```

`SLOWDNS_PROBE=path-ok-nxdomain` boleh (backend menjawab, nama acak
memang tidak ada). Belum terbukti di VPS asli sampai update ini
dijalankan di sana dan baris probe di atas muncul.
