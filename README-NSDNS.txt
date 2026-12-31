NSDNS DI PANEL VPS INI (SlowDNS gaya HC untuk NS Inject Pro, root sendiri)
==========================================================================

APA INI
NSDNS adalah server SlowDNS tambahan untuk aplikasi NS Inject Pro mode
HC (payload handshake khusus + autentikasi sertifikat, root milikmu
sendiri). Ia BERDAMPINGAN dengan SlowDNS lama, tidak menggantikannya:
  - dnstt merged lama tetap di UDP :5300 (NS 1FTunnel / HC / Xray).
  - nsdns-server dengar di UDP :15354.
  - Query DNS berlabel "nsinject-" diarahkan ke :15354 oleh aturan
    string-match di chain iptables SLOWDNS_MERGED, sebelum REDIRECT
    umum UDP 53 -> :5300. Query lain persis seperti sebelumnya.
  - Stream NSDNS diteruskan ke multiplexer lama 127.0.0.1:10053,
    jadi akun SSH/SlowDNS yang sama langsung bisa dipakai (SSH + Xray).

CARA PASANG
Instalasi baru panel v62: NSDNS terpasang OTOMATIS di dalam setup.sh
(nama dari env SLOWDNS_NSDNS_DOMAIN=nsinject-XXXX.<zona> bila NS
Installer mengirimnya, kalau tidak dibuat otomatis). Panel lama:
jalankan update-v62.sh. Manual (di VPS, sebagai root, dari folder vip/):
  bash install-nsdns.sh
  SLOWDNS_NSDNS_DOMAIN=nsinject-ab12.domainmu bash install-nsdns.sh
Installer membuat domain NS acak dan auto-pointing record NS di Cloudflare bila kredensial diberikan (env CF_API_TOKEN atau CF_EMAIL+CF_API_KEY). Installer membuat domain NS acak nsinject-XXXX.<domain VPS>, memasang
binary+material ke /opt/nsdns, unit systemd nsdns.service, aturan
routing, lalu menampilkan NS + pubkey. Domain bisa ditentukan sendiri:
  bash install-nsdns.sh nsinject-ab12.domainmu
Label pertama WAJIB berawalan "nsinject-" (dipakai routing iptables).
Jalankan ulang aman (idempotent, domain lama dipertahankan).

DELEGASI DNS (wajib, sekali saja)
Di Cloudflare/panel domain, buat record NS untuk domain NSDNS yang
mengarah ke hostname VPS (yang punya record A ke IP VPS), contoh:
  nsinject-ab12   NS   panel.domainmu
Tanpa delegasi ini query tidak akan sampai ke VPS.

YANG DIDAPAT PENGGUNA
Saat membuat akun SlowDNS (menu terminal maupun web portal), output
akun sekarang juga menampilkan, bila NSDNS terpasang:
  NS NS Inject : nsinject-XXXX.domainmu
  PubKey NSDNS : <pubkey>
  Tipe NSDNS   : HC
Di aplikasi NS Inject Pro: protokol SlowDNS, tipe HC (atau toggle
SlowDNS HC), isi NS + pubkey di atas, resolver DNS operator/otomatis,
username/password akun SSH yang sama. Info SlowDNS lama (1FTunnel,
HTTP Custom, Xray) tetap tampil seperti sebelumnya.

KEAMANAN MATERIAL
Folder nsdns/ di zip ini berisi material server MILIKMU
(server-material.json + server-noise.key). Itu rahasia: jangan
dibagikan, jangan diunggah ke tempat publik. Di VPS installer
memasangnya dengan izin 600 di /opt/nsdns. root.key tidak ada di
paket ini dan tidak perlu ada di VPS; simpan privat/offline.

LEPAS
  bash install-nsdns.sh uninstall
Menghentikan service dan routing NSDNS; SlowDNS lama tidak diubah.

CATATAN
Belum teruji di VPS langsung dari sisi pembuat paket: uji pertama
sebaiknya satu akun tes, cek journalctl -u nsdns dan log aplikasi.
Bila gagal, SlowDNS lama tetap jalan; uninstall mengembalikan
keadaan semula.

=== v60: Perbaikan login web + server NSDNS v2 ===
- Login web lewat HTTP tidak lagi kembali ke menu awal (cookie Secure
  kini hanya dikirim lewat HTTPS; jalur HTTP ditandai skema aslinya).
- HTTPS: sertifikat kedaluwarsa/self-signed diterbitkan ulang otomatis
  saat update; HSTS hanya dikirim lewat HTTPS.
- Binary server NSDNS di paket ini v2 (konkuren/batch), cocok dengan
  NS Inject Pro v1.6.8. Client lama tidak kompatibel mode HC.
Update VPS yang sudah terpasang (tanpa install ulang, akun aman):
  unzip -o vps-panel-v60-nsdns-webfix.zip
  bash vip/update-web-portal-fix.sh

=== v73: Perbaikan deployment NSDNS (antre/reconnect) ===
- Routing NSDNS kini memakai conntrack zone 2 (raw PREROUTING/OUTPUT
  CT --zone) supaya flow resolver yang sama tidak ter-pin ke backend
  query pertama (standar :5300 vs NSDNS :15354). Bukti di keluaran
  install/update: NSDNS_ZONE=1 dan NSDNS_LISTEN=1.
- sysctl /etc/sysctl.d/99-ns-slowdns.conf: buffer UDP + conntrack
  dinaikkan (raise-only) untuk burst query resolver.
- Unit nsdns setara SlowDNS standar (ExecStartPre routing, Wants
  mux, GOGC=300, flag eksplisit -record-type hc -kcp-window 512);
  slowdns-mux kini punya LimitNOFILE=65535.
- Multiplexer: half-close benar, task pipe tidak di-GC, backlog
  accept 512. Restart mux/nsdns hanya bila berubah.
- Binary tetap v71-pacing; material/kunci tidak berubah.

=== v74: NSDNS v72-dnsttclock ===
- Binary nsdns-server v72-dnsttclock (ganti v71-pacing), pasangan
  klien NS Inject Pro v1.7.27 / NS Tunnel Pro v1.3.18.
- Termasuk deployment v73 (conntrack zone, sysctl, unit/mux).
- Bukti update: NSDNS_CORE=nsdns-server v72-dnsttclock,
  NSDNS_LISTEN=1, NSDNS_ZONE=1. Update panel dulu, baru aplikasi.
