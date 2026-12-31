# Panel v70 — NSDNS pacer anti-bufferbloat (ping 3181 / channel full)

- Akar masalah: smux protokol v1 tidak punya flow-control window
  (MaxStreamBuffer tidak membatasi apa pun di v1; window hanya di v2,
  dan klien terpasang v1). Server menulis bulk download tanpa batas
  ke antrean KCP, jadi paket interaktif/ping antre di belakang
  ratusan KB..1 MiB pada drain 50-150KB/s = ping detik-an.
  Simulasi lokal (RTT resolver 150ms): 1 stream bulk ping p50 1,07s
  max 2,38s; 8 stream 3,7-4,6s.
- Server NSDNS: pacer downstream per sesi — antrean downstream maks
  ~8KB (feedback byte unik ter-deliver dari downbox, dedupe SN),
  chunk 4072B sejajar record Noise, bypass terbatas untuk tulisan
  kecil interaktif. Backpressure ke backend/mux/Dropbear-Xray.
  Simulasi: ping p50 216ms (1 stream) / ~356-423ms (8 stream,
  RTT 150-300ms), throughput sama/naik (down 128/100/83 KB/s pada
  RTT 50/100/200ms vs 110/97/81 di v69).
- Smux server: frame 32KB -> 8KB, bucket terima 1MiB -> 256KB.
- KCP server: window kirim 128 -> 64 segmen, interval 20 -> 10ms
  (ACK tetap dibatch; ACKNoDelay server terbukti membuang slot).
- Downbox: notify broadcast (dulu 1 waiter bangun per burst, sisanya
  parkir 25ms), waiter long-poll 8 -> 24, dedupe salinan retransmit,
  overflow tail-drop + purge ACK (dulu drop-oldest = head-of-line
  blocking di antrean terima KCP klien).
- Multiplexer: read 32KB -> 8KB, write-buffer asyncio 16KB,
  SO_RCVBUF/SNDBUF 32KB, TCP_NODELAY.
- install-nsdns.sh: `systemctl restart nsdns` (dulu `enable --now`,
  binary baru hasil update tidak pernah aktif selama service lama
  masih jalan — perbaikan v69 kemungkinan belum terpakai di VPS).
- Termasuk semua perbaikan v62-v69. Material/kunci tidak berubah,
  tidak ada root.key. Kompatibel klien terpasang (wire tidak berubah).
- Catatan: ping saat bulk UPLOAD masih bisa ~1,4s di simulasi:
  antreannya di KCP klien (smux v1 tanpa pacing di sisi aplikasi),
  tidak bisa diurut ulang dari server. Perlu pacer klien yang sama
  pada build aplikasi berikutnya.
