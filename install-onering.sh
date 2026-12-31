#!/usr/bin/env bash
# NS TUNNELING VIP - Pasang SSH WS Bridge (Enhanced + OneRing) di VPS yang sudah berjalan.
# Bridge mendengarkan 127.0.0.1:10016 dan meneruskan ke Dropbear (109),
# fallback OpenSSH (22). Nginx diarahkan ke bridge ini untuk jalur SSH WS.
# Jalankan sebagai root:  bash install-onering.sh
set -u
[[ "${EUID}" -eq 0 ]] || { echo "Jalankan sebagai root."; exit 1; }

echo "==> Memasang bridge OneRing"
cat > /usr/local/bin/ns-onering-bridge <<'PYBRIDGE'
#!/usr/bin/env python3
# NS TUNNELING VIP - SSH WebSocket Bridge (Enhanced + OneRing)
# Bridge toleran payload: menerima request HTTP biasa lebih dulu (menjawab
# 200 OK keep-alive), upgrade WebSocket dengan atau tanpa Sec-WebSocket-Key,
# membuang header payload sesudah 101, mode frame WS asli, dan passthrough
# SSH mentah. Backend: Dropbear (109), fallback OpenSSH (22).
#!/usr/bin/env python3
import asyncio
import base64
import hashlib
import struct

import os
WS_PORT = int(os.environ.get("NS_ONERING_PORT", "10016"))
SSH_HOST = "127.0.0.1"
SSH_PORT = int(os.environ.get("NS_ONERING_SSH_PORT", "109"))
FALLBACK_SSH_PORT = int(os.environ.get("NS_ONERING_FALLBACK_PORT", "22"))
GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

HTTP_METHODS = (
    b"GET ", b"POST ", b"HEAD ", b"PUT ", b"DELETE ", b"OPTIONS ",
    b"PATCH ", b"CONNECT ", b"BMOVE ", b"MOVE ", b"PROPFIND ",
    b"MKCOL ", b"COPY ", b"LOCK ", b"UNLOCK ", b"GET-RAY ", b"UPDATE "
)

async def read_ws_frame(reader: asyncio.StreamReader):
    header = await reader.readexactly(2)
    b1, b2 = header[0], header[1]
    opcode = b1 & 0x0F
    masked = (b2 & 0x80) != 0
    length = b2 & 0x7F
    if length == 126:
        length = struct.unpack("!H", await reader.readexactly(2))[0]
    elif length == 127:
        length = struct.unpack("!Q", await reader.readexactly(8))[0]
    mask_key = await reader.readexactly(4) if masked else b""
    payload = await reader.readexactly(length) if length > 0 else b""
    if masked and payload:
        payload = bytes(b ^ mask_key[i % 4] for i, b in enumerate(payload))
    return opcode, payload

def build_ws_frame(data: bytes, opcode: int = 0x02) -> bytes:
    header = bytearray([0x80 | opcode])
    n = len(data)
    if n < 126:
        header.append(n)
    elif n < 65536:
        header.append(126)
        header.extend(struct.pack("!H", n))
    else:
        header.append(127)
        header.extend(struct.pack("!Q", n))
    return bytes(header) + data

async def pipe_raw(reader: asyncio.StreamReader, writer: asyncio.StreamWriter):
    try:
        while True:
            data = await reader.read(16384)
            if not data:
                break
            writer.write(data)
            await writer.drain()
    except Exception:
        pass
    finally:
        try:
            writer.close()
        except Exception:
            pass

async def pipe_ws_to_ssh(ws_reader: asyncio.StreamReader, ssh_writer: asyncio.StreamWriter, ws_writer: asyncio.StreamWriter):
    ssh_started = False
    http_buf = bytearray()
    try:
        while True:
            opcode, payload = await read_ws_frame(ws_reader)
            if opcode == 0x08:
                break
            elif opcode == 0x09:
                ws_writer.write(build_ws_frame(payload, opcode=0x0A))
                await ws_writer.drain()
            elif opcode in (0x00, 0x01, 0x02) and payload:
                if not ssh_started:
                    if http_buf:
                        http_buf.extend(payload)
                        idx = http_buf.find(b"\r\n\r\n")
                        if idx != -1:
                            rem = bytes(http_buf[idx + 4:])
                            http_buf.clear()
                            if rem:
                                ssh_started = True
                                ssh_writer.write(rem)
                                await ssh_writer.drain()
                        elif len(http_buf) > 32768:
                            break
                        continue
                    elif any(payload.startswith(m) for m in HTTP_METHODS):
                        idx = payload.find(b"\r\n\r\n")
                        if idx != -1:
                            rem = payload[idx + 4:]
                            if rem:
                                ssh_started = True
                                ssh_writer.write(rem)
                                await ssh_writer.drain()
                        else:
                            http_buf.extend(payload)
                        continue
                    else:
                        ssh_started = True
                ssh_writer.write(payload)
                await ssh_writer.drain()
    except Exception:
        pass
    finally:
        try:
            ssh_writer.close()
        except Exception:
            pass

async def pipe_ssh_to_ws(ssh_reader: asyncio.StreamReader, ws_writer: asyncio.StreamWriter):
    try:
        while True:
            data = await ssh_reader.read(16384)
            if not data:
                break
            ws_writer.write(build_ws_frame(data, opcode=0x02))
            await ws_writer.drain()
    except Exception:
        pass
    finally:
        try:
            ws_writer.close()
        except Exception:
            pass

async def open_ssh_backend():
    try:
        return await asyncio.open_connection(SSH_HOST, SSH_PORT)
    except Exception:
        return await asyncio.open_connection(SSH_HOST, FALLBACK_SSH_PORT)

def parse_http_headers(raw_block: bytes) -> dict:
    lines = raw_block.decode("latin1", errors="ignore").split("\r\n")
    headers = {}
    for line in lines[1:]:
        if ":" in line:
            k, v = line.split(":", 1)
            headers[k.strip().lower()] = v.strip()
    return headers

async def handle_client(client_reader: asyncio.StreamReader, client_writer: asyncio.StreamWriter):
    ssh_writer = None
    try:
        first_chunk = await asyncio.wait_for(client_reader.read(4096), timeout=15)
        if not first_chunk:
            return

        if first_chunk.startswith(b"SSH-"):
            ssh_reader, ssh_writer = await open_ssh_backend()
            ssh_writer.write(first_chunk)
            await ssh_writer.drain()
            await asyncio.gather(
                pipe_raw(client_reader, ssh_writer),
                pipe_raw(ssh_reader, client_writer),
                return_exceptions=True,
            )
            return

        buf = bytearray(first_chunk)
        while b"\r\n\r\n" not in buf and len(buf) < 32768:
            more = await asyncio.wait_for(client_reader.read(4096), timeout=15)
            if not more:
                break
            buf.extend(more)

        idx = buf.find(b"\r\n\r\n")
        if idx == -1:
            return

        raw_headers = bytes(buf[:idx + 4])
        remainder = bytes(buf[idx + 4:])
        headers = parse_http_headers(raw_headers)

        while "upgrade" not in headers.get("connection", "").lower() and headers.get("upgrade", "").lower() != "websocket":
            client_writer.write(b"HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: keep-alive\r\n\r\n")
            await client_writer.drain()
            buf = bytearray(remainder)
            while b"\r\n\r\n" not in buf and len(buf) < 32768:
                more = await asyncio.wait_for(client_reader.read(4096), timeout=15)
                if not more:
                    break
                buf.extend(more)
            idx = buf.find(b"\r\n\r\n")
            if idx == -1:
                return
            raw_headers = bytes(buf[:idx + 4])
            remainder = bytes(buf[idx + 4:])
            headers = parse_http_headers(raw_headers)

        ssh_reader, ssh_writer = await open_ssh_backend()
        ws_key = headers.get("sec-websocket-key")

        if ws_key:
            accept = base64.b64encode(hashlib.sha1((ws_key + GUID).encode()).digest()).decode()
            resp = (
                "HTTP/1.1 101 Switching Protocols\r\n"
                "Upgrade: websocket\r\n"
                "Connection: Upgrade\r\n"
                f"Sec-WebSocket-Accept: {accept}\r\n\r\n"
            ).encode()
        else:
            resp = (
                "HTTP/1.1 101 Switching Protocols\r\n"
                "Upgrade: websocket\r\n"
                "Connection: Upgrade\r\n\r\n"
            ).encode()

        client_writer.write(resp)
        await client_writer.drain()

        first_bytes = remainder if remainder else await asyncio.wait_for(client_reader.read(4096), timeout=15)
        if not first_bytes:
            return

        while any(first_bytes.startswith(m) for m in HTTP_METHODS):
            sbuf = bytearray(first_bytes)
            while b"\r\n\r\n" not in sbuf and len(sbuf) < 32768:
                more = await asyncio.wait_for(client_reader.read(4096), timeout=10)
                if not more:
                    break
                sbuf.extend(more)
            sidx = sbuf.find(b"\r\n\r\n")
            first_bytes = bytes(sbuf[sidx + 4:]) if sidx != -1 else b""
            if not first_bytes:
                first_bytes = await asyncio.wait_for(client_reader.read(4096), timeout=15)
                if not first_bytes:
                    return

        if first_bytes.startswith(b"SSH-"):
            ssh_writer.write(first_bytes)
            await ssh_writer.drain()
            await asyncio.gather(
                pipe_raw(client_reader, ssh_writer),
                pipe_raw(ssh_reader, client_writer),
                return_exceptions=True,
            )
        else:
            new_reader = asyncio.StreamReader()
            new_reader.feed_data(first_bytes)
            async def feed_rest():
                try:
                    while True:
                        chunk = await client_reader.read(16384)
                        if not chunk:
                            new_reader.feed_eof()
                            break
                        new_reader.feed_data(chunk)
                except Exception:
                    new_reader.feed_eof()
            feeder = asyncio.create_task(feed_rest())
            await asyncio.gather(
                pipe_ws_to_ssh(new_reader, ssh_writer, client_writer),
                pipe_ssh_to_ws(ssh_reader, client_writer),
                return_exceptions=True,
            )
            feeder.cancel()
    except Exception:
        pass
    finally:
        for w in (client_writer, ssh_writer):
            if w is not None:
                try:
                    w.close()
                except Exception:
                    pass

async def main():
    server = await asyncio.start_server(handle_client, "127.0.0.1", WS_PORT)
    async with server:
        await server.serve_forever()

if __name__ == "__main__":
    asyncio.run(main())
PYBRIDGE
chmod +x /usr/local/bin/ns-onering-bridge

cat > /etc/systemd/system/ns-onering.service <<'UNITEOF'
[Unit]
Description=NS TUNNELING SSH WebSocket Bridge (Enhanced + OneRing)
After=network.target ssh.service dropbear.service

[Service]
Type=simple
ExecStart=/usr/bin/python3 /usr/local/bin/ns-onering-bridge
Restart=always
RestartSec=2
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
UNITEOF

systemctl daemon-reload
systemctl enable ns-onering >/dev/null 2>&1 || true
systemctl restart ns-onering

echo "==> Mengarahkan nginx (SSH WS) ke bridge OneRing :10016"
NGX_CONF="/etc/nginx/conf.d/xray.conf"
if [[ -f "$NGX_CONF" ]]; then
    cp -a "$NGX_CONF" "$NGX_CONF.bak-onering"
    sed -i 's@proxy_pass http://127.0.0.1:10015;@proxy_pass http://127.0.0.1:10016;@' "$NGX_CONF"
    if nginx -t >/dev/null 2>&1; then
        systemctl reload nginx || systemctl restart nginx || true
        echo "    nginx OK (cadangan: $NGX_CONF.bak-onering)"
    else
        echo "!! Konfigurasi nginx tidak valid, memulihkan cadangan."
        cp -a "$NGX_CONF.bak-onering" "$NGX_CONF"
    fi
else
    echo "!! $NGX_CONF tidak ditemukan, lewati langkah nginx."
fi

if systemctl is-active --quiet ns-onering; then
    echo "==> SELESAI: Bridge Enhanced + OneRing aktif (127.0.0.1:10016 -> Dropbear 109 / SSH 22)."
else
    echo "!! Bridge tidak aktif, cek: systemctl status ns-onering"
    exit 1
fi
