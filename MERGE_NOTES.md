# MERGE NOTES — SlowDNS merged v58.5 (standalone v9.9 → panel)

Tanggal: 2026-12-08. Status: **dibangun + terverifikasi offline (bash -n + sim-test
fake-root 74/74 PASS). Belum dites di VPS/HP asli.**

## 1. Alasan merge

Panel v11 memakai DUA dnstt (lama + 1FTunnel) + dispatcher UDP :53, tunnel domain
diketik manual di menu [23] opsi 1, dan domain Xray/HC diturunkan jadi
`nsx.<parent>` / `slow.<parent>` — TIDAK cocok dengan nama random auto-pointing
(`ns-xxxx` / `nsx-xxxx`), sehingga NS 1FTunnel dan NS Xray tidak terpasang.
User (2026-12-08 ~14:14 WIB): *"Seharusnya menggunakan slowdns standalone
alur dan struktur nya untuk slowdns dan gabungkan ke script vps panel."*

## 2. Perbandingan alur / struktur

| Aspek | Standalone v9.9 (TERBUKTI di HP) | Panel v58.2 + v11 (lama) | Panel merged v58.5 (baru) |
|---|---|---|---|
| dnstt | SATU sc-fast25, `-udp :5300` semua interface | DUA: dnstt lama (IP-publik:53) + dnstt-1ftunnel (127.0.0.1:5300) | SATU sc-fast25, `-udp :5300` semua interface |
| Dispatcher UDP :53 | tidak ada (REDIRECT `:53 → :5300`) | ada (`slowdns-dispatch.py`, rute by suffix) | DIHAPUS (REDIRECT `:53 → :5300`, chain `SLOWDNS_MERGED`) |
| Kunci dnstt | satu (`/etc/slowdns-standalone/server.key`) | dua kunci dnstt (lama + 1FTunnel) + HC | SATU: kunci lama `/etc/slowdns/server.key` dipakai ulang; HC relay kunci sendiri `/etc/slowdns-hc/server.key` |
| Upstream SSH | `127.0.0.1:22` | mux `127.0.0.1:10053` | mux `127.0.0.1:10053` (panel, bukan `:22`) |
| HC relay | `127.0.0.1:15353` | `127.0.0.1:15353` | `127.0.0.1:15353` (sama) |
| Xray | ter-bundle (WS 10001/10002/10003) | panel (`/usr/local/bin/xray`, `/etc/xray/config.json`) | panel dipakai ulang — TIDAK ada core Xray kedua |
| UDPGW | 7100/7200/7300 | 7100/7200/7300 (`ns-udpgw`) | dipertahankan, tidak disentuh |
| Skema domain | 4 nama random: Host, `ns-xxxx`, `slow-xxxx`, `nsx-xxxx` | Host + `slow.<parent>`; v11: tunnel manual + `nsx.<parent>`/`slow.<parent>` | 4 nama random (standalone). TIDAK ADA turunan `nsx.<parent>`/`slow.<parent>` |
| Form setup | satu form (Host + 3 domain) + ringkasan + konfirmasi | `pasang_domain()`: Host + NS HC saja; tunnel domain diketik di menu [23] | satu form (Host + 3 domain) + ringkasan + konfirmasi di awal setup SlowDNS |
| Auto-pointing | AKHIR, pilihan bernomor 1 Manual / 2 Auto-pointing, default Manual, random ulang bila bentrok (max 10x), 7 record | ada di `pasangdomain` (2 record saja) | AKHIR, 1 Manual / 2 Auto-pointing, default Manual, 7 record (A Host + A/NS × 3, NS → Host VPS) |
| Kredensial Cloudflare | disimpan `/etc/slowdns-standalone/cf.env` mode 600 setelah validasi | ditanya saat jalan, tidak disimpan | ditanya saat jalan, **TIDAK disimpan** (keputusan panel v58.5 — berbeda dari standalone; lihat §5) |
| Instal ulang | idempotent (kunci/akun/domain dipertahankan) | v11: kunci dibuat sekali; instal ulang setup.sh bisa hapus DB | idempotent (kunci, akun, domain dipertahankan) |
| Menu | `m-slowdns` | [05] `m-slowdns` + [23] `m-slowdns-1ftunnel` | [05] `m-slowdns` saja; [23] DIHAPUS (lihat §6) |
| Banner | HTML milik user (kotak cyan `⚡ NS SLOWDNS VIP ⚡`) | sama (issue.net) | dipertahankan, tidak diubah |

File domain (satu baris per file, tanpa spasi):

| Nama | File |
|---|---|
| Host VPS | `/etc/xray/domain`, `/root/domain` |
| NS 1FTunnel (`ns-xxxx`) | `/etc/slowdns/nsdomain`, `/etc/xray/dns`, `/root/nsdomain` |
| NS HTTP Custom (`slow-xxxx`) | `/etc/slowdns/hc-domain` |
| NS Xray (`nsx-xxxx`) | `/etc/slowdns/xray-domain` |
| Marker merged | `/etc/slowdns/merged` (isi `v58.5-merged <tanggal>`) |
| Kunci dnstt | `/etc/slowdns/server.key` (0600 `dnstt:dnstt`) + `.pub` (0644) |
| Kunci HC relay | `/etc/slowdns-hc/server.key` (0600 `dnstt:dnstt`) + `.pub` (0644) |

Catatan kunci: "SATU kunci" = satu kunci dnstt untuk NS 1FTunnel DAN NS Xray
(keduanya memakai pubkey yang sama — jangan tampilkan seolah kunci berbeda).
Kunci HC relay TETAP terpisah, jadi yang tampil ada DUA pubkey: pubkey dnstt
dan pubkey HC. Pada upgrade, kunci dnstt LAMA dipakai ulang supaya akun yang
sudah dibuat (contoh "tes") tetap jalan tanpa ganti pubkey; kunci HC lama
(v11) juga dipakai ulang bila ada.

## 3. Arsitektur merged

```
HP --UDP 53--> REDIRECT :53 -> :5300 (chain SLOWDNS_MERGED, ns-slowdns-rules-apply)
                 |
            dnstt sc-fast25 (User=dnstt, -udp :5300, -mtu 1232)
              |-- ns-xxxx  -> mux 127.0.0.1:10053 -> Dropbear :109 / Xray via nginx :1010
              |-- slow-xxxx -> HC relay 127.0.0.1:15353 -> mux 127.0.0.1:10053
              |-- nsx-xxxx  -> Xray WS loopback 10001/vless, 10002/vmess, 10003/trojan-ws
            UDPGW ns-udpgw 7100/7200/7300 (DNS rewrite 8.8.8.8:53)
```

- `media/ns-dns53-apply`: JANGAN hapus REDIRECT `:53 → :5300` bila marker
  `/etc/slowdns/merged` ada (guard v58.5). Aturan OUTPUT redirect ke
  `ns-dnsfwd` (127.0.0.1:53) tetap dipertahankan.
- `media/cek-browsing`: hop 1 + 6c disesuaikan (service `slowdns`/`slowdns-hc`,
  pendengar UDP `:5300`, bukan konflik bind dispatcher).
- Unit: `slowdns.service` (dnstt), `slowdns-hc.service` (relay),
  `slowdns-rules.service` (terapkan aturan saat boot). Template di
  `slowdns-merged/*.service` memakai placeholder `__SSH_DOMAIN__`,
  `__HC_DOMAIN__`, `__XRAY_DOMAIN__` yang disubstitusi saat render
  (`render-units`); installer MENOLAK lanjut bila placeholder tersisa.
- Port 22 sshd dipertahankan. Struktur koneksi lain yang sudah benar tidak
  diubah. Portal API tidak disentuh (`web-portal/app.py` tidak diubah); hanya
  helper `web-portal/create-account` (`xray_ns()`/`ft_pub()`) yang menunjuk
  ke path merged dengan fallback v11.

## 4. Kontrak NS Installer (untuk update installer terpisah — BUKAN tugas merge ini)

Panel hasil merge membaca keempat nama dengan prioritas:
**env > file kontrak > stdin setup.sh > prompt interaktif**.
Tidak pernah menebak nama diam-diam; bila ada nama yang hilang dan stdin
bukan terminal, gagal dengan pesan jelas (suruh update NS Installer atau
jalankan setup.sh manual).

### 4.1 File kontrak — `/root/ns-installer-domains` (0600, format KEY=VALUE)

```
HOST=pejk.nsstorevpn.pp.ua
NS_TUNNEL=ns-ab12.nsstorevpn.pp.ua
NS_HC=slow-cd34.nsstorevpn.pp.ua
NS_XRAY=nsx-ef56.nsstorevpn.pp.ua
```

Nama alternatif dengan prefix `NS_INSTALLER_` juga diterima
(`NS_INSTALLER_NS_TUNNEL`, `NS_INSTALLER_NS_HC`, `NS_INSTALLER_NS_XRAY`,
`NS_INSTALLER_HOST`). File ini ditulis oleh `setup.sh` (dari stdin/env),
oleh `menu/pasangdomain`, dan oleh `update-slowdns-merged.sh`.

### 4.2 Environment variables

```
NS_MERGED_TUNNEL=ns-ab12.nsstorevpn.pp.ua
NS_MERGED_HC=slow-cd34.nsstorevpn.pp.ua
NS_MERGED_XRAY=nsx-ef56.nsstorevpn.pp.ua
```

Legacy (tetap diterima): `DOMAIN_VIP` (= Host), `NS_VIP` (= NS HC).
`setup.sh` mengekspor `NS_MERGED_*` ke installer SlowDNS.

### 4.3 stdin `setup.sh` — 4 baris

```
<Host VPS>
<NS tunnel ns-xxxx>
<NS HC slow-xxxx>
<NS Xray nsx-xxxx>
```

Contoh: `pejk.nsstorevpn.pp.ua`, `ns-ab12.nsstorevpn.pp.ua`,
`slow-cd34.nsstorevpn.pp.ua`, `nsx-ef56.nsstorevpn.pp.ua`.
Bila stdin hanya 2 baris (installer lama v1.3.2: Host + HC), setup.sh mencoba
`/dev/tty` untuk dua nama yang kurang; bila tidak ada tty, gagal dengan pesan
jelas (update NS Installer atau jalankan setup.sh manual) — tidak menebak.

## 5. Perbedaan dari standalone yang disengaja

1. **Kredensial Cloudflare tidak disimpan.** Standalone menyimpan ke
   `cf.env` mode 600; panel v58.5 mengikuti keputusan panel v11 (ditanya
   saat jalan, tidak disimpan dalam bentuk apa pun). Alasan: panel sudah
   memakai pola itu dan kredensial tidak boleh menetap di VPS panel.
2. **Upstream SSH = mux `127.0.0.1:10053`, bukan `127.0.0.1:22`.** Akun panel
   lewat Dropbear `:109` via mux; SSH langsung `:22` tidak dipakai jalur
   SlowDNS.
3. **Xray panel dipakai ulang** (binary + config + unit `xray` sudah ada);
   tidak ada core Xray kedua seperti standalone.
4. **Tidak ada reboot otomatis di akhir instalasi.** Standalone reboot di
   akhir; panel hanya menawarkan reboot di akhir updater (default Tidak).

## 6. Keputusan menu

- **[05] `m-slowdns` = SATU-SATUNYA menu SlowDNS** setelah merge.
  Opsi 1–9 = perintah akun (tidak berubah: buat/hapus/cek/renew/trial).
  Opsi 10 = Konfigurasi NS / Domain Terowongan (form 4 domain + ringkasan +
  konfirmasi). Opsi 11 = Cek Akun Slowdns. Opsi 12 = Pasang Domain
  (Cloudflare, 4 domain). Opsi 13 = Info Koneksi. Opsi 14 = Status /
  Restart Service. Opsi 15 = Auto-Pointing (pilihan 1 Manual / 2
  Auto-pointing). Opsi 16 = Toggle App Lock.
- **[23] `m-slowdns-1ftunnel` DIHAPUS** (menu `menu/menu` entri 23 dihapus,
  file `menu/m-slowdns-1ftunnel` + direktori `slowdns-1ftunnel/` dihapus,
  updater v11 `update-1ftunnel-slowdns.sh` + zip v6–v11 dihapus).
  Fungsinya (pasang/konfigurasi, info koneksi, status/restart, App Lock)
  pindah ke menu [05] opsi 10/13/14/16. Ini dicatat di sini dan di
  CHANGELOG-v58.md, bukan penghapusan diam-diam.
- Perintah akun tetap lewat jalur lama (`addslowdns`, `delslowdns`,
  `cekakun`, `trial`, `renew`, dll.) — tidak ada perintah akun baru.

## 7. Format tampilan akun (NS TUNNELING VIP)

Berlaku untuk SEMUA pembuatan akun (SSH, Xray, SlowDNS) — NS lengkap muncul
di setiap output pembuatan akun, sesuai requirement 14:18 + 14:20 WIB.
Struktur meniru contoh referensi user (seksi akun, seksi SlowDNS 3-path,
seksi ports & spec, blok parser salin-tempel, masa aktif/dibuat/berakhir,
footer) tapi dengan BRANDING, DOMAIN, dan PORT MILIK KITA — bukan Idlvpn.
Password ditampilkan lengkap (pola panel selama ini, seperti `cekakun`).

- Implementasi: helper bersama `menu/ns-slowdns-display` (fungsi `nsd_load`,
  `nsd_show_3path [tunnel|xray]`, `nsd_show_ports`, `nsd_show_parser <user>
  <pass>`, `nsd_show_footer <aktif> <dibuat> <berakhir>`, `nsd_ssh_link`,
  `nsd_dns_tag`). Semua membaca domain + pubkey dari file hasil merge
  (§2) dengan fallback v11 bila file merged belum ada — tidak ada hardcode
  domain/pubkey di kode tampilan.
- Akun Xray menampilkan NS Xray paling atas di seksi 3-path, tapi tetap
  lengkap dengan 3-path.
- Ports & spec = port ASLI panel (verifikasi dari `setup.sh`): OpenSSH 22;
  Dropbear 109, 143; WS TLS 443; WS Non-TLS 80; SlowDNS 53 UDP; UDPGW
  7100/7200/7300. Port WS alternatif (8080/8880/2082) yang diklaim `addssh`
  lama TIDAK dicantumkan — belum terverifikasi.
- Tag DNS parser memakai identitas kita: `8.8.8.8:53#<dns-tag akun>`
  (tag = username kecil, hanya `a-z0-9-`, tanpa awalan/akhiran `-`).
- Link Xray-over-SlowDNS (format standalone v9.9):
  - VLESS/Trojan: `...:80?...&slowdns=<nsx>&slowdnskey=<pubkey>#<user>`
  - VMess: JSON dengan `"slowdns"`, `"slowdnskey"`, `"dns":"8.8.8.8:53#<tag>"`
  - SSH: `ssh://<user>:<pass>@<host>:22?slowdns=<ns>&slowdnskey=<pubkey>#<user>`
    (semua komponen di-encode URL).

### 7.1 Contoh output lengkap — akun SSH/SlowDNS (domain contoh)

```
━━━ NS TUNNELING VIP | SSH ACCOUNT ━━━
Host        : pejk.nsstorevpn.pp.ua
Username    : tes
Password    : 123
Target      : -
Batas IP    : 10 IP
Kuota       : 10000 GB
━━━ SLOWDNS 3-PATH ━━━
NS 1FTunnel    : ns-ab12.nsstorevpn.pp.ua
PubKey         :
  aaaa… (64 hex, pubkey dnstt)
NS HTTP Custom : slow-cd34.nsstorevpn.pp.ua
PubKey HC      :
  bbbb… (64 hex, pubkey HC relay)
NS Xray        : nsx-ef56.nsstorevpn.pp.ua
PubKey         : (sama dengan NS 1FTunnel)
━━━ PORTS & SPEC ━━━
• OpenSSH    : 22
• Dropbear   : 109, 143
• WS TLS     : 443
• WS Non-TLS : 80
• SlowDNS    : 53 (UDP)
• UDPGW      : 7100, 7200, 7300
━━━ SLOWDNS PARSER ━━━
Host        : pejk.nsstorevpn.pp.ua:22
Nameserver  : ns-ab12.nsstorevpn.pp.ua
Public Key  : aaaa… (64 hex, pubkey dnstt)
DNS         : 8.8.8.8:53#tes
Username    : tes
Password    : 123
━━━━━━━━━━━━━━━━━━━━━━━━━━
SSH Link:
ssh://tes:123@pejk.nsstorevpn.pp.ua:22?slowdns=ns-ab12.nsstorevpn.pp.ua&slowdnskey=aaaa…#tes
━━━━━━━━━━━━━━━━━━━━━━━━━━
Masa Aktif  : 30 Hari
Dibuat Pada : 08 Dec, 2026
Berakhir    : 07 Jan, 2027
━━━ NS TUNNELING VIP ━━━
```

### 7.2 Contoh output lengkap — akun Xray (VLESS)

Seksi akun + link seperti `addvless` lama (Host, UUID, Exp, Link TLS/Non-TLS
+ Link SlowDNS), lalu seksi 3-path dengan **NS Xray paling atas**:

```
━━━ SLOWDNS 3-PATH ━━━
NS Xray        : nsx-ef56.nsstorevpn.pp.ua
PubKey         :
  aaaa… (64 hex, pubkey dnstt)
NS 1FTunnel    : ns-ab12.nsstorevpn.pp.ua
PubKey         : (sama dengan NS Xray)
NS HTTP Custom : slow-cd34.nsstorevpn.pp.ua
PubKey HC      :
  bbbb… (64 hex, pubkey HC relay)
━━━ PORTS & SPEC ━━━
• OpenSSH    : 22
• Dropbear   : 109, 143
• WS TLS     : 443
• WS Non-TLS : 80
• SlowDNS    : 53 (UDP)
• UDPGW      : 7100, 7200, 7300
```

**Rapikan tampilan (user 2026-12-08 15:05 WIB, tetap v58.5):** label atas
bukan lagi `NS SlowDNS` melainkan `NS 1FTunnel` (`cekakun`, `addslowdns`,
`trialws`, `trialvless`, `trialss`, `trialtr`) — karena NS yang tampil
itu memang NS 1FTunnel, bukan NS generik. Pubkey 64-hex TIDAK lagi
dicetak sebaris dengan label: kunci sepanjang 64 karakter melewati
lebar kotak (82 karakter > lebar terminal ~80), sehingga baris
terbungkus dan kurung tutup kotak `║` jatuh ke baris berikutnya
(`d312 ║`). Kini label `Pub Key`/`PubKey` dicetak di baris sendiri,
kunci utuh di baris berikutnya (indent 2 spasi) — tetap bisa
disalin utuh, tanpa artefak. Kotak atas TIDAK dihapus (permintaan user:
jangan dihilangkan, dibuat rapih saja).

Link SlowDNS VLESS (contoh, format standalone v9.9):

```
vless://<uuid>@pejk.nsstorevpn.pp.ua:80?path=%2Fvless&security=none&encryption=none&type=ws&slowdns=nsx-ef56.nsstorevpn.pp.ua&slowdnskey=aaaa…#tes
```

## 8. Jalur update VPS Linode (sudah terinstal v58.2+v11)

Dua cara (isi sama, kemasan berbeda):

1. **Zip panel penuh `vps-panel-v58.5.zip`** — berisi `update-slowdns-merged.sh`
   di root `vip/`.
2. **Zip update terpisah `update-slowdns-merged.zip`** (lebih ringan) —
   berisi `update-slowdns-merged.sh` + `slowdns-merged/` + `menu/` +
   `media/ns-dns53-apply` + `web-portal/create-account`.

Langkah di VPS (sebagai root):

```bash
unzip -o update-slowdns-merged.zip -d /tmp/merged-update
cd /tmp/merged-update
bash update-slowdns-merged.sh
```

Yang dilakukan updater (berurutan):

1. Backup ke `/root/slowdns-merge-backup-<timestamp>/` (unit, file domain,
   kunci, helper, menu).
2. Tentukan 4 nama: kontrak `/root/ns-installer-domains` → discovery
   Cloudflare (kredensial ditanya, tidak disimpan) → tunnel-domain lama
   v11 (`/etc/dnstt-1ftunnel/tunnel-domain`) → prompt manual (default
   nama random baru). Catat pubkey lama.
3. Hentikan + hapus jalur lama: unit `dnstt-1ftunnel`, `slowdns-dispatch`,
   binary lama, `/etc/dnstt-1ftunnel`, helper lama, `menu [23]`.
4. Pasang payload merged + menu/helper baru + tulis kontrak domain.
5. Jalankan `ns-slowdns-setup install` (kunci lama dipakai ulang;
   verifikasi sha256 binary dulu; smoke test `-gen-key`; render unit;
   aturan iptables; restart berurutan mux → dnstt `:5300` → HC `:15353`).
6. Verifikasi: `systemctl is-active` (slowdns, slowdns-hc, slowdns-mux),
   `ss` `*:5300`, tidak ada listener `:5301`, unit v11 hilang,
   REDIRECT `:53 → :5300` terpasang (cek chain `SLOWDNS_MERGED` + jump
   PREROUTING), **pubkey dnstt SAMA dengan sebelum update**. Bila ada
   [GAGAL], updater berhenti dan TIDAK menawarkan reboot.
7. Cetak info koneksi (NS + pubkey) + tawar reboot (default Tidak).

Dampak ke akun: user/pass TIDAK berubah. NS LAMA PENSIUN — ganti NS di
aplikasi 1FTunnel/HTTP Custom ke nama baru (`ns-ab12…` / `slow-cd34…` /
`nsx-ef56…`).

## 9. File yang diubah / dibuat / dihapus

### Dibuat (baru)

- `slowdns-merged/install-slowdns-merged` — installer inti (install /
  render-units / auto-point / status; fungsi Cloudflare dari standalone)
- `slowdns-merged/cf-lib.sh` — library Cloudflare untuk updater
- `slowdns-merged/slowdns.service`, `slowdns-hc.service`,
  `slowdns-rules.service` — template unit (placeholder `__...__`)
- `slowdns-merged/ns-slowdns-rules-apply` — aturan iptables merged
  (chain `SLOWDNS_MERGED`, REDIRECT `:53 → :5300`, NOTRACK cleanup,
  perbaikan stub systemd-resolved)
- `slowdns-merged/dnstt-server-linux-amd64`, `dnstt-server-linux-arm64`,
  `slowdns-hc`, `SHA256SUMS` — binary sc-fast25 + HC (hash terverifikasi OK)
- `slowdns-merged/BINARIES-README.txt`
- `update-slowdns-merged.sh` — updater VPS (lihat §8)
- `menu/ns-slowdns-display` — helper tampilan bersama (§7)
- `menu/m-slowdns` — ditulis ulang (opsi 1–16, lihat §6)
- `MERGE_NOTES.md` (file ini)

### Diubah

- `setup.sh` — form 4 domain (`input_domain_ns`/`pasang_domain`),
  `ssh_slow()` merged, MENU_FILES tanpa `m-slowdns-1ftunnel`
- `menu/menu` — entri [23] dihapus
- `menu/update-menu` — MENU_FILES
- `menu/pasangdomain` — ditulis ulang ke skema 4 domain (7 record) +
  tawar pasang SlowDNS merged langsung
- `menu/addssh` — helper display + blok NS lengkap + SSH link
- `menu/addslowdns`, `menu/trialslowdns` — path merged + seksi 3-path /
  parser / ports / footer
- `menu/cekakun` — path merged (detail view) + seksi 3-path / parser / ports
- `menu/addvless`, `menu/addws`, `menu/addtr` — NS Xray + pubkey dari file
  merged + seksi 3-path (Xray utama) + ports + footer
- `web-portal/create-account` — `xray_ns()`/`ft_pub()` ke path merged
  (fallback v11); portal API tidak disentuh
- `media/ns-dns53-apply` — guard: jangan hapus REDIRECT bila marker
  `/etc/slowdns/merged` ada
- `media/cek-browsing` — hop 1 + 6c untuk struktur merged
- `CHANGELOG-v58.md` — entri v58.5 (lihat catatan versi di bawah)

### Dihapus

- `slowdns-1ftunnel/` (dispatcher + installer v11 + unit + binary vendored)
- `menu/m-slowdns-1ftunnel`
- `slowdns/dnstt-server`, `slowdns/nameserver`, `slowdns/slowdns-net-hook`,
  `slowdns/slowdns.service` (template lama)
- `update-1ftunnel-slowdns.sh` + `update-1ftunnel-slowdns*.zip` (v6–v11)
  — updater v11 yang sudah tidak berlaku; menjalankannya akan merusak
  setup merged

### Catatan versi

Zip ini bernama `vps-panel-v58.5.zip` (menggantikan build background-pass
2026-11-30 yang belum diserahkan). Entri changelog ditulis sebagai **v58.5**
karena tree ini sudah berisi v58.3 (speedtest, 2026-11-30) dan v58.4
(1FTunnel, 2026-12-05). Penomoran diputuskan final v58.5 oleh parent
(2026-12-08): nama zip, changelog, marker, dan pesan installer/updater
semua v58.5.

## 10. Verifikasi yang sudah dilakukan (offline, tanpa VPS/HP)

- `bash -n` pada 23 script yang diubah/dibuat — SEMUA OK.
- `diff -rq` vs `vps-panel-v58.2-work/vip` — hanya file yang tercantum di §9
  yang berubah (plus perbedaan v58.3/v58.4 yang sudah ada di tree sebelum
  merge: speedtest, dns53-split, dnsfwd, udpgw, xray.conf, app.py).
- Bind: `-udp :5300` di unit merged; tidak ada `127.0.0.1:5300` di kode
  merged (kecuali komentar yang menjelaskan larangannya).
- Tidak ada hardcode `lotnok`/`jawa` dan tidak ada secret tertanam di kode
  baru (grep).
- Placeholder `__...__` hanya ada di template; installer menolak bila
  tersisa setelah substitusi (diuji sim-test).
- **Sim-test fake-root** (`sim-test-merged.sh`, pola `sim-test.sh`
  standalone, `unshare -rm`, stub systemctl/ss/iptables/curl/chown/install):
  **74/74 PASS**, mencakup updater end-to-end dari keadaan v11 (kontrak
  lengkap), kunci lama dipakai ulang (pubkey byte-identik), unit hasil
  render (bind, flag, 3 domain), status + render-units, helper tampilan,
  guard `ns-dns53-apply` (REDIRECT dipertahankan saat marker ada,
  dihapus saat marker tidak ada), dan smoke test `-gen-key` binary asli.
- **Dua bug nyata ditemukan + diperbaiki berkat sim-test:**
  1. `LIB_DIR` installer dihitung dari lokasi script — saat terpasang di
     `/usr/local/sbin`, binary dicari di `/usr/local/sbin` dan installer
     gagal. Kini fallback ke
     `/usr/local/lib/ns-tunneling/slowdns-merged` bila `SHA256SUMS`
     tidak ada di sebelah script (override env `NS_MERGED_LIB_DIR`).
  2. Pola grep verifikasi REDIRECT (`dport 53.*redir.*5300` di PREROUTING)
     tidak pernah cocok — iptables mencetak `REDIRECT` huruf besar dan
     aturannya tinggal di chain `SLOWDNS_MERGED`, bukan di PREROUTING
     langsung. Updater + status installer kini memeriksa chain + jump
     PREROUTING.
  3. **Pola cek listen `:5300` salah (ditemukan di VPS Linode 2026-12-08
     14:46 WIB, BUKAN oleh sim-test):** installer + updater memeriksa
     `ss` dengan pola `"0.0.0.0:5300"`, padahal `ss` asli mencetak
     listener UDP wildcard sebagai `*:5300` — jadi cek selalu gagal
     walau service jalan dan mendengarkan dengan benar (journal +
     `systemctl status` + `ss -ulnp` di VPS membuktikan service aktif,
     pubkey lama `866c6a8e…` diterima sc-fast25, `*:5300` ter-listen).
     Sim-test ikut salah karena stub `ss`-nya mencetak `0.0.0.0:5300`
     (format TCP), bukan format UDP asli. Perbaikan: pola cek menjadi
     `'\(\*\|0\.0\.0\.0\):5300'` (cocok dengan kedua format, tetap
     menolak `127.0.0.1:5300` — diuji 4 kasus: `*:5300` MATCH,
     `0.0.0.0:5300` MATCH, `127.0.0.1:5300` TIDAK, kosong TIDAK);
     stub `ss` sim-test diubah mencetak `*:5300` seperti aslinya.
     Pelajaran: stub harus meniru format keluaran perintah asli,
     bukan format yang diasumsikan cek.

## 11. Yang MASIH butuh tes di VPS / HP (belum dilakukan)

1. **VPS Linode (157.230.42.118, host `pejk.nsstorevpn.pp.ua`):** jalankan
   updater (§8), lalu periksa `systemctl status slowdns slowdns-hc`,
   `ss -ulnp | grep 5300`, `iptables -t nat -S SLOWDNS_MERGED`,
   `cekakun slowdns` (akun "tes" harus tampil dengan NS baru + pubkey
   lama), dan `menu [05]` opsi 13/14/15.
2. **HP (1FTunnel ≥ 0.7.22):** konek dengan NS `ns-xxxx` + pubkey dnstt
   (akun "tes"), lalu browsing — ini tes penentu (transport sudah
   terbukti di standalone v9.9, tapi belum di struktur panel merged).
3. **HP (HTTP Custom):** konek dengan NS `slow-xxxx` + pubkey HC.
4. **HP (Xray over SlowDNS):** VLESS/VMess/Trojan dengan link SlowDNS
   (§7.2) — browsing lewat NS `nsx-xxxx`.
5. **Instal baru (setup.sh penuh):** form 4 domain + auto-pointing akhir
   + NS Installer v1.3.2 (setelah diupdate terpisah) memberi makan stdin
   4 baris.
6. **Instal ulang (`setup.sh` tanpa `--fresh`):** kunci + akun + domain
   dipertahankan.

## 12. Pertanyaan terbuka

1. **Apakah kunci lama (dari dnstt lama) diterima sc-fast25?** Updater /
   installer membuktikannya saat service pertama start (`ss :5300` +
   `systemctl is-active`). Bila gagal, LAPORKAN — jangan diam-diam buat
   kunci baru (akun lama akan mati).
2. **Nomor versi changelog** — DIPUTUSKAN: v58.5 final (parent,
   2026-12-08). Nama zip, changelog, marker, dan pesan installer/updater
   semua v58.5; v58.3 (speedtest) dan v58.4 (1FTunnel) tetap sebagai entri
   historis di tree.
3. **Port WS alternatif (8080/8880/2082)** yang diklaim `addssh` lama —
   sengaja TIDAK dicantumkan di seksi Ports & Spec karena belum
   terverifikasi; bila terbukti ada, tambahkan.
4. **NS Installer** — kontrak §4 sudah didefinisikan; update aplikasinya
   tugas terpisah (bukan merge ini).
