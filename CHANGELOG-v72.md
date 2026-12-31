# Panel v72 — Link OneRing akun Xray (sni=onering:host:bug)

- Akun **VMess/VLESS/Trojan WS-TLS** kini juga mengeluarkan **Link
  OneRing**: link WS-TLS yang sama persis (add/host/path/port publik
  NAT, mis. 30015 di NodeKPT), hanya SNI diganti format pemicu
  OneRing sejati aplikasi NS:
  `sni=onering:<host-domain>:<bug-host>`.
  - VLESS/Trojan: nilai SNI ter-URL-encode di query
    (`sni=onering%3Ahost.example%3Abug.example`), remark
    `-WS-TLS-ONERING` / `-WS-ONERING`.
  - VMess: field `sni` di JSON base64 berisi nilai mentah
    `onering:<host-domain>:<bug-host>`, remark `ps`
    `<user>-WS-TLS-ONERING`.
  - Link TLS/NTLS/gRPC lama dan SlowDNS Link **tidak berubah**.
    Shadowsocks/Hysteria/SSH tidak ditambah link OneRing.
- Muncul di: menu `addws`/`addvless`/`addtr`, `trialws`/
  `trialvless`/`trialtr`, portal web (buat akun, trial, detail
  akun, API `links.onering`), dan `cekakun`. Helper bersama baru
  `menu/ns-onering-link` (dipasang ke `/usr/local/sbin/` oleh
  update/setup; portal punya fallback inline bila helper belum ada).
- **Bug host** (prioritas): env `NS_ONERING_BUG` →
  `/etc/ns-panel/onering.conf` (`NS_ONERING_BUG=<bug>`) → default
  host-domain VPS (link tetap valid & memicu OneRing; isi bug
  operator untuk manfaat kuota bug).
  - Menu add* kini bertanya `Bug host OneRing [default]:` —
    Enter memakai default, isian valid disimpan ke
    `onering.conf` supaya trial/portal/cekakun memakai bug sama.
    `NS_ONERING_BUG` terisi / `NS_ONERING_NO_PROMPT=1` melewati
    prompt; trial & portal tidak bertanya (pakai config/default).
  - `update-v72.sh`/`setup.sh`: env `NS_ONERING_BUG` dipersist ke
    `onering.conf`; tanpa env config lama dipertahankan dan
    template dibuat bila belum ada. Keluaran update mencetak
    `ONERING_BUG=`.
- `update-v72.sh` mengikuti pola v71 (payload lengkap dicek dulu
  termasuk `menu/ns-onering-link`, menolak `root.key`, backup,
  menu/portal/helper dipasang, NSDNS v71-pacing tetap dipasang +
  restart, kontrak `NSDNS_CORE=`/CERT/WEB/WS dipertahankan).
- Termasuk semua perbaikan v62–v71. Material/kunci tidak berubah,
  tidak ada root.key. Akun & konfigurasi lama tidak disentuh.
