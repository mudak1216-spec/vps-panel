# Full Script Panel VPS v81 — NS Tunneling

Paket FULL SCRIPT (instal baru + update). Isi: setup lengkap,
panel/menu, SSH/Xray, SlowDNS standar (dnstt), NSDNS gaya HC root
sendiri, demux UDP 53 v81 (satu DNAT anti pinning conntrack, dipasang
tanpa syarat terpisah dari NSDNS), apex NOERROR, keygen material
NSDNS fresh di VPS, OneRing generator, web portal, auto-pointing
Cloudflare lewat NS Installer. Tanpa secret di zip: material NSDNS
dibuat di VPS saat instal pertama atau dipertahankan bila sudah ada.

## Instal baru (VPS kosong)
Jalankan sebagai root dari hasil ekstrak zip ini: `bash vip/setup.sh`.
Cek nama file hasil upload dengan `ls` dan beri tanda kutip bila nama
berubah huruf/spasi. Sesudah selesai buat akun dari menu panel atau
NS Installer.

## Update VPS yang sudah jalan (p9kp/9gu1)
Cukup update saja, akun & konfigurasi aman, tidak instal ulang:
`bash vip/update-v81.sh` (atau NS Installer v1.3.25 paket bawaan v81,
field NAT kosong untuk VPS IP publik).
Keluaran wajib: `SLOWDNS_RULES_OK=1`, `SLOWDNS_PROBE_OK=1`,
`NSDNS_PROBE_OK=1`, `SLOWDNS_DEMUX_OK=1`, `[SUKSES] Update v81 selesai.`

## Port NAT vs publik
- VPS IP publik (p9kp/9gu1 DigitalOcean): field NAT kosong, port
  80/443, SlowDNS UDP 53 jalan.
- VPS NAT indo: SlowDNS UDP 53 publik tidak diteruskan provider;
  update ini tidak membuat SlowDNS bisa di NAT dan NAT indo tidak
  disentuh untuk SlowDNS.

## Catatan material fresh
Bila VPS belum punya material NSDNS, keygen membuat root fresh di
VPS itu. Keluaran `NSDNS_MATERIAL_FRESH=`/`NSDNS_AUTH_COMPAT=`
melaporkan apa adanya; APK sekarang membawa client material root
lama, jadi auth HC NSDNS root fresh tidak cocok dengan APK sekarang
sampai client material pasangan dipakai atau material lama disalin
dari VPS lama.
