# Panel v71 — NSDNS pacing v71 (pasangan Inject v1.7.22 / Tunnel v1.3.13)

- Binary server `nsdns/nsdns-server` naik ke **v71-pacing**
  (`nsdns-server -version` -> `nsdns-server v71-pacing`), pasangan
  klien NSDNS v71 di NS Inject Pro v1.7.22 dan NS Tunnel Pro
  v1.3.13. Pacing kini dua arah: pacer downstream server v70
  dipertahankan, sisi klien aplikasi ikut mem-pace antrean
  upstream/channel sehingga ping tidak antre di belakang bulk
  upload/download.
- `update-v71.sh` mengikuti pola v70: payload lengkap dicek dulu
  (termasuk menolak `root.key`), backup file lama, menu/portal/
  helper dipasang, payload NSDNS di-stage, lalu
  `install-nsdns.sh` memasang binary v71 dan me-restart service
  `nsdns` (binary baru langsung aktif, bukan menunggu reboot).
- Keluaran akhir update kini mencetak `NSDNS_CORE=` (versi binary
  aktif dari log install, fallback query `/opt/nsdns/nsdns-server
  -version`) di samping `NSDNS_NS=` / `NSDNS_PUBKEY=` /
  `NSDNS_POINTED=` dan kontrak CERT/WEB/WS yang sudah ada.
- Aplikasi pasangan: channel cap adaptif 16/13/10 dengan tier
  ping/DNS terpisah, hev-socks5 `max-session-count: 48` khusus
  SlowDNS, admission SOCKS fail-fast, dan koalesensi DNS.
  Urutan tes: update panel v71 dulu (lewat NS Installer
  v1.3.16), pastikan `NSDNS_CORE=nsdns-server v71-pacing`, baru
  timpa aplikasi ke v1.7.22 / v1.3.13.
- Termasuk semua perbaikan v62-v70. Material/kunci tidak berubah,
  tidak ada root.key. Akun & konfigurasi lama tidak disentuh.
