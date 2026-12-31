#!/usr/bin/env python3
"""nsdns-keygen (panel v81) - buat material NSDNS FRESH di VPS sendiri.

Akar masalah v80 fresh: paket full/update tidak membawa material
NSDNS (server-material.json/server-noise.key) dan tidak ada keygen,
sehingga install-nsdns.sh berhenti sebelum memasang demux, sementara
rules-apply tetap memasang DNAT UDP 53 -> 127.0.0.1:5353 yang kosong
(blackhole: authoritative tidak menjawab sama sekali).

Skrip ini membuat material baru LANGSUNG di VPS saat instal/update
pertama yang belum punya material, formatnya persis format auth
NSDNS (lihat nsdns-own/auth): material JSON {root_pub, cert, seed}
hex, cert "NSA1" ver1 role subjectPub32 reserved10 rootSig64,
root menandatangani "ns-slowdns-certificate/v1." + cert[:42].
Noise static keypair X25519 (clamp seperti cmd/keygen Go) menjadi
pubkey akun. Hanya stdlib python3 (Ed25519/X25519 murni di bawah),
tidak ada secret yang dibawa paket zip: semua kunci lahir di VPS ini
dan hanya tinggal di VPS ini (0600).

PENTING soal kompatibilitas klien: root fresh berarti client-material
pasangannya juga fresh. APK NS Inject/Tunnel Pro yang sekarang
membawa client material root LAMA, jadi NSDNS HC dari APK sekarang
hanya cocok bila material server root-nya root lama (material lama
dipertahankan apa adanya oleh install-nsdns.sh; keygen ini hanya
jalan bila material memang belum ada). client-material.json +
root.key fresh disimpan 0600 di folder yang sama supaya pemilik bisa
memakai/membuat klien pasangan root fresh ini nanti; jangan dibagikan.

Pakai:
  nsdns-keygen.py --out-dir /opt/nsdns [--force]
  nsdns-keygen.py --out-dir /opt/nsdns --noise-only|--material-only
  nsdns-keygen.py --pubkey-from-noise /opt/nsdns/server-noise.key
  nsdns-keygen.py --verify-dir /opt/nsdns
Keluaran mesin: NSDNS_KEYGEN_OK=1 / NSDNS_PUBKEY= / NSDNS_ROOT_PUB=
(secret tidak pernah dicetak).
"""
import argparse
import hashlib
import json
import os
import secrets
import sys

# --- Ed25519 murni (RFC 8032) -------------------------------------------
_Q = 2 ** 255 - 19
_L = 2 ** 252 + 27742317777372353535851937790883648493
_D = (-121665 * pow(121666, _Q - 2, _Q)) % _Q
_I = pow(2, (_Q - 1) // 4, _Q)


def _xrecover(y):
    xx = (y * y - 1) * pow(_D * y * y + 1, _Q - 2, _Q)
    x = pow(xx, (_Q + 3) // 8, _Q)
    if (x * x - xx) % _Q != 0:
        x = (x * _I) % _Q
    if x % 2 != 0:
        x = _Q - x
    return x


_BY = (4 * pow(5, _Q - 2, _Q)) % _Q
_B = (_xrecover(_BY), _BY)


def _edwards(p, q):
    x1, y1 = p
    x2, y2 = q
    denom = pow(1 + _D * x1 * x2 * y1 * y2, _Q - 2, _Q)
    x3 = (x1 * y2 + x2 * y1) * denom % _Q
    denom = pow(1 - _D * x1 * x2 * y1 * y2, _Q - 2, _Q)
    y3 = (y1 * y2 + x1 * x2) * denom % _Q
    return x3, y3


def _scalarmult(p, e):
    if e == 0:
        return (0, 1)
    q = _scalarmult(p, e // 2)
    q = _edwards(q, q)
    if e & 1:
        q = _edwards(q, p)
    return q


def _encode_point(p):
    x, y = p
    bits = [(y >> i) & 1 for i in range(255)] + [x & 1]
    return bytes(sum(bits[i * 8 + j] << j for j in range(8))
                 for i in range(32))


def _decode_point(s):
    if len(s) != 32:
        raise ValueError("point length")
    y = int.from_bytes(s, "little") & ((1 << 255) - 1)
    sign = (s[31] >> 7) & 1
    x = _xrecover(y)
    if x & 1 != sign:
        x = _Q - x
    return (x, y)


def _clamp(h32):
    a = int.from_bytes(h32, "little")
    a &= (1 << 254) - 8
    a |= (1 << 254)
    return a


def ed25519_pubkey(seed):
    h = hashlib.sha512(seed).digest()
    return _encode_point(_scalarmult(_B, _clamp(h[:32])))


def ed25519_sign(seed, msg):
    h = hashlib.sha512(seed).digest()
    a = _clamp(h[:32])
    pub = _encode_point(_scalarmult(_B, a))
    r = int.from_bytes(hashlib.sha512(h[32:] + msg).digest(),
                       "little") % _L
    r_point = _encode_point(_scalarmult(_B, r))
    k = int.from_bytes(hashlib.sha512(r_point + pub + msg).digest(),
                       "little") % _L
    s = (r + k * a) % _L
    return r_point + s.to_bytes(32, "little")


def ed25519_verify(pub, msg, sig):
    if len(pub) != 32 or len(sig) != 64:
        return False
    try:
        r_point = _decode_point(sig[:32])
        a_point = _decode_point(pub)
    except Exception:
        return False
    s = int.from_bytes(sig[32:], "little")
    if s >= _L:
        return False
    k = int.from_bytes(hashlib.sha512(sig[:32] + pub + msg).digest(),
                       "little") % _L
    return _scalarmult(_B, s) == _edwards(r_point, _scalarmult(a_point, k))


# --- X25519 murni (RFC 7748) --------------------------------------------
def x25519(priv, u=9):
    p = 2 ** 255 - 19
    k = bytearray(priv)
    k[0] &= 248
    k[31] &= 127
    k[31] |= 64
    n = int.from_bytes(k, "little")
    x1, x2, z2, x3, z3, swap = u, 1, 0, u, 1, 0
    a24 = 121665
    for t in range(254, -1, -1):
        bit = (n >> t) & 1
        swap ^= bit
        if swap:
            x2, x3 = x3, x2
            z2, z3 = z3, z2
        swap = bit
        a = (x2 + z2) % p
        aa = a * a % p
        b = (x2 - z2) % p
        bb = b * b % p
        e = (aa - bb) % p
        c = (x3 + z3) % p
        d = (x3 - z3) % p
        da = d * a % p
        cb = c * b % p
        x3 = (da + cb) ** 2 % p
        z3 = x1 * ((da - cb) ** 2 % p) % p
        x2 = aa * bb % p
        z2 = e * (aa + a24 * e) % p
    if swap:
        x2, x3 = x3, x2
        z2, z3 = z3, z2
    return (x2 * pow(z2, p - 2, p) % p).to_bytes(32, "little")


# --- Material NSDNS ------------------------------------------------------
CERT_DOMAIN = b"ns-slowdns-certificate/v1."
ROLE_CLIENT = 1
ROLE_SERVER = 2


def issue_material(root_seed, root_pub, role):
    seed = secrets.token_bytes(32)
    subject = ed25519_pubkey(seed)
    cert = bytearray(106)
    cert[0:4] = b"NSA1"
    cert[4] = 1
    cert[5] = role
    cert[6:38] = subject
    # cert[38:42] reserved nol, sama seperti auth.IssueCertificate.
    sig = ed25519_sign(root_seed, CERT_DOMAIN + bytes(cert[:42]))
    cert[42:106] = sig
    return {"root_pub": root_pub.hex(), "cert": bytes(cert).hex(),
            "seed": seed.hex()}


def verify_material(mat, want_role):
    try:
        root_pub = bytes.fromhex(mat["root_pub"])
        cert = bytes.fromhex(mat["cert"])
        seed = bytes.fromhex(mat["seed"])
    except Exception:
        return False
    if len(root_pub) != 32 or len(cert) != 106 or len(seed) != 32:
        return False
    if cert[0:4] != b"NSA1" or cert[4] != 1 or cert[5] != want_role:
        return False
    if not ed25519_verify(root_pub, CERT_DOMAIN + cert[:42], cert[42:106]):
        return False
    return ed25519_pubkey(seed) == cert[6:38]


def write_file(path, data, mode):
    tmp = path + ".tmp.%d" % os.getpid()
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
    try:
        os.write(fd, data)
        os.fsync(fd)
    finally:
        os.close(fd)
    os.chmod(tmp, mode)
    os.rename(tmp, path)


def main():
    ap = argparse.ArgumentParser(description="keygen material NSDNS fresh")
    ap.add_argument("--out-dir", default="")
    ap.add_argument("--force", action="store_true",
                    help="timpa material/noise yang sudah ada (hati-hati)")
    ap.add_argument("--noise-only", action="store_true")
    ap.add_argument("--material-only", action="store_true")
    ap.add_argument("--pubkey-from-noise", default="")
    ap.add_argument("--verify-dir", default="")
    args = ap.parse_args()

    if args.pubkey_from_noise:
        with open(args.pubkey_from_noise, "r", encoding="ascii") as fh:
            priv = bytes.fromhex(fh.read().strip())
        if len(priv) != 32:
            print("Error: server-noise.key bukan 32 byte hex", file=sys.stderr)
            return 1
        print(x25519(priv).hex())
        return 0

    if args.verify_dir:
        ok = True
        root_pub = ""
        for name, role in (("server-material.json", ROLE_SERVER),
                           ("client-material.json", ROLE_CLIENT)):
            path = os.path.join(args.verify_dir, name)
            if not os.path.exists(path):
                if name.startswith("server"):
                    ok = False
                continue
            with open(path, "r", encoding="ascii") as fh:
                mat = json.load(fh)
            if not verify_material(mat, role):
                ok = False
            elif name.startswith("server"):
                root_pub = mat["root_pub"]
        noise = os.path.join(args.verify_dir, "server-noise.key")
        pub_file = os.path.join(args.verify_dir, "server-pubkey.txt")
        pub = ""
        if os.path.exists(noise):
            with open(noise, "r", encoding="ascii") as fh:
                priv = bytes.fromhex(fh.read().strip())
            pub = x25519(priv).hex() if len(priv) == 32 else ""
            if not pub:
                ok = False
            if os.path.exists(pub_file):
                with open(pub_file, "r", encoding="ascii") as fh:
                    if fh.read().strip().lower() != pub:
                        ok = False
        else:
            ok = False
        print("NSDNS_KEYGEN_VERIFY=%d" % (1 if ok else 0))
        if root_pub:
            print("NSDNS_ROOT_PUB=%s" % root_pub)
        if pub:
            print("NSDNS_PUBKEY=%s" % pub)
        return 0 if ok else 1

    if not args.out_dir:
        print("Error: --out-dir wajib", file=sys.stderr)
        return 1
    out = args.out_dir
    os.makedirs(out, exist_ok=True)
    try:
        os.chmod(out, 0o700)
    except OSError:
        pass

    want_material = not args.noise_only
    want_noise = not args.material_only
    targets = []
    if want_material:
        targets += ["server-material.json", "client-material.json",
                    "root.key"]
    if want_noise:
        targets += ["server-noise.key", "server-pubkey.txt"]
    if not args.force:
        for name in targets:
            if os.path.exists(os.path.join(out, name)):
                print("Error: %s sudah ada; keygen menolak menimpa "
                      "material lama (pakai --force hanya bila memang "
                      "mau ganti root/pubkey)" % os.path.join(out, name),
                      file=sys.stderr)
                return 1

    root_pub_hex = ""
    if want_material:
        root_seed = secrets.token_bytes(32)
        root_pub = ed25519_pubkey(root_seed)
        root_pub_hex = root_pub.hex()
        server = issue_material(root_seed, root_pub, ROLE_SERVER)
        client = issue_material(root_seed, root_pub, ROLE_CLIENT)
        if not (verify_material(server, ROLE_SERVER)
                and verify_material(client, ROLE_CLIENT)):
            print("Error: verifikasi material fresh gagal", file=sys.stderr)
            return 1
        write_file(os.path.join(out, "server-material.json"),
                   (json.dumps(server, indent=2) + "\n").encode(), 0o600)
        write_file(os.path.join(out, "client-material.json"),
                   (json.dumps(client, indent=2) + "\n").encode(), 0o600)
        write_file(os.path.join(out, "root.key"),
                   (root_seed.hex() + "\n").encode(), 0o600)

    pub_hex = ""
    if want_noise:
        priv = bytearray(secrets.token_bytes(32))
        priv[0] &= 248
        priv[31] &= 127
        priv[31] |= 64
        pub_hex = x25519(bytes(priv)).hex()
        write_file(os.path.join(out, "server-noise.key"),
                   (bytes(priv).hex() + "\n").encode(), 0o600)
        write_file(os.path.join(out, "server-pubkey.txt"),
                   (pub_hex + "\n").encode(), 0o644)

    print("NSDNS_KEYGEN_OK=1")
    if root_pub_hex:
        print("NSDNS_ROOT_PUB=%s" % root_pub_hex)
    if pub_hex:
        print("NSDNS_PUBKEY=%s" % pub_hex)
    return 0


if __name__ == "__main__":
    sys.exit(main())
