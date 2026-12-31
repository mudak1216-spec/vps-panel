# VPS Panel v82

Script panel VPS: SSH, Xray (VMess/VLESS/Trojan/Shadowsocks), Hysteria, SlowDNS, web portal.

## Install

Jalankan sebagai root di VPS Ubuntu/Debian:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/mudak1216-spec/vps-panel/main/install.sh)
```

Saat install muncul pilihan domain:
1. Domain utama saja (tanpa NS, SlowDNS dilewati)
2. Domain utama + NS SlowDNS manual
3. Domain utama + NS otomatis dari domain

## Izin IP

IP VPS harus terdaftar di file `izin-ip.txt` repo ini (satu IP per baris) sebelum install, kalau tidak installer menolak.

## Keamanan

Fail2ban, sshd diperkeras, config tidak world-readable, portal diperbaiki. Lihat laporan perbaikan v82.
