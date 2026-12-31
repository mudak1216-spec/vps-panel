# Panel v73 — Deployment server NSDNS (antre penuh/reconnect vs SlowDNS standar)

Audit deployment NSDNS vs SlowDNS standar merged di VPS yang sama.
Gejala: klien NSDNS antre penuh + reconnect loop, SlowDNS standar
bagus. Binary `nsdns-server` tetap **v71-pacing**, material/kunci
tidak berubah, tidak ada root.key. Akun & konfigurasi lama tidak
disentuh. NS Installer v1.3.17 bisa menjalankan zip ini lewat pilihan
file (script `update-vNN.sh` tertinggi dipilih otomatis); paket
bawaan di dalam APK v1.3.17 masih v72.

## Akar masalah server-side yang diperbaiki

1. **Routing NAT ter-pin conntrack (utama).** Query NSDNS diarahkan
   string-match `nsinject-` di tabel nat, padahal nat hanya
   dievaluasi pada paket pertama sebuah flow. Resolver yang memakai
   ulang socket sumber yang sama untuk query standar + NSDNS ke
   VPS:53 membentuk satu flow: backend ter-pin oleh query pertama,
   dan retry/reconnect klien terus me-refresh flow itu sehingga pin
   tidak pernah lepas — query NSDNS nyasar ke dnstt :5300 (atau
   sebaliknya), antre, reconnect berulang, sementara mode yang
   ter-pin tetap bagus. Perbaikan: query `nsinject-` diberi
   **conntrack zone 2** (`raw PREROUTING -j CT --zone 2`, balasan
   sport 15354 di `raw OUTPUT`), jadi tuple yang sama menjadi dua
   flow terpisah dan tiap paket ke backend yang benar. Kernel tanpa
   CT --zone: fallback routing lama + peringatan, keluaran
   `NSDNS_ZONE=0|1`.
2. **Buffer UDP kernel.** NSDNS satu socket UDP tanpa
   SetReadBuffer dan tanpa record-queue seperti standar
   (`-record-queue 2048`); burst poll/ACK/data ratusan qps mudah
   overflow `rmem_default` bawaan (~208KB) dan query dibuang
   diam-diam. `install-nsdns.sh` kini menulis
   `/etc/sysctl.d/99-ns-slowdns.conf` (raise-only): rmem/wmem
   max 4MiB, default 1MiB, `nf_conntrack_max` 262144,
   `somaxconn` 4096, diterapkan langsung + persist boot.
3. **Unit nsdns di bawah standar.** Dulu tanpa ExecStartPre routing
   (sesudah reboot bisa hidup tanpa routing), `After` mux tapi
   tidak `Wants` mux, tanpa `GOGC`, flag implisit. Sekarang setara
   `slowdns.service`: ExecStartPre rules-apply, Wants mux,
   `GOGC=300`, `-record-type hc -kcp-window 512` eksplisit,
   LimitNPROC/TasksMax. Catatan audit: menaikkan `-kcp-window`
   seperti standar (2048) tidak berpengaruh — core meng-clamp ke
   w=256 (server snd/rcv 64/128) dan MTU/pacer memang rancangan
   anti-bufferbloat, bukan kekurangan flag.
4. **slowdns-mux tanpa limit FD.** Unit mux tidak punya LimitNOFILE
   (soft bawaan 1024) padahal melayani semua stream standar+NSDNS.
   Sekarang 65535 + LimitNPROC/TasksMax + PYTHONUNBUFFERED.
5. **Multiplexer.** Task pipe dulu `create_task` tanpa referensi
   (bisa di-GC di tengah jalan) dan EOF satu arah menutup penuh
   arah sebaliknya (respons terpotong). Sekarang task dipegang +
   di-await, half-close `write_eof` + masa tenggang 5 detik,
   backlog accept 512. Ukuran buffer v70 dipertahankan: uji loopback
   menunjukkan buffer lebih kecil runtuh throughput-nya (4KB =
   ~42KB/s) dan akan mencekik SlowDNS standar.
6. **Restart memutus sesi.** Setiap install/update dulu me-restart
   mux (memutus SEMUA sesi standar+NSDNS) dan nsdns tanpa syarat.
   Sekarang restart hanya bila binary/material/unit/sysctl berubah,
   service tidak sehat, atau proses jalan masih memakai binary
   tertimpa (deleted).
7. **Persistensi + verifikasi.** `slowdns-rules.service` di-enable
   oleh install-nsdns (instalasi NSDNS-saja tidak lagi kehilangan
   routing sesudah reboot); sesudah start diverifikasi socket UDP
   15354 benar-benar listening + chain NAT berisi redirect NSDNS,
   keluaran `NSDNS_LISTEN=0|1`. Aturan cermin **IPv6** (ip6tables,
   hanya bila VPS punya IPv6 global; dulu query lewat AAAA timeout).
   Menu restart-all kini ikut me-restart/menampilkan `nsdns`.

## Cara update & bukti

- Lewat NS Installer v1.3.17: pilih file zip v73 ini (bukan paket
  bawaan v72), atau manual `bash vip/update-v73.sh` di VPS.
- Sesi SlowDNS/NSDNS yang sedang jalan putus sekali saat update ini
  (unit/mux berubah), sesudah itu update ulang tanpa perubahan tidak
  memutus sesi.
- Keluaran akhir harus memuat `NSDNS_CORE=nsdns-server v71-pacing`,
  `NSDNS_LISTEN=1`, `NSDNS_ZONE=1`. Bila `NSDNS_ZONE=0`, kernel VPS
  tidak mendukung CT --zone: routing lama tetap jalan, tetapi
  pinning flow resolver masih mungkin — laporkan untuk jalur lain.
- Tes HP: pakai SlowDNS standar dulu lalu langsung pindah NSDNS
  (dan sebaliknya) tanpa menunggu; keduanya harus tetap konek.

Termasuk semua perbaikan v62–v72 (termasuk link OneRing v72).
