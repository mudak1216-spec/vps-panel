# Panel v74 — NSDNS v72-dnsttclock (+ deployment v73)

- Binary `nsdns-server` diganti **v71-pacing -> v72-dnsttclock**,
  pasangan klien NSDNS v72 di NS Inject Pro v1.7.27 dan
  NS Tunnel Pro v1.3.18. Ini perbaikan akar antre penuh / ping
  melonjak / reconnect loop pada SlowDNS HC sendiri (NSDNS)
  dibanding SlowDNS standar.
- Termasuk semua perbaikan deployment **v73**: conntrack zone 2
  NSDNS (flow resolver sama tidak ter-pin backend pertama), cermin
  IPv6, sysctl buffer UDP + conntrack, unit nsdns setara standar,
  limit FD slowdns-mux, multiplexer half-close, restart hanya bila
  berubah, verifikasi listening UDP 15354.
- Termasuk link OneRing v72 dan semua perbaikan v62-v71.
- Material/kunci server tidak berubah; tidak ada `root.key` di
  paket. Akun & konfigurasi lama tidak disentuh.
- NS Installer v1.3.18 membundel paket update v74 ini sebagai
  paket bawaan.

## Cara update & bukti (urutan wajib)

1. Update panel v74 dulu (NS Installer v1.3.18 paket bawaan, atau
   manual `bash vip/update-v74.sh` di VPS sebagai root).
2. Keluaran akhir harus memuat
   `NSDNS_CORE=nsdns-server v72-dnsttclock`, `NSDNS_LISTEN=1`,
   dan `NSDNS_ZONE=1`. Bila `NSDNS_ZONE=0`, kernel VPS tidak
   mendukung CT --zone: routing lama tetap jalan tetapi pinning
   flow resolver masih mungkin — laporkan.
3. Baru timpa aplikasi: NS Inject Pro v1.7.27 / NS Tunnel Pro
   v1.3.18 (signer sama).
4. Tes HP: akun HC (NSDNS, NS nsinject-) vs VX/standar pada
   resolver yang sama, bergantian tanpa menunggu; keduanya harus
   tetap konek, ping tidak melonjak ke ribuan ms, tidak antre
   penuh/reconnect loop.
