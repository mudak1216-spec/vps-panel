#!/usr/bin/env python3
# Multiplexer SlowDNS untuk paket NS TUNNELING VIP.
# Diadaptasi dari multiplexer.py standalone (SlowDNS HC):
#   SSH_TARGET  -> Dropbear 127.0.0.1:109 (bukan :22)
#   XRAY_TARGET -> nginx 127.0.0.1:1010 (bukan :80; nginx ini melayani
#                  lokasi WebSocket Xray dan portal web)
# Dipasang oleh ns-slowdns-setup ke /etc/slowdns/multiplexer.py dan
# dijalankan service slowdns-mux. Upstream dnstt-server DAN
# nsdns-server adalah mux ini (127.0.0.1:10053), jadi satu
# terowongan SlowDNS/NSDNS membawa SSH dan Xray.
import asyncio
import socket
import sys

SSH_TARGET = ("127.0.0.1", 109)
XRAY_TARGET = ("127.0.0.1", 1010)
LISTEN_HOST = "127.0.0.1"
LISTEN_PORT = 10053

def tune_sock(writer):
    # v70 anti-bufferbloat: buffer kernel + asyncio kecil supaya
    # antrean bulk tidak bersembunyi di socket antara Dropbear/Xray
    # <-> mux <-> NSDNS (dulu read 32KB + drain 64KB per arah, di
    # luar budget pacer NSDNS). TCP_NODELAY: paket interaktif kecil
    # tidak menunggu Nagle.
    # v73: ukuran ini SENGAJA dipertahankan. Uji loopback 512KB echo:
    # SO_*BUF 4KB + asyncio 8KB runtuh ke ~42KB/s (window kecil x
    # delayed-ACK), 16KB ~1,1MB/s, sedangkan nilai v70 ini ~28MB/s.
    # Mengecilkan buffer mux demi pacer akan mencekik SlowDNS standar.
    try:
        writer.transport.set_write_buffer_limits(high=16384, low=4096)
    except Exception:
        pass
    try:
        sock = writer.get_extra_info("socket")
        if sock is not None:
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 32768)
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, 32768)
    except Exception:
        pass

async def pipe(reader, writer):
    # v73: EOF satu arah = half-close (write_eof), BUKAN close penuh.
    # Dulu pipe yang EOF menutup writer sepenuhnya sehingga arah
    # sebaliknya terpotong di tengah (respons terpotong -> stream
    # dianggap mati -> reconnect). Penutupan penuh dilakukan
    # handle_client setelah kedua arah selesai / masa tenggang habis.
    try:
        while True:
            data = await reader.read(8192)
            if not data:
                break
            writer.write(data)
            await writer.drain()
    except Exception:
        pass
    finally:
        try:
            if writer.can_write_eof():
                writer.write_eof()
        except Exception:
            pass

async def handle_client(client_reader, client_writer):
    target_host, target_port = SSH_TARGET
    initial_data = b""
    is_http = False
    try:
        initial_data = await asyncio.wait_for(client_reader.read(4096), timeout=0.25)
    except Exception:
        pass

    if initial_data:
        # Check if HTTP request (Xray WebSocket handshake)
        if any(initial_data.startswith(m) for m in (b"GET ", b"POST ", b"HEAD ", b"HTTP/", b"PRI *")):
            target_host, target_port = XRAY_TARGET
            is_http = True
            print(f"[Mux] Forwarding HTTP/WS ({len(initial_data)} bytes) to Xray/Nginx", flush=True)
        else:
            target_host, target_port = SSH_TARGET
            print(f"[Mux] Forwarding Non-HTTP ({len(initial_data)} bytes) to SSH", flush=True)

    server_writer = None
    try:
        server_reader, server_writer = await asyncio.open_connection(target_host, target_port)
        tune_sock(client_writer)
        tune_sock(server_writer)
        if is_http:
            # nginx :1010 memakai PROXY protocol (listen ... proxy_protocol),
            # jadi awali koneksi dengan header PROXY v1. Tanpa ini nginx
            # menolak handshake sebagai "broken header ... while reading
            # PROXY protocol" dan menutup koneksi (VLess/VMess/Trojan/SS
            # lewat SlowDNS tidak pernah sampai ke Xray; SSH tidak kena
            # karena Dropbear tidak memakai PROXY protocol). IP sumber diisi
            # 127.0.0.1 karena IP asli klien ada di dalam terowongan DNSTT
            # dan tidak terlihat di sini.
            try:
                local_port = server_writer.get_extra_info("sockname")[1]
            except Exception:
                local_port = 0
            proxy_hdr = "PROXY TCP4 127.0.0.1 127.0.0.1 {} {}\r\n".format(local_port, target_port).encode("ascii")
            server_writer.write(proxy_hdr)
            await server_writer.drain()
        if initial_data:
            server_writer.write(initial_data)
            await server_writer.drain()

        # v73: task pipe dipegang referensinya dan di-await di sini.
        # Dulu create_task tanpa referensi: task bisa di-GC di tengah
        # jalan (peringatan resmi asyncio) dan stream putus sendiri.
        # Satu arah selesai -> beri arah lain masa tenggang 5 detik
        # (half-close), lalu tutup keduanya supaya tidak bocor.
        tasks = {
            asyncio.create_task(pipe(client_reader, server_writer)),
            asyncio.create_task(pipe(server_reader, client_writer)),
        }
        done, pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
        if pending:
            done2, pending = await asyncio.wait(pending, timeout=5)
            for task in pending:
                task.cancel()
            if pending:
                await asyncio.gather(*pending, return_exceptions=True)
    except Exception as e:
        print(f"[Mux] Connection failed: {e}", flush=True)
    finally:
        for writer in (server_writer, client_writer):
            if writer is None:
                continue
            try:
                writer.close()
                await writer.wait_closed()
            except Exception:
                pass

async def main():
    # backlog besar: reconnect beruntun tidak ditolak antrean accept.
    server = await asyncio.start_server(handle_client, LISTEN_HOST, LISTEN_PORT, backlog=512)
    async with server:
        await server.serve_forever()

if __name__ == "__main__":
    asyncio.run(main())
