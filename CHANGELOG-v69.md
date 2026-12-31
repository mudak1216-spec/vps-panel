# Panel v69 — NSDNS anti-bufferbloat

- Server NSDNS: KCP window clamp asimetris (kirim 128, terima 256), NoDelay(1,20,4,1), ACK server dibatch.
- Antre downstream server 512 paket/512KB -> 128/128KB, long-poll 50->25ms.
- Smux buffer diperkecil agar channel-open tidak antre di belakang data.
- Termasuk semua perbaikan v62-v68. Material/kunci tidak berubah.
