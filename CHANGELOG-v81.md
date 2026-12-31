# Panel v81 — demux tanpa syarat + keygen NSDNS fresh (anti blackhole UDP53)

**Wajib update VPS** (paket UPDATE untuk panel yang sudah terinstal,
bukan instal ulang; akun & konfigurasi aman). Di p9kp update ini saja
cukup, **tidak instal ulang**. Untuk VPS IP publik (p9kp/9gu1
DigitalOcean, field NAT kosong port 80/443). VPS NAT indo
(30014/30015) tidak disentuh untuk SlowDNS: UDP 53 publik memang
tidak diteruskan provider di sana.

Temuan 19 Des 2026: VPS baru p9kp, delegasi
`nsinject-wabh.p9kp.sidik76.pp.ua` ada di Cloudflare, tetapi UDP 53
authoritative tidak menjawab sama sekali (Google SERVFAIL, Cloudflare
no reachable authority), sedangkan 9gu1 sehat apex NOERROR.

Akar: paket full v80 identik update v80 + README. Material NSDNS
tidak ada di zip dan tidak ada keygen. `setup.sh`
`stage_nsdns_payload` gagal hanya peringatan; `rules-apply` memasang
DNAT UDP 53 -> demux 127.0.0.1:5353 tanpa cek demux hidup;
`install-nsdns.sh` die cek material sebelum blok pasang demux;
kegagalan ditelan setup. Hasilnya DNAT ke port kosong: UDP 53
blackhole. Cek DNAT lama 15354/5300 di `install-nsdns.sh` juga selalu
gagal di arsitektur demux v80, probe retry setup tidak restart demux,
unit demux tanpa urutan boot.

Perbaikan v81:

- **Demux dipasang+enable tanpa syarat**, terpisah dari NSDNS, di
  semua jalur: update v81 (sebelum install-nsdns), `setup.sh`
  (`dns_fwd`), `install-slowdns-merged`, `install-dns53-split`,
  `install-nsdns.sh` (awal skrip), dan `ns-slowdns-rules-apply`
  (dari payload staging). Meniru `slowdns_repair_once` update v80.
- **Material NSDNS fresh dibuat di VPS** saat instal/update pertama
  yang belum punya material: `nsdns/nsdns-keygen.py` (stdlib
  python3, Ed25519/X25519 murni, format auth sama persis, teruji
  vektor RFC 8032/7748 + round-trip binary server lokal).
  **Paket zip tanpa secret**: tidak ada `root.key`,
  `client-material.json`, `server-material.json`,
  `server-noise.key`. Material lama terpasang dipertahankan apa
  adanya (akun/pubkey tidak berubah).
  Catatan jujur: root fresh bukan root lama yang dibawa APK NS
  Inject/Tunnel Pro sekarang, jadi `NSDNS_MATERIAL_FRESH=1` /
  `NSDNS_AUTH_COMPAT=0` dilaporkan apa adanya; client material
  pasangan root fresh tersimpan 0600 di `/opt/nsdns/`. Agar APK
  sekarang langsung bisa HC NSDNS di VPS fresh, salin material lama
  dari VPS lama ke `/opt/nsdns/` lalu update ulang.
- **`rules-apply` anti-blackhole**: DNAT ke :5353 hanya bila demux
  listen. Bila tidak, demux dipasang/dijalankan dulu; bila tetap
  mati, jump+DNAT dicabut, `SLOWDNS_DEMUX_OK=0`,
  `SLOWDNS_RULES_OK=0`, exit nonzero. Tidak ada DNAT ke port kosong.
- **`install-nsdns.sh` cek arsitektur demux**: chain DNAT
  127.0.0.1:5353 saja (tanpa DNAT 5300/15354/5354), demux listen
  :5353, backend NSDNS :15354 + standar :5300 listen.
- **Kegagalan NSDNS tidak ditelan** setup (instalasi berhenti dengan
  error jelas, demux tetap hidup). Probe wajib apex+poll NOERROR
  (backend + publik + tuple sama), demux masuk ringkasan
  (`SLOWDNS_DEMUX_OK=`) dan retry (restart demux dulu), urutan boot
  unit demux sebelum `slowdns-rules`/`slowdns`/`nsdns`/`ns-dns53-split`.

Update lewat NS Installer v1.3.25 paket bawaan v81, atau manual
`bash vip/update-v81.sh`. Urutan di p9kp: update saja (field NAT
kosong), cek keluaran wajib, baru tes HP. Keluaran wajib:

```
SLOWDNS_DEMUX_CORE=ns-dns-demux v81
NSDNS_CORE=nsdns-server v79-apex
NSDNS_LISTEN=1
NSDNS_BACKEND_OK=1
SLOWDNS_RULES_OK=1
SLOWDNS_PROBE_OK=1
NSDNS_PROBE_OK=1
SLOWDNS_DEMUX_OK=1
[SUKSES] Update v81 selesai.
```

Belum terbukti live sampai Ns update di p9kp/9gu1 dan tes dari HP.
Jangan klaim live/stabil sebelum log update + tes HP itu.
