# Panel v77 — probe NSDNS poll valid + NXDOMAIN frame invalid

Gejala sesudah v76 (18 Des 2026, VPS 9gu1): log probe menunjukkan
`SLOWDNS_PROBE_OK=1` (backend 127.0.0.1:5300 menjawab NXDOMAIN),
`NSDNS_PROBE_BACKEND=127.0.0.1:15354 FAIL timeout`, `NSDNS_PROBE_OK=0`,
`SLOWDNS_RULES_OK=1`, dan counter DNAT chain kena. Backend NSDNS
sebenarnya sehat; update v76 gagal oleh probe-nya sendiri.

Akar masalah (direproduksi lokal): probe v76 mengirim
`x.<nsinject-...>` type61 ke backend NSDNS. Itu **bukan frame NSDNS
valid** (frame = clientID 8 byte + opcode + pad + data, base32).
`tunnel.Server.Handle` mengembalikan nil pada error ParseQuery/
ParseFrame, jadi server membuang query itu diam-diam — sedangkan
dnstt standar menjawab NXDOMAIN. Probe menunggu respons yang tidak
akan pernah datang, lalu menyatakan backend mati.

Perbaikan:

- **Probe** `media/ns-slowdns-probe`: NSDNS backend **dan** publik
  sekarang diprobe dengan **poll frame valid** (clientID 8 byte acak
  + opcode `0xe8` + 8 byte pad, base32 lowercase) type61, wajib
  **NOERROR** (fallback publik TXT juga poll valid). Ini membuktikan
  jalur NSDNS asli — delegasi, DNAT, backend — bahkan dengan binary
  lama. SlowDNS standar tidak berubah (NXDOMAIN tetap jalur-hidup,
  dicatat `SLOWDNS_PROBE=path-ok-nxdomain`).
- **Binary NSDNS** `v72-dnsttclock-probefix`: query frame-invalid di
  bawah domainnya dijawab **NXDOMAIN** dengan question ter-echo,
  seperti dnstt; query luar domain, apex, dan malformed tetap
  dibuang diam-diam. Pacing/stabilitas v72 tidak berubah.
- **install-nsdns.sh**: restart paksa bila binary/unit/domain
  berubah **atau** probe backend poll-valid gagal pada proses lama;
  verifikasi domain ExecStart unit == `/etc/nsdns/nsdomain`,
  material/pubkey ada, listener terlihat di `ss`, dan backend
  menjawab poll NOERROR. Keluaran kesehatan `NSDNS_LISTEN=` +
  `NSDNS_BACKEND_OK=`. Kegagalan mencetak `journalctl -u nsdns`
  (50 baris) + unit + `ss` (tanpa secret) langsung di log.
- Semua perbaikan v76 (DNAT UDP 53, dns53-apply, probe nyata, retry
  perbaikan, pengecualian NAT) dan sebelumnya tetap. Material/kunci
  tidak berubah; tidak ada root.key. APK Inject/Tunnel tidak berubah.

Update lewat NS Installer v1.3.21 paket bawaan v77, atau manual
`bash vip/update-v77.sh`. **Wajib update VPS** (binary + probe di
server). Keluaran wajib:

```
NSDNS_CORE=nsdns-server v72-dnsttclock-probefix
NSDNS_LISTEN=1
NSDNS_BACKEND_OK=1
SLOWDNS_RULES_OK=1
SLOWDNS_PROBE_OK=1
NSDNS_PROBE_OK=1
[SUKSES] Update v77 selesai.
```

`NSDNS_PROBE=path-ok` (NOERROR) adalah bukti jalur NSDNS hidup.
Belum terbukti di VPS asli sampai update ini dijalankan di sana dan
baris di atas muncul.
