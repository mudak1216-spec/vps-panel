#!/usr/bin/env python3
"""Small, dependency-free authenticated account portal for NS TUNNELING VIP."""
import datetime
import hashlib
import hmac
import html
import ipaddress
import json
import os
import re
import secrets
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

CONFIG_PATH = os.environ.get("NS_PORTAL_CONFIG", "/etc/ns-tunneling/portal.json")
HOST = os.environ.get("NS_PORTAL_HOST", "127.0.0.1")
PORT = int(os.environ.get("NS_PORTAL_PORT", "8188"))
SESSION_SECONDS = 1800
REMEMBER_SECONDS = 30 * 24 * 3600
REMEMBER_PATH = os.environ.get("NS_PORTAL_REMEMBER", os.path.join(os.path.dirname(CONFIG_PATH), "portal-remember.json"))
MEMBERS_PATH = os.environ.get("NS_PORTAL_MEMBERS", os.path.join(os.path.dirname(CONFIG_PATH), "portal-members.json"))
OWNERS_PATH = os.environ.get("NS_PORTAL_OWNERS", os.path.join(os.path.dirname(CONFIG_PATH), "portal-owners.json"))
MEMBER_LIMITS_PATH = os.environ.get("NS_PORTAL_MEMBER_LIMITS", os.path.join(os.path.dirname(CONFIG_PATH), "portal-member-limits.json"))
MEMBER_MAX_IP = 2
MEMBER_MAX_ACCOUNTS = 3
MEMBER_MAX_QUOTA_GB = 1000
MEMBER_MAX_DAYS = 30
# Batas atas admin (v58): tanpa ini, angka raksasa lolos ke helper bash dan
# meluber di aritmetika (kuota GB * 1024^3 membungkus jadi negatif).
ADMIN_MAX_IP = 1000
ADMIN_MAX_QUOTA_GB = 100000
# Tier VIP (v56): batas lebih longgar dari member biasa.
VIP_MAX_IP = 5
VIP_MAX_ACCOUNTS = 10
VIP_MAX_QUOTA_GB = 5000
VIP_MAX_DAYS = 90
MEMBER_MAX_TRIAL_MINUTES = 60
ALL_PROTOCOLS = ("ssh", "slowdns", "vless", "vmess", "trojan", "ss", "hysteria")
ACTIVITY_PATH = os.environ.get("NS_PORTAL_ACTIVITY", os.path.join(os.path.dirname(CONFIG_PATH), "portal-activity.json"))
ACTIVITY_KEEP = 100
# Status portal web (v57): file penanda mode perawatan (portal dinonaktifkan).
MAINTENANCE_PATH = os.environ.get("NS_PORTAL_MAINTENANCE", os.path.join(os.path.dirname(CONFIG_PATH), "portal-maintenance.json"))
DEVICE_COOKIE = "NSPORTALDEVICE"
DEVICE_MAX_AGE = 365 * 24 * 3600
TRIAL_MIN_MINUTES = 1
TRIAL_MAX_MINUTES = 1440
MEMBER_ITERATIONS = 310000
LOGIN_WINDOW_SECONDS = 900
MAX_LOGIN_ATTEMPTS = 5
MAX_BODY = 8192
USERNAME_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_-]{0,31}$")
PASSWORD_RE = re.compile(r"^[A-Za-z0-9!@#$%^&*._+\-]{12,64}$")
ACCOUNT_PASSWORD_RE = re.compile(r"^[A-Za-z0-9!@#$%^&*._+\-]{8,64}$")
ALLOWED_PASSWORD_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%_-"

sessions = {}
login_failures = {}
state_lock = threading.RLock()


def load_config():
    with open(CONFIG_PATH, "r", encoding="utf-8") as handle:
        data = json.load(handle)
    required = ("salt", "password_hash", "iterations", "session_secret")
    if any(key not in data for key in required):
        raise RuntimeError("Portal authentication configuration is incomplete")
    data.setdefault("username", "admin")
    return data


def load_remember():
    try:
        with open(REMEMBER_PATH, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def _atomic_write_json(path, data):
    """Tulis JSON atomik (tmp + os.replace): bila proses mati di tengah
    tulis, file lama tetap utuh. Tanpa ini JSON terpotong membuat load_*
    mengembalikan {} dan semua member/remember/owners hilang."""
    tmp = None
    try:
        fd, tmp = tempfile.mkstemp(prefix=".portal-", dir=os.path.dirname(path) or ".")
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(data, handle)
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except OSError:
        if tmp:
            try:
                os.unlink(tmp)
            except OSError:
                pass
        raise


def save_remember(data):
    # Tulis di bawah kunci tulis: dua thread yang menulis file yang sama
    # bersamaan bisa menyilang (torn JSON) dan load berikutnya kehilangan
    # semua entri. RLock dipakai karena pemanggil login/logout sudah
    # memegang kunci yang sama.
    with state_lock:
        try:
            _atomic_write_json(REMEMBER_PATH, data)
        except OSError:
            pass


def load_members():
    try:
        with open(MEMBERS_PATH, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def save_members(data):
    with state_lock:
        try:
            _atomic_write_json(MEMBERS_PATH, data)
        except OSError:
            pass


def load_owners():
    try:
        with open(OWNERS_PATH, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def save_owners(data):
    with state_lock:
        try:
            _atomic_write_json(OWNERS_PATH, data)
        except OSError:
            pass


def load_member_limits():
    try:
        with open(MEMBER_LIMITS_PATH, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return {"records": []}
    if not isinstance(data, dict) or not isinstance(data.get("records"), list):
        return {"records": []}
    return data


def save_member_limits(data):
    with state_lock:
        try:
            _atomic_write_json(MEMBER_LIMITS_PATH, data)
        except OSError:
            pass


def load_activity():
    try:
        with open(ACTIVITY_PATH, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return []
    return data if isinstance(data, list) else []


def portal_disabled():
    """Mode perawatan portal web (v57): True bila admin menonaktifkan web.
    File tidak ada = portal aktif (normal)."""
    try:
        with open(MAINTENANCE_PATH, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return False
    return bool(isinstance(data, dict) and data.get("disabled"))


def set_portal_disabled(disabled):
    """Simpan status portal web (v57)."""
    with state_lock:
        try:
            _atomic_write_json(MAINTENANCE_PATH, {"disabled": bool(disabled), "ts": int(time.time())})
            return True
        except OSError:
            return False


def save_activity(entries):
    with state_lock:
        try:
            _atomic_write_json(ACTIVITY_PATH, entries[-ACTIVITY_KEEP:])
        except OSError:
            pass


def log_activity(actor, action, proto="", user="", detail=""):
    """Log aktivitas (v55): siapa, apa, akun mana. Disimpan 100 entri terakhir."""
    entries = load_activity()
    entries.append({"ts": int(time.time()), "actor": actor, "action": action,
                    "proto": proto, "user": user, "detail": detail})
    save_activity(entries)


def member_creation_allowed(ip, device, max_accounts=MEMBER_MAX_ACCOUNTS):
    """Batas member v50: maks N akun per IP atau per perangkat (yang masih aktif).
    Mengembalikan (boleh, jumlah_saat_ini). Catatan akun yang sudah tidak ada
    (kedaluwarsa/dihapus) dibersihkan sehingga slotnya kembali bebas."""
    data = load_member_limits()
    accounts = fetch_accounts()
    alive = {(a["protocol"], a["username"]) for a in accounts}
    records = [r for r in data.get("records", []) if (r.get("proto"), r.get("user")) in alive]
    count = 0
    for r in records:
        if r.get("ip") == ip or r.get("device") == device:
            count += 1
    if len(records) != len(data.get("records", [])):
        data["records"] = records
        save_member_limits(data)
    return count < max_accounts, count


def member_record_creation(ip, device, member, proto, user):
    data = load_member_limits()
    data.setdefault("records", []).append({
        "ip": ip, "device": device, "member": member,
        "proto": proto, "user": user, "ts": int(time.time()),
    })
    save_member_limits(data)


def tier_defaults(tier):
    """Batas bawaan per tingkat member (v56)."""
    if tier == "vip":
        return {"ip": VIP_MAX_IP, "quota_gb": VIP_MAX_QUOTA_GB,
                "days": VIP_MAX_DAYS, "max_accounts": VIP_MAX_ACCOUNTS}
    return {"ip": MEMBER_MAX_IP, "quota_gb": MEMBER_MAX_QUOTA_GB,
            "days": MEMBER_MAX_DAYS, "max_accounts": MEMBER_MAX_ACCOUNTS}


def member_effective_limits(username):
    """Batas efektif seorang member (v56): batas khusus per member (bila
    diisi) mengalahkan batas bawaan tingkatnya (biasa/VIP)."""
    record = load_members().get(username) or {}
    base = tier_defaults(record.get("tier", "biasa"))
    custom = record.get("limits") or {}
    out = {}
    for key in ("ip", "quota_gb", "days", "max_accounts"):
        try:
            value = int(custom.get(key) or 0)
        except (TypeError, ValueError):
            value = 0
        out[key] = value if value > 0 else base[key]
    return out


def member_allowed_protocols(username):
    """Protokol yang boleh dibuat member (v56). Daftar kosong = semua boleh."""
    record = load_members().get(username) or {}
    allowed = record.get("protocols") or []
    if not allowed:
        return set(ALL_PROTOCOLS)
    return {p for p in allowed if p in ALL_PROTOCOLS} or set(ALL_PROTOCOLS)


def member_balance(username):
    """Saldo/jatah akun member (v56). None = tanpa batas."""
    record = load_members().get(username) or {}
    raw = record.get("balance")
    if raw is None:
        return None
    try:
        value = int(raw)
    except (TypeError, ValueError):
        return None
    return value if value >= 0 else None


def member_is_expired(record):
    """Masa aktif member (v56): True bila tanggal berakhirnya sudah lewat."""
    if not record:
        return False
    try:
        expires = int(record.get("expires") or 0)
    except (TypeError, ValueError):
        return False
    return bool(expires) and time.time() > expires


def member_blocked_reason(username):
    """Alasan member tidak boleh memakai portal sekarang ('' = boleh).
    Dicek ulang pada SETIAP aksi terautentikasi (bukan hanya saat login):
    member yang di-suspend / masa aktifnya habis di tengah sesi (atau via
    token remember) harus langsung berhenti bisa bertindak."""
    record = load_members().get(username)
    if record is None:
        return "Akun member tidak ditemukan. Hubungi admin."
    if record.get("suspended"):
        return "Akun member ini sedang dinonaktifkan. Hubungi admin."
    if member_is_expired(record):
        return "Masa aktif member ini sudah berakhir. Hubungi admin."
    return ""


def check_password(supplied, salt_hex, hash_hex, iterations):
    try:
        candidate = hashlib.pbkdf2_hmac("sha256", supplied.encode("utf-8"), bytes.fromhex(salt_hex), int(iterations)).hex()
        return hmac.compare_digest(candidate.encode("ascii"), hash_hex.encode("ascii"))
    except (ValueError, TypeError):
        return False


def escape(value):
    return html.escape(str(value), quote=True)


def page_shell(content, title="NS TUNNELING VIP | Account Desk"):
    return """<!doctype html>
<html lang="id"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="dark"><title>{title}</title>
<style>

:root{{--ink:#000000;--navy:#020a0a;--panel:#04100e;--panel2:#06201a;--line:rgba(34,211,238,.35);--goldline:rgba(74,222,128,.35);--gold:#4ade80;--gold2:#86efac;--gold3:#16a34a;--cyan:#22d3ee;--cyan2:#67e8f9;--cyan-dim:#0e7490;--muted:#93a1bd;--white:#eef2ff;--red:#ff9d9d;--green:#4ade80}}
*{{box-sizing:border-box}}::selection{{background:rgba(34,211,238,.35)}}
body{{margin:0;min-height:100vh;color:var(--white);font:15px/1.6 Inter,ui-sans-serif,system-ui,-apple-system,"Segoe UI",sans-serif;background:radial-gradient(ellipse 60rem 34rem at 8% -8%,rgba(34,211,238,.10),transparent 60%),radial-gradient(ellipse 54rem 32rem at 96% 92%,rgba(74,222,128,.08),transparent 60%),linear-gradient(180deg,#010404,#000000 55%,#000000)}}
body::before{{content:"";position:fixed;inset:0;pointer-events:none;background:repeating-linear-gradient(0deg,rgba(148,197,255,.016) 0 1px,transparent 1px 72px),repeating-linear-gradient(90deg,rgba(148,197,255,.016) 0 1px,transparent 1px 72px)}}
.wrap{{width:min(100% - 32px,1020px);margin:0 auto;padding:36px 0 48px;position:relative}}
@keyframes rise{{from{{opacity:0;transform:translateY(14px)}}to{{opacity:1;transform:none}}}}
.brand{{display:flex;align-items:center;gap:15px;margin-bottom:28px;animation:rise .7s cubic-bezier(.2,.7,.2,1) both}}
.mark{{width:52px;height:52px;border:1px solid rgba(103,232,249,.55);border-radius:16px;display:grid;place-items:center;color:var(--cyan2);font:700 16px/1 Georgia,serif;letter-spacing:.05em;background:linear-gradient(150deg,rgba(34,211,238,.18),rgba(13,24,50,.6) 55%,rgba(217,182,109,.12));box-shadow:inset 0 0 24px rgba(34,211,238,.14),0 10px 28px rgba(0,0,0,.4)}}
.brand-name{{letter-spacing:.24em;font-size:14px;font-weight:800;background:linear-gradient(100deg,#22d3ee,#67e8f9 45%,#4ade80 80%);background-size:220% 100%;-webkit-background-clip:text;background-clip:text;color:transparent;animation:shine 6s linear infinite}}
@keyframes shine{{to{{background-position:220% 0}}}}
.brand-sub{{margin-top:3px;color:var(--muted);font-size:10.5px;letter-spacing:.18em;text-transform:uppercase}}
.vip-pill{{margin-left:auto;border:1px solid rgba(74,222,128,.55);color:#04150a;background:linear-gradient(120deg,#22d3ee,var(--gold2) 70%);border-radius:999px;padding:5px 13px;font-size:10.5px;font-weight:900;letter-spacing:.22em;box-shadow:0 8px 22px rgba(74,222,128,.22)}}
.hero{{display:flex;align-items:flex-end;justify-content:space-between;gap:20px;margin:0 0 24px;animation:rise .7s .08s cubic-bezier(.2,.7,.2,1) both}}
h1{{font:700 clamp(30px,6vw,46px)/1.1 ui-monospace,SFMono-Regular,Menlo,monospace;letter-spacing:-.02em;margin:0;color:#f8fbff}}
.eyebrow{{color:var(--cyan2);letter-spacing:.2em;text-transform:uppercase;font-size:11px;font-weight:700;margin:0 0 10px}}
.desc{{color:var(--muted);max-width:560px;margin:11px 0 0}}
.desc b{{color:#dbe7ff}}
.hero-actions{{display:flex;gap:10px;flex-wrap:wrap;margin-top:18px;align-items:center}}
.secure{{display:inline-flex;align-items:center;gap:8px;border:1px solid var(--line);border-radius:999px;padding:8px 13px;color:#a5f3fc;font-size:11px;letter-spacing:.08em;white-space:nowrap;background:rgba(34,211,238,.06);box-shadow:inset 0 0 18px rgba(34,211,238,.05)}}
.card{{position:relative;border:1px solid var(--line);background:linear-gradient(160deg,rgba(4,22,20,.97),rgba(0,6,6,.98));border-radius:10px;padding:clamp(20px,3.5vw,30px);box-shadow:0 24px 60px rgba(0,0,0,.45);animation:rise .7s .14s cubic-bezier(.2,.7,.2,1) both;overflow:hidden}}
.card::before{{content:"";position:absolute;top:0;left:8%;right:8%;height:1px;background:linear-gradient(90deg,transparent,rgba(34,211,238,.9),rgba(74,222,128,.9),transparent)}}
.card-head{{display:flex;align-items:flex-start;justify-content:space-between;gap:14px;margin-bottom:20px}}
.card-side{{display:flex;gap:8px;align-items:center;flex-wrap:wrap}}
h2{{font:700 22px/1.2 ui-monospace,SFMono-Regular,Menlo,monospace;margin:0;color:var(--white)}}
.card-note{{color:var(--muted);font-size:13px;margin:7px 0 0}}
.tag{{color:var(--gold2);border:1px solid var(--goldline);border-radius:999px;padding:6px 11px;font-size:10px;letter-spacing:.12em;text-transform:uppercase;white-space:nowrap;background:rgba(74,222,128,.07)}}
.grid{{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:17px 18px}}
.field{{display:grid;gap:7px;align-content:start}}.field.full{{grid-column:1/-1}}
.form-sec{{margin-top:6px;border-bottom:1px solid rgba(103,232,249,.16);padding-bottom:8px}}
.form-sec-title{{font-size:11px;font-weight:800;letter-spacing:.18em;text-transform:uppercase;color:var(--cyan2)}}
label{{font-size:12px;color:#dbe4f5;font-weight:650;letter-spacing:.03em}}
input,select,textarea{{width:100%;border:1px solid rgba(148,197,255,.18);border-radius:12px;padding:13px 14px;color:var(--white);background:#010807;outline:0;font:inherit;transition:border .16s,box-shadow .16s}}
input:focus,select:focus,textarea:focus{{border-color:rgba(34,211,238,.9);box-shadow:0 0 0 3px rgba(34,211,238,.14)}}
input::placeholder{{color:#5f6b8c}}
input[type=checkbox]{{width:auto;accent-color:#22d3ee}}
.hint{{font-size:11px;color:var(--muted)}}
.actions{{display:flex;align-items:center;gap:14px;flex-wrap:wrap;margin-top:24px}}
button,.button{{border:0;border-radius:12px;padding:13px 20px;background:linear-gradient(120deg,#0ea5c4,#22d3ee 45%,#a5f3fc 60%,#0e7490);background-size:200% 100%;color:#04222e;font-weight:800;letter-spacing:.02em;font-size:14px;cursor:pointer;text-decoration:none;box-shadow:0 10px 30px rgba(34,211,238,.22),inset 0 1px 0 rgba(255,255,255,.45);transition:background-position .35s,transform .15s,box-shadow .2s}}
button:hover,.button:hover{{background-position:90% 0;transform:translateY(-1px);box-shadow:0 14px 36px rgba(34,211,238,.3),inset 0 1px 0 rgba(255,255,255,.45)}}
.button.ghost,.button.ghost:hover{{background:transparent;color:#a5f3fc;border:1px solid var(--line);box-shadow:none}}
.quiet{{color:var(--muted);font-size:12px}}
.notice{{padding:13px 15px;border-radius:12px;margin:0 0 20px;border:1px solid rgba(255,157,157,.28);background:rgba(145,38,38,.13);color:#ffd7d7}}
.notice.ok{{border-color:rgba(74,222,128,.32);background:rgba(32,112,70,.14);color:#cdf3d8}}
.result{{margin-top:19px;padding:19px;border-radius:14px;border:1px solid rgba(74,222,128,.35);background:linear-gradient(150deg,rgba(25,94,58,.18),rgba(13,60,40,.08))}}
.result h3{{font:500 20px Georgia,serif;margin:0 0 12px;color:#dcf7e3}}
.result-grid{{display:grid;grid-template-columns:140px 1fr;gap:8px 12px;font-size:13px}}
.result-grid span:nth-child(odd){{color:var(--muted)}}
.credential{{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;overflow-wrap:anywhere;color:#fff}}
.warning{{margin:14px 0 0;color:#d9d3bf;font-size:11px}}
.footer{{display:flex;justify-content:space-between;gap:12px;margin-top:20px;color:#6d7a99;font-size:10.5px;letter-spacing:.14em;text-transform:uppercase}}
.login-card{{max-width:520px;margin:4vh auto}}
.login-grid{{display:grid;gap:16px}}
.logout{{color:#d6c594;text-decoration:none;font-size:12px}}.logout:hover{{color:#fff}}
.divider{{height:1px;background:linear-gradient(90deg,transparent,var(--line),transparent);margin:24px 0}}
.stat-grid{{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:14px;margin:18px 0 4px}}
.stat-card{{margin:0;display:flex;flex-direction:column;gap:2px}}
.stat-label{{color:var(--cyan2);letter-spacing:.16em;text-transform:uppercase;font-size:10.5px;font-weight:700;margin:0}}
.stat-num{{font:700 28px/1.15 ui-monospace,Menlo,monospace;margin:8px 0 2px;color:#fff}}
.stat-num.warn{{color:#fbbf24}}
.stat-sub{{color:var(--muted);font-size:12px;margin:0}}
.count-chips{{display:flex;gap:6px;flex-wrap:wrap;margin-top:12px}}
.count-chip{{display:inline-flex;align-items:center;gap:6px;font-size:12px;color:#dbe4f5;border:1px solid rgba(148,197,255,.16);border-radius:999px;padding:3px 9px 3px 4px;background:rgba(7,13,31,.6)}}
.svc-list{{display:flex;gap:8px;flex-wrap:wrap;margin-top:10px}}
.svc-pill{{display:inline-flex;align-items:center;gap:7px;padding:5px 11px;border-radius:999px;font-size:11px;letter-spacing:.06em;border:1px solid rgba(148,197,255,.16);background:rgba(7,13,31,.6);color:#dbe4f5}}
.dot{{width:8px;height:8px;border-radius:50%;flex:none}}
.dot-on{{background:#4ade80;box-shadow:0 0 8px rgba(74,222,128,.9)}}
.dot-off{{background:#f87171;box-shadow:0 0 8px rgba(248,113,113,.7)}}
.tabs{{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:14px}}
.tab{{display:inline-block;padding:8px 14px;border-radius:999px;font-size:11.5px;letter-spacing:.08em;text-decoration:none;border:1px solid var(--line);color:#a5f3fc;background:transparent}}
.tab-on{{background:linear-gradient(135deg,#22d3ee,#0ea5c4);color:#04222e;font-weight:800;border-color:transparent}}
.table-wrap{{overflow-x:auto;margin:0 -4px;padding:0 4px}}
.acct-table{{width:100%;border-collapse:collapse;font-size:13px;min-width:640px}}
.acct-table th{{text-align:left;font-size:10.5px;letter-spacing:.16em;text-transform:uppercase;color:var(--cyan2);padding:10px 10px;border-bottom:1px solid rgba(103,232,249,.25);white-space:nowrap}}
.acct-table td{{padding:13px 10px;border-bottom:1px solid rgba(148,197,255,.09);vertical-align:top}}
.acct-table tbody tr:hover{{background:rgba(34,211,238,.045)}}
.badge{{display:inline-block;min-width:74px;text-align:center;padding:4px 10px;border-radius:999px;font-size:10.5px;font-weight:800;letter-spacing:.08em;white-space:nowrap}}
.badge-ssh{{background:rgba(96,165,250,.16);color:#93c5fd;border:1px solid rgba(96,165,250,.4)}}
.badge-slowdns{{background:rgba(167,139,250,.16);color:#c4b5fd;border:1px solid rgba(167,139,250,.4)}}
.badge-vless{{background:rgba(34,211,238,.14);color:#67e8f9;border:1px solid rgba(34,211,238,.45)}}
.badge-vmess{{background:rgba(45,212,191,.14);color:#5eead4;border:1px solid rgba(45,212,191,.4)}}
.badge-trojan{{background:rgba(251,113,133,.14);color:#fda4af;border:1px solid rgba(251,113,133,.4)}}
.badge-ss{{background:rgba(217,182,109,.16);color:#f0d99d;border:1px solid rgba(217,182,109,.45)}}
.badge-hysteria{{background:rgba(232,121,249,.15);color:#f0abfc;border:1px solid rgba(232,121,249,.45)}}
.row-actions{{display:flex;gap:8px;flex-wrap:wrap;align-items:center}}
.nav{{display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin:18px 0 6px}}
.nav-link{{display:inline-block;padding:9px 16px;border-radius:999px;font-size:12px;letter-spacing:.12em;text-decoration:none;border:1px solid var(--line);color:#a5f3fc;background:transparent}}
button.nav-link{{font-family:inherit;box-shadow:none}}
.nav-on{{background:linear-gradient(135deg,#22d3ee,#0ea5c4);color:#04222e;font-weight:800;border-color:transparent}}
.nav-logout{{margin:0 0 0 auto}}
@media(max-width:900px){{.stat-grid{{grid-template-columns:repeat(2,minmax(0,1fr))}}}}
@media(max-width:640px){{.wrap{{padding-top:26px}}.hero{{display:block}}.secure{{display:inline-flex;margin-top:17px}}.grid{{grid-template-columns:1fr}}.field.full{{grid-column:auto}}.card-head{{display:block}}.card-side{{margin-top:12px}}.tag{{display:inline-block;margin-top:0}}.footer{{display:block}}.footer span{{display:block;margin-top:5px}}.result-grid{{grid-template-columns:115px 1fr}}.vip-pill{{display:none}}.stat-grid{{grid-template-columns:1fr 1fr}}.stat-num{{font-size:24px}}}}
@media(max-width:420px){{.stat-grid{{grid-template-columns:1fr}}}}

</style></head><body><main class="wrap">{content}</main></body></html>""".format(title=escape(title), content=content)


def brand_block():
    return """<div class="brand"><div class="mark">NS</div><div><div class="brand-name">NS TUNNELING VIP</div><div class="brand-sub">Premium Network Access · Member Area</div></div><span class="vip-pill">VIP</span></div>"""


def login_html(message=""):
    notice = '<div class="notice">{}</div>'.format(escape(message)) if message else ""
    if portal_disabled():
        notice += '<div class="notice">Portal web sedang dinonaktifkan oleh admin. Member tidak bisa login untuk sementara. Hanya admin yang bisa masuk.</div>'
    content = brand_block() + """<section class="card login-card"><p class="eyebrow">Private access</p><h1 style="font-size:38px">Welcome back.</h1><p class="desc" style="margin-bottom:24px">Masuk untuk mengelola pembuatan akun SSH, SlowDNS, VLess, VMess, Trojan, Shadowsocks, dan Hysteria2.</p>{notice}<form method="post" action="/" class="login-grid" autocomplete="on"><input type="hidden" name="action" value="login"><div class="field"><label for="username">Username</label><input id="username" name="username" type="text" required autocomplete="username" maxlength="32" autofocus placeholder="admin"></div><div class="field"><label for="password">Kata sandi portal</label><input id="password" name="password" type="password" required autocomplete="current-password" maxlength="128" autofocus placeholder="Masukkan kata sandi"></div><div class="actions"><button type="submit">Masuk ke portal</button><span class="quiet">Login tersimpan 30 hari \u00b7 Admin &amp; Member</span></div></form></section><div class="footer"><span>NS TUNNELING VIP · SECURE ACCOUNT DESK</span><span>Enkripsi TLS aktif</span></div>""".format(notice=notice)
    return page_shell(content)


def maintenance_html(csrf=""):
    """Halaman mode perawatan (v57) untuk member yang sudah login saat
    portal dinonaktifkan."""
    content = brand_block() + """<section class="card login-card"><p class="eyebrow">Portal dinonaktifkan</p><h1 style="font-size:32px">Portal web sedang nonaktif.</h1><p class="desc" style="margin-bottom:24px">Admin menonaktifkan portal web untuk sementara. Pembuatan akun tidak bisa dilakukan saat ini. Coba lagi nanti.</p><form method="post" action="/" style="margin:0"><input type="hidden" name="action" value="logout"><input type="hidden" name="csrf" value="{csrf}"><div class="actions"><button type="submit">Keluar</button></div></form></section><div class="footer"><span>NS TUNNELING VIP · SECURE ACCOUNT DESK</span><span>Enkripsi TLS aktif</span></div>""".format(csrf=escape(csrf))
    return page_shell(content)


def portal_status_block(csrf, disabled):
    """Kartu status portal web (v57) untuk admin: aktif/nonaktif + tombol."""
    if disabled:
        status = '<span style="color:#f87171">NONAKTIF</span>'
        note = "Portal web sedang dinonaktifkan. Member tidak bisa login atau membuat akun. Admin tetap bisa masuk dan mengaktifkan kembali."
        btn = '<button type="submit" style="padding:11px 18px;font-size:13px">Aktifkan portal web</button>'
        confirm = "Aktifkan kembali portal web? Member bisa login dan membuat akun lagi."
    else:
        status = '<span style="color:#4ade80">AKTIF</span>'
        note = "Portal web aktif. Member bisa login dan membuat akun seperti biasa."
        btn = '<button type="submit" style="padding:11px 18px;font-size:13px;background:rgba(248,113,113,.13);color:#f87171;border:1px solid rgba(248,113,113,.4);box-shadow:none">Nonaktifkan portal web</button>'
        confirm = "Nonaktifkan portal web? Member yang sedang login akan dikeluarkan dari halaman pembuatan akun dan tidak bisa login sampai diaktifkan lagi."
    return """<section class="card"><div class="card-head"><div><h2>Status Portal Web</h2><p class="card-note">{note}</p></div><span class="tag">PORTAL {status}</span></div><form method="post" action="/" style="margin:0" onsubmit="return confirm('{confirm}')"><input type="hidden" name="action" value="toggle-portal"><input type="hidden" name="csrf" value="{csrf}"><div class="actions">{btn}<span class="quiet">Hanya admin yang bisa mengubah ini. Admin tetap bisa login saat portal nonaktif.</span></div></form></section>""".format(note=escape(note), status=status, btn=btn, confirm=escape(confirm), csrf=escape(csrf))



def run_helper_full(args, timeout=30, input_text=None):
    """Jalankan helper lewat sudo; kembalikan (returncode, stdout, stderr)
    atau None bila helper tidak bisa dijalankan (OSError/timeout). Satu-satunya
    tempat yang memanggil sudo (dipakai run_helper + API v1)."""
    try:
        completed = subprocess.run(
            ["/usr/bin/sudo", "-n", "/usr/local/sbin/ns-tunneling-create-user"] + args,
            input=input_text,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, timeout=timeout, check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    return (completed.returncode, completed.stdout, completed.stderr)


def run_helper(args, timeout=30):
    result = run_helper_full(args, timeout=timeout)
    if result is None:
        return None
    returncode, stdout, _stderr = result
    if returncode != 0:
        return None
    return stdout


ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")


def clean_helper_text(value):
    """Bersihkan kode warna ANSI dari pesan helper + pangkas panjangnya."""
    return ANSI_RE.sub("", value or "").strip()[:300]


def parse_kv(out):
    data = {}
    for line in (out or "").splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            data[key.strip()] = value.strip()
    return data


def human_bytes(value):
    try:
        n = float(value)
    except (TypeError, ValueError):
        return "0 B"
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if abs(n) < 1024 or unit == "TB":
            if unit == "B":
                return "{} B".format(int(n))
            text = "{:.2f}".format(n).rstrip("0").rstrip(".")
            return "{} {}".format(text, unit)
        n /= 1024
    return "0 B"


def fetch_accounts():
    out = run_helper(["list"])
    accounts = []
    if not out:
        return accounts
    today = datetime.date.today()
    for line in out.splitlines():
        parts = line.split("|")
        if len(parts) < 8:
            continue
        proto, user, exp_iso, quota_gb, ip_limit, secret, used_b, limit_b = parts[:8]
        exp_disp, days_left = exp_iso, ""
        try:
            exp_date = datetime.date.fromisoformat(exp_iso)
            exp_disp = exp_date.strftime("%d %b %Y")
            delta = (exp_date - today).days
            if delta > 0:
                days_left = "{} hari lagi".format(delta)
            elif delta == 0:
                days_left = "Hari terakhir"
            else:
                days_left = "Kedaluwarsa"
        except ValueError:
            pass
        used_i = int(used_b) if used_b.isdigit() else 0
        limit_i = int(limit_b) if limit_b.isdigit() else 0
        if limit_i > 0:
            limit_disp = human_bytes(limit_i)
            limit_bytes = limit_i
        elif quota_gb not in ("", "0"):
            limit_disp = "{} GB".format(quota_gb)
            try:
                limit_bytes = int(float(quota_gb)) * 1024 * 1024 * 1024
            except ValueError:
                limit_bytes = 0
        else:
            limit_disp = "Unlimited"
            limit_bytes = 0
        if limit_bytes > 0:
            remain_disp = human_bytes(max(0, limit_bytes - used_i))
        else:
            remain_disp = "Unlimited"
        accounts.append({
            "protocol": proto, "username": user, "expires_iso": exp_iso,
            "quota_gb": quota_gb, "ip_limit": ip_limit, "secret": secret,
            "used_disp": human_bytes(used_i), "limit_disp": limit_disp,
            "used_bytes": used_i, "limit_bytes": limit_bytes,
            "remain_disp": remain_disp,
            "quota_disp": limit_disp,
            "ip_limit_disp": "Unlimited" if ip_limit in ("", "0") else "{} IP".format(ip_limit),
            "exp_disp": exp_disp, "days_left": days_left,
        })
    return accounts


def fetch_locked():
    """Akun terkunci (admin): daftar (proto, user) dari helper."""
    out = run_helper(["locked-list"]) or ""
    locked = []
    for line in out.splitlines():
        proto, sep, user = line.partition("|")
        if sep and proto in ALL_PROTOCOLS and user:
            locked.append({"protocol": proto, "username": user})
    return locked


_info_cache = {"ts": 0.0, "data": {}}


def fetch_info():
    now = time.time()
    if _info_cache["data"] and now - _info_cache["ts"] < 120:
        return _info_cache["data"]
    data = parse_kv(run_helper(["info"]) or "")
    _info_cache["ts"] = now
    _info_cache["data"] = data
    return data


def server_stats():
    stats = {"cores": os.cpu_count() or 1, "ram_used_mb": 0, "ram_total_mb": 0, "ram_pct": 0, "uptime": "-"}
    try:
        mem = {}
        with open("/proc/meminfo", encoding="utf-8") as handle:
            for line in handle:
                parts = line.split()
                if len(parts) >= 2:
                    mem[parts[0].rstrip(":")] = int(parts[1])
        total_kb = mem.get("MemTotal", 0)
        avail_kb = mem.get("MemAvailable", 0)
        stats["ram_total_mb"] = total_kb // 1024
        stats["ram_used_mb"] = (total_kb - avail_kb) // 1024
        if total_kb:
            stats["ram_pct"] = round((total_kb - avail_kb) * 100 / total_kb)
    except (OSError, ValueError):
        pass
    try:
        with open("/proc/uptime", encoding="utf-8") as handle:
            seconds = int(float(handle.read().split()[0]))
        days, rem = divmod(seconds, 86400)
        hours, rem = divmod(rem, 3600)
        minutes = rem // 60
        if days:
            stats["uptime"] = "{} hari, {} jam".format(days, hours)
        elif hours:
            stats["uptime"] = "{} jam, {} menit".format(hours, minutes)
        else:
            stats["uptime"] = "{} menit".format(minutes)
    except (OSError, ValueError, IndexError):
        pass
    return stats


def header_block(info, csrf, role="admin"):
    backup = '<form method="post" action="/" style="margin:0"><input type="hidden" name="action" value="backup"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="padding:10px 16px;font-size:12px">\u2193 Backup (.tar.gz)</button></form>'.format(csrf=escape(csrf)) if role == "admin" else ""
    return """<div class="hero"><div><p class="eyebrow">NS TUNNELING VIP \u00b7 Control Center</p><h1>Control<br>Center.</h1><p class="desc">Domain: <b>{domain}</b> &nbsp;\u00b7&nbsp; IP: <b>{ip}</b></p><div class="hero-actions">{backup}<a class="button ghost" href="/account/">\u21bb Refresh</a></div></div><span class="secure"><span class="dot dot-on"></span> SESSION TERLINDUNGI</span></div>""".format(domain=escape(info.get("domain", "-")), ip=escape(info.get("ip", "-")), backup=backup)


def stats_block(info, accounts, role="admin", member_count=0):
    st = server_stats()
    today = datetime.date.today()
    expiring = 0
    for a in accounts:
        try:
            exp_date = datetime.date.fromisoformat(a.get("expires_iso", ""))
        except ValueError:
            continue
        delta = (exp_date - today).days
        if 0 <= delta <= 7:
            expiring += 1
    counts = {}
    for a in accounts:
        counts[a["protocol"]] = counts.get(a["protocol"], 0) + 1
    count_chips = "".join(
        '<span class="count-chip"><span class="badge badge-{p}">{label}</span> {n}</span>'.format(p=p, label=p.upper(), n=counts[p])
        for p in ALL_PROTOCOLS if counts.get(p)
    ) or '<span class="hint">Belum ada akun.</span>'
    pills = "".join(
        '<span class="svc-pill"><span class="dot {cls}"></span>{label}</span>'.format(cls="dot-on" if info.get("svc_" + key) == "ON" else "dot-off", label=label)
        for key, label in (("xray", "Xray"), ("nginx", "Nginx"), ("haproxy", "HAProxy"), ("dropbear", "Dropbear"), ("onering", "SSH-WS"), ("portal", "Portal"), ("udp", "UDP Gateway"), ("slowdns", "SlowDNS"), ("nsdns", "NSDNS"), ("hysteria", "Hysteria2"))
    )
    if role == "member":
        # Member: hanya statistik akunnya sendiri; status layanan dan
        # spesifikasi server disembunyikan (info admin).
        return """<div class="stat-grid"><section class="card stat-card"><p class="stat-label">Akun Kamu</p><p class="stat-num">{acct_total}</p><p class="stat-sub">Akun yang kamu buat</p></section><section class="card stat-card"><p class="stat-label">Mau Kedaluwarsa (7 Hari)</p><p class="stat-num warn">{expiring}</p><p class="stat-sub">Akunmu yang berakhir dalam 7 hari</p></section></div>""".format(acct_total=len(accounts), expiring=expiring)
    return """<div class="stat-grid"><section class="card stat-card"><p class="stat-label">Spesifikasi &amp; RAM</p><p class="stat-num">{cores} Core</p><p class="stat-sub">RAM {used}/{total} MB ({pct}%) \u00b7 Uptime: {uptime}</p></section><section class="card stat-card"><p class="stat-label">Total Akun</p><p class="stat-num">{acct_total}</p><p class="stat-sub">{members} Member \u00b7 Auto-Lock IP (SSH &amp; Xray) + Kuota</p><div class="count-chips">{count_chips}</div></section><section class="card stat-card"><p class="stat-label">Mau Kedaluwarsa (7 Hari)</p><p class="stat-num warn">{expiring}</p><p class="stat-sub">Akun yang berakhir dalam 7 hari</p></section><section class="card stat-card"><p class="stat-label">Status Layanan Inti</p><div class="svc-list">{pills}</div></section></div>""".format(cores=st["cores"], used=st["ram_used_mb"], total=st["ram_total_mb"], pct=st["ram_pct"], uptime=escape(st["uptime"]), acct_total=len(accounts), members=member_count, expiring=expiring, pills=pills, count_chips=count_chips)


_ROW_BUTTON = "padding:8px 12px;font-size:12px;border-radius:10px"


def list_block(accounts, active_filter, csrf, role="admin"):
    tabs = "".join(
        '<a href="?proto={}" class="tab{}">{}</a>'.format(key, " tab-on" if active_filter == key else "", label)
        for key, label in (("all", "ALL"), ("ssh", "SSH/UDP"), ("slowdns", "SLOWDNS"), ("vless", "VLESS"), ("vmess", "VMESS"), ("trojan", "TROJAN"), ("ss", "SHADOWSOCKS"), ("hysteria", "HYSTERIA2"))
    )
    shown = [a for a in accounts if active_filter == "all" or a["protocol"] == active_filter]
    rows = ""
    for a in shown:
        links_form = """<form method="post" action="/" style="margin:0"><input type="hidden" name="action" value="links"><input type="hidden" name="proto" value="{proto}"><input type="hidden" name="username" value="{username}"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="{btn}">Link / YAML</button></form>""".format(proto=escape(a["protocol"]), username=escape(a["username"]), csrf=escape(csrf), btn=_ROW_BUTTON)
        if role == "member":
            # Member hanya bisa perpanjang akun buatannya sendiri (maks 30 hari).
            admin_forms = """<form method="post" action="/" style="margin:0;display:inline-flex;gap:6px;align-items:center"><input type="hidden" name="action" value="renew"><input type="hidden" name="proto" value="{proto}"><input type="hidden" name="username" value="{username}"><input type="hidden" name="csrf" value="{csrf}"><input name="days" type="number" value="30" min="1" max="30" style="width:64px;padding:8px;border-radius:10px;border:1px solid var(--line);background:#0b0f16;color:#f3ead2"><button type="submit" style="{btn}">+Hari</button></form>""".format(proto=escape(a["protocol"]), username=escape(a["username"]), csrf=escape(csrf), btn=_ROW_BUTTON)
        else:
            extra_forms = """<form method="post" action="/" style="margin:0" onsubmit="return confirm('Kunci akun ini? Akun tidak bisa login sampai di-unlock.')"><input type="hidden" name="action" value="lock"><input type="hidden" name="proto" value="{proto}"><input type="hidden" name="username" value="{username}"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="{btn}">Lock</button></form>""".format(proto=escape(a["protocol"]), username=escape(a["username"]), csrf=escape(csrf), btn=_ROW_BUTTON)
            if a["protocol"] in ("ssh", "slowdns"):
                extra_forms += """<form method="post" action="/" style="margin:0" onsubmit="return confirm('Putus semua sesi aktif user ini?')"><input type="hidden" name="action" value="kill"><input type="hidden" name="proto" value="{proto}"><input type="hidden" name="username" value="{username}"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="{btn}">Kill Sesi</button></form>""".format(proto=escape(a["protocol"]), username=escape(a["username"]), csrf=escape(csrf), btn=_ROW_BUTTON)
            if a["protocol"] in ("ssh", "slowdns", "hysteria"):
                extra_forms += """<form method="post" action="/" style="margin:0;display:inline-flex;gap:6px;align-items:center" onsubmit="return confirm('Ganti password akun ini?')"><input type="hidden" name="action" value="passwd"><input type="hidden" name="proto" value="{proto}"><input type="hidden" name="username" value="{username}"><input type="hidden" name="csrf" value="{csrf}"><input name="new_password" type="password" required maxlength="64" placeholder="Password baru" style="width:130px;padding:8px;border-radius:10px;border:1px solid var(--line);background:#010807;color:#eef2ff"><button type="submit" style="{btn}">Ganti Password</button></form>""".format(proto=escape(a["protocol"]), username=escape(a["username"]), csrf=escape(csrf), btn=_ROW_BUTTON)
            admin_forms = """<form method="post" action="/" style="margin:0;display:inline-flex;gap:6px;align-items:center"><input type="hidden" name="action" value="renew"><input type="hidden" name="proto" value="{proto}"><input type="hidden" name="username" value="{username}"><input type="hidden" name="csrf" value="{csrf}"><input name="days" type="number" value="30" min="1" max="365" style="width:64px;padding:8px;border-radius:10px;border:1px solid var(--line);background:#0b0f16;color:#f3ead2"><button type="submit" style="{btn}">+Hari</button></form><form method="post" action="/" style="margin:0" onsubmit="return confirm('Reset kuota akun ini?')"><input type="hidden" name="action" value="reset-quota"><input type="hidden" name="proto" value="{proto}"><input type="hidden" name="username" value="{username}"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="{btn}">Reset Kuota</button></form><form method="post" action="/" style="margin:0" onsubmit="return confirm('Hapus akun ini secara permanen?')"><input type="hidden" name="action" value="delete"><input type="hidden" name="proto" value="{proto}"><input type="hidden" name="username" value="{username}"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="{btn};background:rgba(248,113,113,.13);color:#f87171;border:1px solid rgba(248,113,113,.4);box-shadow:none">Hapus</button></form>{extra_forms}""".format(proto=escape(a["protocol"]), username=escape(a["username"]), csrf=escape(csrf), btn=_ROW_BUTTON, extra_forms=extra_forms)
        rows += """<tr><td><span class="badge badge-{proto}">{proto_label}</span></td><td><b>{username}</b><div class="hint">PREMIUM</div></td><td>{used_disp} / {limit_disp}<div class="hint">Sisa: {remain_disp} \u00b7 Limit: {ip_limit_disp}</div></td><td>{exp_disp}<div class="hint">{days_left}</div></td><td><div class="row-actions">{links_form}{admin_forms}</div></td></tr>""".format(
            proto=escape(a["protocol"]), proto_label=escape(a["protocol"].upper()), username=escape(a["username"]),
            used_disp=escape(a["used_disp"]), limit_disp=escape(a["limit_disp"]),
            remain_disp=escape(a.get("remain_disp", "-")),
            ip_limit_disp=escape(a["ip_limit_disp"]), exp_disp=escape(a["exp_disp"]),
            days_left=escape(a["days_left"]), links_form=links_form, admin_forms=admin_forms)
    if not shown:
        rows = '<tr><td colspan="5" class="hint" style="padding:16px 4px">Belum ada akun pada kategori ini.</td></tr>'
    if role == "admin":
        expired_form = """<form method="post" action="/" style="margin:0" onsubmit="return confirm('Hapus SEMUA akun yang sudah kedaluwarsa? Tindakan ini tidak bisa dibatalkan.')"><input type="hidden" name="action" value="delete-expired"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="padding:8px 12px;font-size:12px;border-radius:10px;background:rgba(248,113,113,.13);color:#f87171;border:1px solid rgba(248,113,113,.4);box-shadow:none">Hapus Kedaluwarsa</button></form>""".format(csrf=escape(csrf))
    else:
        expired_form = ""
    locked_html = ""
    if role == "admin":
        locked = fetch_locked()
        if locked:
            locked_rows = "".join(
                '<tr><td><span class="badge badge-{p}">{pl}</span></td><td><b>{u}</b><div class="hint">TERKUNCI</div></td><td><div class="row-actions"><form method="post" action="/" style="margin:0" onsubmit="return confirm(\'Unlock akun ini?\')"><input type="hidden" name="action" value="unlock"><input type="hidden" name="proto" value="{p}"><input type="hidden" name="username" value="{u}"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="{btn}">Unlock</button></form></div></td></tr>'.format(
                    p=escape(x["protocol"]), pl=escape(x["protocol"].upper()), u=escape(x["username"]), csrf=escape(csrf), btn=_ROW_BUTTON)
                for x in locked)
            locked_html = '<div class="divider"></div><h2>Akun terkunci</h2><p class="card-note">Akun ini tidak bisa login sampai di-unlock.</p><div class="table-wrap"><table class="acct-table"><thead><tr><th>Protokol</th><th>Akun</th><th>Aksi</th></tr></thead><tbody>{}</tbody></table></div>'.format(locked_rows)
    return """<section class="card"><div class="card-head"><div><h2>Daftar akun aktif</h2><p class="card-note">Sinkron real-time dengan database menu terminal.</p></div><div class="card-side"><span class="tag">{total} AKUN</span>{expired_form}</div></div><div class="tabs">{tabs}</div><div class="table-wrap"><table class="acct-table"><thead><tr><th>Protokol</th><th>Akun</th><th>Kuota</th><th>Berakhir</th><th>Aksi</th></tr></thead><tbody>{rows}</tbody></table></div>{locked_html}</section>""".format(total=len(accounts), tabs=tabs, rows=rows, expired_form=expired_form, locked_html=locked_html)


def nat_ports():
    """Port publik WS untuk VPS NAT (NodeKPT: HTTP 30014->80,
    HTTPS 30015->443). Dibaca dari /etc/ns-panel/nat.conf yang
    ditulis update/setup dari env NS Installer; default 80/443/22
    untuk VPS IP publik biasa."""
    vals = {"NS_NAT_HTTP_PORT": 80, "NS_NAT_HTTPS_PORT": 443,
            "NS_NAT_SSH_PORT": 22}
    for key in vals:
        raw = os.environ.get(key, "")
        if raw.isdigit() and 1 <= int(raw) <= 65535:
            vals[key] = int(raw)
    try:
        with open(os.environ.get("NS_NAT_CONF", "/etc/ns-panel/nat.conf")) as fh:
            for line in fh:
                if "=" in line:
                    key, raw = line.strip().split("=", 1)
                    raw = raw.strip()
                    if key in vals and raw.isdigit() and 1 <= int(raw) <= 65535 \
                            and not os.environ.get(key):
                        vals[key] = int(raw)
    except OSError:
        pass
    return vals["NS_NAT_HTTP_PORT"], vals["NS_NAT_HTTPS_PORT"], vals["NS_NAT_SSH_PORT"]



def _ssh_ws_ports():
    plain, tls, ssh = nat_ports()
    return ssh, plain, tls


def yaml_block(created):
    if not created:
        return ""
    proto = created["protocol"]
    if proto in ("ssh", "slowdns"):
        return ""
    user = created["username"]
    domain = created.get("domain", "")
    if proto == "hysteria":
        # Hysteria2 tidak memakai UUID — kredensialnya password.
        if not created.get("password"):
            return ""
        lines = ["proxies:", '  - name: "{}"'.format(user), "    type: hysteria2",
                 "    server: {}".format(domain), "    port: 443",
                 "    password: {}".format(created["password"]),
                 "    sni: {}".format(domain), "    alpn:", "      - h3"]
        text = "\n".join(lines)
        return """<section class="card"><div class="card-head"><div><h2>YAML (Clash)</h2><p class="card-note">Konfigurasi siap tempel untuk Clash / Mihomo.</p></div><span class="tag">YAML</span></div><textarea id="yamltext" readonly rows="12" style="width:100%;box-sizing:border-box;background:#0b0f16;color:#f3ead2;border:1px solid var(--line);border-radius:12px;padding:12px;font-family:monospace;font-size:12px">{}</textarea><div class="actions" style="margin-top:10px"><button type="button" onclick="var t=document.getElementById('yamltext');t.focus();t.select();if(navigator.clipboard)navigator.clipboard.writeText(t.value);else document.execCommand('copy');this.textContent='Tersalin';">Salin YAML</button></div></section>""".format(escape(text))
    if not created.get("uuid"):
        return ""
    uuid = created["uuid"]
    plain_port, tls_port, _ssh_port = nat_ports()
    if proto == "vless":
        lines = ["proxies:", '  - name: "{}-WS-TLS"'.format(user), "    type: vless",
                 "    server: {}".format(domain), "    port: {}".format(tls_port), "    uuid: {}".format(uuid),
                 "    network: ws", "    tls: true", "    udp: true", "    ws-opts:",
                 "      path: /vless", "      headers:", "        Host: {}".format(domain)]
    elif proto == "vmess":
        lines = ["proxies:", '  - name: "{}-WS-TLS"'.format(user), "    type: vmess",
                 "    server: {}".format(domain), "    port: {}".format(tls_port), "    uuid: {}".format(uuid),
                 "    alterId: 0", "    cipher: auto", "    network: ws", "    tls: true",
                 "    ws-opts:", "      path: /vmess", "      headers:", "        Host: {}".format(domain)]
    elif proto == "ss":
        lines = ["proxies:", '  - name: "{}-WS-TLS"'.format(user), "    type: ss",
                 "    server: {}".format(domain), "    port: {}".format(tls_port),
                 "    cipher: aes-128-gcm", "    password: {}".format(uuid),
                 "    plugin: v2ray-plugin", "    plugin-opts:",
                 "      mode: websocket", "      tls: true",
                 "      host: {}".format(domain), "      path: /ss-ws"]
    else:
        lines = ["proxies:", '  - name: "{}-WS"'.format(user), "    type: trojan",
                 "    server: {}".format(domain), "    port: {}".format(tls_port), "    password: {}".format(uuid),
                 "    sni: {}".format(domain), "    network: ws", "    ws-opts:",
                 "      path: /trojan-ws", "      headers:", "        Host: {}".format(domain)]
    # WS polos (tanpa TLS) di port publik HTTP: di NAT NodeKPT ini
    # 30014, bukan 80. Tanpa entri ini Clash hanya punya WS-TLS.
    _ntls_path = {"vless": "/vless", "vmess": "/vmess",
                  "ss": "/ss-ws", "trojan": "/trojan-ws"}.get(proto)
    if _ntls_path and proto != "ss":
        lines += ['  - name: "{}-WS-NTLS"'.format(user),
                  "    type: {}".format(proto),
                  "    server: {}".format(domain),
                  "    port: {}".format(plain_port)]
        if proto == "trojan":
            lines += ["    password: {}".format(uuid)]
        else:
            lines += ["    uuid: {}".format(uuid)]
        if proto == "vmess":
            lines += ["    alterId: 0", "    cipher: auto"]
        lines += ["    network: ws", "    tls: false", "    udp: true",
                  "    ws-opts:", "      path: {}".format(_ntls_path),
                  "      headers:", "        Host: {}".format(domain)]
    elif proto == "ss":
        lines += ['  - name: "{}-WS-NTLS"'.format(user), "    type: ss",
                  "    server: {}".format(domain),
                  "    port: {}".format(plain_port),
                  "    cipher: aes-128-gcm",
                  "    password: {}".format(uuid),
                  "    plugin: v2ray-plugin", "    plugin-opts:",
                  "      mode: websocket", "      tls: false",
                  "      host: {}".format(domain), "      path: /ss-ws"]
    text = "\n".join(lines)
    return """<section class="card"><div class="card-head"><div><h2>YAML (Clash)</h2><p class="card-note">Konfigurasi siap tempel untuk Clash / Mihomo.</p></div><span class="tag">YAML</span></div><textarea id="yamltext" readonly rows="12" style="width:100%;box-sizing:border-box;background:#0b0f16;color:#f3ead2;border:1px solid var(--line);border-radius:12px;padding:12px;font-family:monospace;font-size:12px">{}</textarea><div class="actions" style="margin-top:10px"><button type="button" onclick="var t=document.getElementById('yamltext');t.focus();t.select();if(navigator.clipboard)navigator.clipboard.writeText(t.value);else document.execCommand('copy');this.textContent='Tersalin';">Salin YAML</button></div></section>""".format(escape(text))


def account_result_block(created):
    if not created or "username" not in created:
        return ""
    proto = created.get("protocol", "ssh")
    proto_label = {"ssh": "SSH / OpenVPN", "slowdns": "SLOWDNS", "vless": "VLESS", "vmess": "VMESS", "trojan": "TROJAN", "ss": "SHADOWSOCKS", "hysteria": "HYSTERIA2"}.get(proto, proto.upper())
    if created.get("trial_minutes"):
        proto_label = "TRIAL · {} ({} menit)".format(proto_label, created["trial_minutes"])
    if proto == "ssh":
        secret_label, secret_value = "Password", created.get("password", "")
        copy_lines = [
            "=== NS TUNNELING VIP - {} ===".format(proto_label),
            "Host: {}".format(created.get("domain", "")),
            "Username: {}".format(created["username"]),
            "Password: {}".format(created.get("password", "")),
            "Berakhir: {}".format(created["expires"]),
            "Batas IP: {}".format(created["ip_limit"]),
            "Kuota: {}".format(created["quota"]),
            "Port: SSH {} - WS polos {} - WS TLS {} - OpenVPN 1194".format(*_ssh_ws_ports()),
        ]
        if created.get("nsdns_ns"):
            copy_lines += [
                "NS NSDNS: {}".format(created["nsdns_ns"]),
                "Pub Key NSDNS: {}".format(created.get("nsdns_pubkey", "")),
                "Tipe NSDNS: HC",
            ]
        link_rows = "".join(
            '<span>{}</span><span class="credential" style="word-break:break-all">{}</span>'.format(label, escape(created[key]))
            for key, label in (("nsdns_ns", "NS NSDNS"), ("nsdns_pubkey", "Pub Key NSDNS"))
            if created.get(key)
        )
    elif proto == "slowdns":
        secret_label, secret_value = "Password", created.get("password", "")
        copy_lines = [
            "=== NS TUNNELING VIP - SLOWDNS ===",
            "Host: {}".format(created.get("domain", "")),
            "NS SlowDNS: {}".format(created.get("ns", "")),
            "Pub Key: {}".format(created.get("pubkey", "")),
            "Username: {}".format(created["username"]),
            "Password: {}".format(created.get("password", "")),
            "Target: {}".format(created.get("target", "")),
            "Berakhir: {}".format(created["expires"]),
            "Batas IP: {}".format(created["ip_limit"]),
            "Kuota: {}".format(created["quota"]),
        ]
        if created.get("nsdns_ns"):
            copy_lines += [
                "NS NSDNS: {}".format(created["nsdns_ns"]),
                "Pub Key NSDNS: {}".format(created.get("nsdns_pubkey", "")),
                "Tipe NSDNS: HC",
            ]
        link_rows = "".join(
            '<span>{}</span><span class="credential" style="word-break:break-all">{}</span>'.format(label, escape(created[key]))
            for key, label in (("domain", "Host"), ("ns", "NS SlowDNS"), ("pubkey", "Pub Key"), ("nsdns_ns", "NS NSDNS"), ("nsdns_pubkey", "Pub Key NSDNS"), ("target", "Target"))
            if created.get(key)
        )
    elif proto == "hysteria":
        secret_label, secret_value = "Password", created.get("password", "")
        copy_lines = [
            "=== NS TUNNELING VIP - {} ===".format(proto_label),
            "Host: {}".format(created.get("domain", "")),
            "Username: {}".format(created["username"]),
            "Password: {}".format(created.get("password", "")),
            "Port: UDP 443 (QUIC) - ALPN h3",
            "Berakhir: {}".format(created["expires"]),
            "Batas IP: {}".format(created["ip_limit"]),
            "Kuota: {}".format(created["quota"]),
            "",
            "Link: {}".format(created.get("link", "")),
        ]
        link_rows = "".join(
            '<span>{}</span><span class="credential" style="word-break:break-all">{}</span>'.format(label, escape(created[key]))
            for key, label in (("domain", "Host"), ("link", "Link Hysteria2"))
            if created.get(key)
        )
    else:
        secret_label, secret_value = "UUID", created.get("uuid", "")
        copy_lines = [
            "=== NS TUNNELING VIP - {} ===".format(proto_label),
            "Host: {}".format(created.get("domain", "")),
            "Username: {}".format(created["username"]),
            "UUID: {}".format(created.get("uuid", "")),
            "Berakhir: {}".format(created["expires"]),
            "Batas IP: {}".format(created["ip_limit"]),
            "Kuota: {}".format(created["quota"]),
            "",
            "Link TLS: {}".format(created.get("link_tls", "")),
        ]
        if created.get("link_onering"):
            copy_lines.append("Link OneRing: {}".format(created["link_onering"]))
        if created.get("link_ntls"):
            copy_lines.append("Link NTLS: {}".format(created["link_ntls"]))
        if created.get("link_grpc"):
            copy_lines.append("Link gRPC: {}".format(created["link_grpc"]))
        if created.get("link_grpc_ntls"):
            copy_lines.append("Link gRPC NTLS: {}".format(created["link_grpc_ntls"]))
        link_rows = "".join(
            '<span>{}</span><span class="credential" style="word-break:break-all">{}</span>'.format(label, escape(created[key]))
            for key, label in (("domain", "Host"), ("link_tls", "Link TLS"), ("link_onering", "Link OneRing"), ("link_ntls", "Link NTLS"), ("link_grpc", "Link gRPC"), ("link_grpc_ntls", "Link gRPC NTLS"))
            if created.get(key)
        )
    copy_text = "\n".join(copy_lines)
    return """<section class="result"><h3>Akun berhasil dibuat</h3><div class="result-grid"><span>Jenis</span><span>{proto_label}</span><span>Username</span><span class="credential">{username}</span><span>{secret_label}</span><span class="credential">{secret}</span><span>Berakhir</span><span>{expires}</span><span>Batas IP</span><span>{ip_limit}</span><span>Kuota</span><span>{quota}</span>{link_rows}</div><p class="warning">Simpan detail ini sekarang. Kredensial tidak ditampilkan lagi setelah halaman ditutup.</p><label for="copytext" style="display:block;margin:14px 0 8px;font-size:12px;letter-spacing:.08em;color:#d6c594">SALIN AKUN</label><textarea id="copytext" readonly rows="9" style="width:100%;box-sizing:border-box;background:#0b0f16;color:#f3ead2;border:1px solid var(--line);border-radius:12px;padding:12px;font-family:monospace;font-size:12px">{copy_text}</textarea><div class="actions" style="margin-top:10px"><button type="button" onclick="var t=document.getElementById('copytext');t.focus();t.select();if(navigator.clipboard)navigator.clipboard.writeText(t.value);else document.execCommand('copy');this.textContent='Tersalin';">Salin semua</button><span class="quiet">Tempel di aplikasi klien atau kirim ke pengguna.</span></div></section>""".format(proto_label=escape(proto_label), username=escape(created["username"]), secret_label=escape(secret_label), secret=escape(secret_value), expires=escape(created["expires"]), ip_limit=escape(created["ip_limit"]), quota=escape(created["quota"]), link_rows=link_rows, copy_text=escape(copy_text))



def member_settings_fields(record=None):
    """Field pengaturan member (v56) untuk form tambah & ubah: tingkat,
    batas khusus, masa aktif, protokol, saldo. Kosong = pakai bawaan tingkat."""
    record = record or {}
    tier = record.get("tier", "biasa")
    limits = record.get("limits") or {}
    expires = record.get("expires") or 0
    try:
        exp_value = datetime.datetime.fromtimestamp(int(expires)).strftime("%Y-%m-%d") if expires else ""
    except (ValueError, TypeError, OSError):
        exp_value = ""
    protocols = record.get("protocols") or []
    balance = record.get("balance")
    balance_value = "" if balance is None else str(balance)
    proto_checks = ""
    for proto in ALL_PROTOCOLS:
        checked = " checked" if (not protocols or proto in protocols) else ""
        proto_checks += """<label style="display:inline-flex;gap:6px;align-items:center;margin-right:14px;font-size:13px"><input type="checkbox" name="member_proto_{proto}" value="1" style="width:auto;accent-color:#d9b66d"{checked}> {label}</label>""".format(proto=proto, label=proto.upper(), checked=checked)
    return """<div class="grid"><div class="field"><label for="member_tier">Tingkat member</label><select id="member_tier" name="member_tier" style="width:100%;box-sizing:border-box;padding:13px 14px;border-radius:12px;border:1px solid var(--line);background:#0b0f16;color:#f3ead2;font-size:14px"><option value="biasa"{sel_biasa}>Biasa (IP 2 · 3 akun · 1000 GB · 30 hari)</option><option value="vip"{sel_vip}>VIP (IP 5 · 10 akun · 5000 GB · 90 hari)</option></select></div><div class="field"><label for="member_expires">Masa aktif member (tanggal berakhir)</label><input id="member_expires" name="member_expires" type="date" value="{exp_value}"><span class="hint">Kosong = tanpa batas waktu.</span></div><div class="field"><label for="member_balance">Saldo / jatah akun</label><input id="member_balance" name="member_balance" type="number" min="0" value="{balance_value}" placeholder="Kosong = tanpa batas"><span class="hint">Berkurang 1 tiap buat akun.</span></div><div class="field"><label>Batas khusus (kosong = ikut tingkat)</label><div style="display:flex;gap:8px;flex-wrap:wrap"><input name="member_limit_ip" type="number" min="0" value="{lim_ip}" placeholder="IP" style="width:74px"><input name="member_limit_quota" type="number" min="0" value="{lim_quota}" placeholder="Kuota GB" style="width:96px"><input name="member_limit_days" type="number" min="0" value="{lim_days}" placeholder="Hari" style="width:74px"><input name="member_limit_max" type="number" min="0" value="{lim_max}" placeholder="Maks akun" style="width:96px"></div><span class="hint">Isi hanya yang ingin diubah dari bawaan tingkat.</span></div><div class="field full"><label>Protokol yang boleh dibuat</label><div>{proto_checks}</div><span class="hint">Semua dicentang = semua protokol boleh.</span></div></div>""".format(
        sel_biasa=" selected" if tier != "vip" else "", sel_vip=" selected" if tier == "vip" else "",
        exp_value=escape(exp_value), balance_value=escape(balance_value),
        lim_ip=escape(str(limits.get("ip") or "")), lim_quota=escape(str(limits.get("quota_gb") or "")),
        lim_days=escape(str(limits.get("days") or "")), lim_max=escape(str(limits.get("max_accounts") or "")),
        proto_checks=proto_checks)


def members_block(members, csrf):
    rows = ""
    for name in sorted(members):
        record = members.get(name) or {}
        suspended = bool(record.get("suspended"))
        status = "NONAKTIF" if suspended else "AKTIF"
        status_style = "color:#f87171" if suspended else "color:#4ade80"
        tier = record.get("tier", "biasa")
        tier_label = "VIP" if tier == "vip" else "BIASA"
        tier_style = "color:#f0d99d" if tier == "vip" else "color:#9aa4b5"
        eff = tier_defaults(tier)
        custom = record.get("limits") or {}
        for key in ("ip", "quota_gb", "days", "max_accounts"):
            if custom.get(key):
                try:
                    eff[key] = int(custom[key])
                except (TypeError, ValueError):
                    pass
        expires = record.get("expires") or 0
        try:
            exp_disp = datetime.datetime.fromtimestamp(int(expires)).strftime("%d %b %Y") if expires else "Tanpa batas"
        except (ValueError, TypeError, OSError):
            exp_disp = "Tanpa batas"
        protocols = record.get("protocols") or []
        proto_disp = ", ".join(p.upper() for p in protocols) if protocols else "Semua"
        balance = record.get("balance")
        balance_disp = "Tanpa batas" if balance is None else "{} akun".format(balance)
        if suspended:
            toggle_form = """<form method="post" action="/" style="margin:0" onsubmit="return confirm('Aktifkan kembali member ini?')"><input type="hidden" name="action" value="activate-member"><input type="hidden" name="member_username" value="{name}"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="padding:8px 12px;font-size:12px;border-radius:10px;background:rgba(74,222,128,.13);color:#4ade80;border:1px solid rgba(74,222,128,.4);box-shadow:none">Aktifkan</button></form>""".format(name=escape(name), csrf=escape(csrf))
        else:
            toggle_form = """<form method="post" action="/" style="margin:0" onsubmit="return confirm('Nonaktifkan member ini? Member tidak bisa login / membuat akun sampai diaktifkan lagi.')"><input type="hidden" name="action" value="suspend-member"><input type="hidden" name="member_username" value="{name}"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="padding:8px 12px;font-size:12px;border-radius:10px;background:rgba(248,113,113,.13);color:#f87171;border:1px solid rgba(248,113,113,.4);box-shadow:none">Nonaktifkan</button></form>""".format(name=escape(name), csrf=escape(csrf))
        rows += """<div style="border-top:1px solid var(--line);padding:12px 0"><div style="display:flex;gap:12px;flex-wrap:wrap;align-items:center"><div style="flex:1 1 140px"><b>{name}</b><div class="hint">MEMBER · <span style="{tier_style}">{tier_label}</span> · <span style="{status_style}">{status}</span></div><div class="hint">IP {ip} · {quota} GB · {days} hari · maks {maxacc} akun · Saldo: {balance}</div><div class="hint">Berakhir: {exp_disp} · Protokol: {proto_disp}</div></div>{toggle_form}<form method="post" action="/" style="margin:0" onsubmit="return confirm('Hapus member ini? Akun yang dibuat member ini tetap ada dan hanya bisa dikelola admin.')"><input type="hidden" name="action" value="delete-member"><input type="hidden" name="member_username" value="{name}"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" style="padding:8px 12px;font-size:12px;border-radius:10px;background:rgba(248,113,113,.13);color:#f87171;border:1px solid rgba(248,113,113,.4);box-shadow:none">Hapus</button></form></div><details style="margin-top:10px"><summary style="cursor:pointer;color:#d6c594;font-size:12px">Ubah pengaturan &amp; reset password</summary><div style="margin-top:12px"><form method="post" action="/" autocomplete="off"><input type="hidden" name="action" value="edit-member"><input type="hidden" name="member_username" value="{name}"><input type="hidden" name="csrf" value="{csrf}">{settings}<div class="actions"><button type="submit" style="padding:11px 18px;font-size:13px">Simpan pengaturan</button></div></form><form method="post" action="/" autocomplete="off" style="margin-top:10px"><input type="hidden" name="action" value="reset-member-password"><input type="hidden" name="member_username" value="{name}"><input type="hidden" name="csrf" value="{csrf}"><div class="grid"><div class="field"><label>Password baru member</label><input name="member_password" type="password" required maxlength="64" placeholder="Password baru" autocomplete="new-password"></div></div><div class="actions"><button type="submit" style="padding:11px 18px;font-size:13px">Reset password</button></div></form></div></details></div>""".format(name=escape(name), csrf=escape(csrf), status=status, status_style=status_style, tier_label=tier_label, tier_style=tier_style, toggle_form=toggle_form, ip=eff["ip"], quota=eff["quota_gb"], days=eff["days"], maxacc=eff["max_accounts"], balance=escape(balance_disp), exp_disp=escape(exp_disp), proto_disp=escape(proto_disp), settings=member_settings_fields(record))
    if not rows:
        rows = '<p class="card-note" style="padding:14px 0 4px">Belum ada member. Member hanya bisa membuat akun, tidak bisa menghapus atau mengubah akun.</p>'
    return """<section class="card"><div class="card-head"><div><h2>Member</h2><p class="card-note">Member login dengan username &amp; kata sandinya sendiri. Mereka hanya bisa membuat akun.</p></div><span class="tag">{total} MEMBER</span></div><form method="post" action="/" autocomplete="off" style="margin-bottom:6px"><input type="hidden" name="action" value="add-member"><input type="hidden" name="csrf" value="{csrf}"><div class="grid"><div class="field"><label for="member_username">Username member</label><input id="member_username" name="member_username" type="text" required minlength="2" maxlength="32" pattern="[A-Za-z_][A-Za-z0-9_-]{{1,31}}" placeholder="contoh: member01" autocomplete="off"></div><div class="field"><label for="member_password">Kata sandi member</label><input id="member_password" name="member_password" type="password" required maxlength="64" placeholder="Kata sandi untuk member ini" autocomplete="new-password"></div></div>{settings}<div class="actions"><button type="submit">Tambah member</button><span class="quiet">Member baru langsung bisa login.</span></div></form>{rows}</section>""".format(total=len(members), csrf=escape(csrf), rows=rows, settings=member_settings_fields())


def find_expired_accounts():
    """Cari akun kedaluwarsa langsung dari DB (v55). Tidak memakai
    fetch_accounts() karena do_list helper otomatis mem-purge akun
    kedaluwarsa saat listing, sehingga delete-expired tidak akan pernah
    menemukannya bila lewat sana."""
    etc = os.environ.get("NS_PORTAL_ETC", "/etc")
    today = datetime.date.today()
    expired = []
    ssh_db = os.path.join(etc, "ssh", ".ssh.db")
    try:
        with open(ssh_db, "r", encoding="utf-8") as handle:
            for line in handle:
                parts = line.split()
                if len(parts) < 8 or parts[0] != "#ssh#":
                    continue
                user = parts[1]
                disp = " ".join(parts[5:8])
                try:
                    exp_date = datetime.datetime.strptime(disp, "%d %b, %Y").date()
                except ValueError:
                    continue
                if exp_date < today:
                    expired.append(("ssh", user))
    except OSError:
        pass
    for proto in ("vless", "vmess", "trojan"):
        db = os.path.join(etc, proto, "." + proto + ".db")
        try:
            with open(db, "r", encoding="utf-8") as handle:
                for line in handle:
                    parts = line.split()
                    if len(parts) < 3 or parts[0] != "###":
                        continue
                    try:
                        exp_date = datetime.date.fromisoformat(parts[2])
                    except ValueError:
                        continue
                    if exp_date < today:
                        expired.append((proto, parts[1]))
        except OSError:
            pass
    # SS + Hysteria2: format DB sama ("### user exp ..."), lokasi beda.
    for proto, db in (("ss", os.path.join(etc, "shadowsocks", ".shadowsocks.db")),
                      ("hysteria", os.path.join(etc, "hysteria", ".hysteria.db"))):
        try:
            with open(db, "r", encoding="utf-8") as handle:
                for line in handle:
                    parts = line.split()
                    if len(parts) < 3 or parts[0] != "###":
                        continue
                    try:
                        exp_date = datetime.date.fromisoformat(parts[2])
                    except ValueError:
                        continue
                    if exp_date < today:
                        expired.append((proto, parts[1]))
        except OSError:
            pass
    # Akun terkunci (.locked): baris DB-nya pindah ke file locked saat
    # lock, jadi tanpa ini akun terkunci yang kedaluwarsa tidak pernah
    # ikut terhapus. Format: "@@DB@@ ### user exp ...".
    for proto, store in (("vless", os.path.join(etc, "vless", ".vless.locked")),
                         ("vmess", os.path.join(etc, "vmess", ".vmess.locked")),
                         ("trojan", os.path.join(etc, "trojan", ".trojan.locked")),
                         ("ss", os.path.join(etc, "shadowsocks", ".ss.locked")),
                         ("hysteria", os.path.join(etc, "hysteria", ".hysteria.locked"))):
        try:
            with open(store, "r", encoding="utf-8") as handle:
                for line in handle:
                    parts = line.split()
                    if len(parts) < 4 or parts[0] != "@@DB@@" or parts[1] != "###":
                        continue
                    if not USERNAME_RE.fullmatch(parts[2]):
                        continue
                    try:
                        exp_date = datetime.date.fromisoformat(parts[3])
                    except ValueError:
                        continue
                    if exp_date < today and (proto, parts[2]) not in expired:
                        expired.append((proto, parts[2]))
        except OSError:
            pass
    # Trial menit (v50): kedaluwarsa menurut registri menit, bukan tanggal
    # DB (DB-nya 1 hari) — tanpa ini delete-expired tidak pernah menghapus
    # trial yang menitnya sudah habis.
    seen = set(expired)
    trial_reg = os.path.join(etc, "ns-tunneling", "trial-expire")
    try:
        with open(trial_reg, "r", encoding="utf-8") as handle:
            for line in handle:
                parts = line.split()
                if len(parts) < 3 or parts[0] not in ALL_PROTOCOLS:
                    continue
                try:
                    exp_epoch = int(parts[2])
                except ValueError:
                    continue
                if exp_epoch <= int(time.time()):
                    key = (parts[0], parts[1])
                    if key not in seen:
                        seen.add(key)
                        expired.append(key)
    except OSError:
        pass
    return expired


def activity_block():
    """Log aktivitas member (v55, admin saja): 20 entri terbaru."""
    entries = load_activity()[-20:]
    if not entries:
        rows = '<p class="card-note" style="padding:14px 0 4px">Belum ada aktivitas member yang tercatat.</p>'
    else:
        rows = ""
        for e in reversed(entries):
            try:
                when = datetime.datetime.fromtimestamp(int(e.get("ts", 0))).strftime("%d %b %H:%M")
            except (ValueError, TypeError, OSError):
                when = "-"
            who = e.get("actor", "-")
            what = e.get("action", "-")
            target = (e.get("proto", "") + " " + e.get("user", "")).strip()
            detail = e.get("detail", "")
            rows += """<div style="border-top:1px solid var(--line);padding:10px 0;display:flex;gap:12px;flex-wrap:wrap;align-items:baseline"><span class="hint" style="min-width:96px">{when}</span><b>{who}</b><span>{what}</span><span class="credential">{target}</span><span class="hint">{detail}</span></div>""".format(when=escape(when), who=escape(who), what=escape(what), target=escape(target), detail=escape(detail))
    return """<section class="card"><div class="card-head"><div><h2>Log Aktivitas Member</h2><p class="card-note">Siapa membuat / memperpanjang akun apa, dan kapan. 100 entri terakhir disimpan.</p></div><span class="tag">AKTIVITAS</span></div>{rows}</section>""".format(rows=rows)


def dashboard_html(message="", error=False, created=None, username="", protocol="ssh", admin_username="admin", active_filter="all", panel=None, role="admin"):
    info = fetch_info()
    accounts = fetch_accounts()
    if role == "member":
        owners = load_owners()
        accounts = [a for a in accounts if owners.get(a["protocol"] + ":" + a["username"]) == admin_username]
    notice = '<div class="notice{}">{}</div>'.format("" if error else " ok", escape(message)) if message else ""
    result = account_result_block(created)
    if role == "member":
        limits = member_effective_limits(admin_username)
        ip_field = '<div class="field"><label for="ip_limit">Batas IP / perangkat</label><input id="ip_limit" name="ip_limit" type="number" min="0" max="{mx}" value="{mx}" required><span class="hint">Member: maksimal {mx} IP.</span></div>'.format(mx=limits["ip"])
        quota_field = '<div class="field full"><label for="quota_gb">Kuota data (GB)</label><input id="quota_gb" name="quota_gb" type="number" min="0" max="{mx}" value="{mx}" required><span class="hint">Member: maksimal {mx} GB.</span></div>'.format(mx=limits["quota_gb"])
        days_field = '<div class="field"><label for="days">Masa aktif (hari)</label><input id="days" name="days" type="number" min="1" max="{mx}" value="{mx}" required><span class="hint">Member: maksimal {mx} hari.</span></div>'.format(mx=limits["days"])
        trial_max = MEMBER_MAX_TRIAL_MINUTES
    else:
        ip_field = '<div class="field"><label for="ip_limit">Batas IP / perangkat</label><input id="ip_limit" name="ip_limit" type="number" min="0" value="1" required><span class="hint">0 berarti tanpa batas.</span></div>'
        quota_field = '<div class="field full"><label for="quota_gb">Kuota data (GB)</label><input id="quota_gb" name="quota_gb" type="number" min="0" value="0" required><span class="hint">0 berarti tanpa batas kuota.</span></div>'
        days_field = '<div class="field"><label for="days">Masa aktif (hari)</label><input id="days" name="days" type="number" min="1" max="365" value="30" required></div>'
        trial_max = TRIAL_MAX_MINUTES
    if role == "member":
        allowed_protos = member_allowed_protocols(admin_username)
    else:
        allowed_protos = set(ALL_PROTOCOLS)
    proto_labels = {"ssh": "SSH + OpenVPN", "slowdns": "SlowDNS (DNSTT)", "vless": "VLess", "vmess": "VMess", "trojan": "Trojan", "ss": "Shadowsocks", "hysteria": "Hysteria2 (QUIC/UDP)"}
    proto_options = "".join(
        '<option value="{p}"{sel}>{label}</option>'.format(p=p, sel=" selected" if protocol == p else "", label=proto_labels[p])
        for p in ALL_PROTOCOLS if p in allowed_protos
    )
    if role == "member":
        record = load_members().get(admin_username) or {}
        tier = record.get("tier", "biasa")
        tier_label = "VIP" if tier == "vip" else "Biasa"
        balance = member_balance(admin_username)
        balance_disp = "Tanpa batas" if balance is None else "{} akun".format(balance)
        expires = record.get("expires") or 0
        try:
            exp_disp = datetime.datetime.fromtimestamp(int(expires)).strftime("%d %b %Y") if expires else "Tanpa batas"
        except (ValueError, TypeError, OSError):
            exp_disp = "Tanpa batas"
        member_info_html = """<section class="card"><div class="card-head"><div><h2>Akun Member Kamu</h2><p class="card-note">Tingkat: <b>{tier}</b> · Saldo/jatah: <b>{balance}</b> · Masa aktif member: <b>{exp}</b></p></div><span class="tag">MEMBER {tier}</span></div><form method="post" action="/" autocomplete="off"><input type="hidden" name="action" value="change-password"><input type="hidden" name="csrf" value="{csrf}"><div class="grid"><div class="field"><label for="old_password">Password lama</label><input id="old_password" name="old_password" type="password" required maxlength="64" autocomplete="current-password"></div><div class="field"><label for="new_password">Password baru</label><input id="new_password" name="new_password" type="password" required maxlength="64" autocomplete="new-password"></div></div><div class="actions"><button type="submit">Ganti password</button><span class="quiet">Password portal kamu (bukan password akun VPN).</span></div></form></section>""".format(tier=escape(tier_label), balance=escape(balance_disp), exp=escape(exp_disp), csrf=escape(created["csrf"] if created else ""))
    else:
        member_info_html = ""
    # Skrip toggle trial dipisah dari template .format() (kurung kurawalnya
    # akan ditafsir sebagai placeholder bila ditulis langsung di template).
    trial_script = """<script>(function(){var t=document.getElementById('trial');var u=document.getElementById('username');var d=document.getElementById('days');var m=document.getElementById('trial_minutes');if(!t||!u||!d||!m)return;function sync(){if(t.checked){u.required=false;u.value='';u.placeholder='Otomatis: Trial-XXXX';d.disabled=true;m.disabled=false;}else{u.required=true;u.placeholder='contoh: member01';d.disabled=false;m.disabled=true;}}t.addEventListener('change',sync);sync();})();</script>"""
    content = brand_block() + """<section class="card"><div class="card-head"><div><h2>Buat akun baru</h2><p class="card-note">Akun ini dikelola bersama sistem SSH yang sudah ada.</p></div><span class="tag">MULTI PROTOKOL</span></div>{notice}<form method="post" action="/" autocomplete="off"><input type="hidden" name="action" value="create"><input type="hidden" name="csrf" value="{csrf}"><div class="grid"><div class="field full form-sec"><span class="form-sec-title">1 \u00b7 Identitas akun</span></div><div class="field full"><label for="protocol">Jenis akun</label><select id="protocol" name="protocol" style="width:100%;box-sizing:border-box;padding:14px 16px;border-radius:14px;border:1px solid var(--line);background:#0b0f16;color:#f3ead2;font-size:15px">{proto_options}</select><span class="hint">Untuk VLess, VMess, Trojan, dan Shadowsocks, kredensial berupa UUID yang dibuat otomatis dan link config tersedia setelah akun dibuat. Hysteria2 memakai password otomatis. SlowDNS memakai username/password yang sama seperti SSH, plus NS dan Public Key.</span></div><div class="field"><label for="username">Username</label><input id="username" name="username" type="text" required minlength="2" maxlength="32" pattern="[A-Za-z_][A-Za-z0-9_-]{{1,31}}" value="{username}" placeholder="contoh: member01" autocomplete="off"><span class="hint">Huruf, angka, garis bawah, atau tanda hubung.</span></div><div class="field"><label for="password">Password <span class="hint">(opsional)</span></label><input id="password" name="password" type="password" maxlength="64" placeholder="Kosongkan untuk dibuat otomatis" autocomplete="new-password"><span class="hint">Khusus akun SSH / SlowDNS; bebas, tidak harus 12 karakter.</span></div><div class="field full form-sec"><span class="form-sec-title">2 \u00b7 Masa aktif &amp; batas</span></div>{days_field}{ip_field}{quota_field}<div class="field full form-sec"><span class="form-sec-title">3 \u00b7 Trial (opsional)</span></div><div class="field full"><label><input type="checkbox" id="trial" name="trial" value="1" style="width:auto;accent-color:#d9b66d"> Akun trial — berlaku menit, username dibuat otomatis (Trial-XXXX)</label></div><div class="field"><label for="trial_minutes">Durasi trial (menit)</label><input id="trial_minutes" name="trial_minutes" type="number" min="1" max="{trial_max}" value="60" disabled><span class="hint">Maks {trial_max} menit. Hanya dipakai bila akun trial dicentang.</span></div></div><div class="actions"><button type="submit">Buat akun</button><span class="quiet">Buat satu akun per pengiriman.</span></div></form>{trial_script}{result}</section><div class="footer"><span>{footer_label}</span><span>Login otomatis berakhir setelah 30 menit tidak aktif.</span></div>""".format(notice=notice, csrf=escape(created["csrf"] if created else ""), username=escape(username), result=result, proto_options=proto_options, footer_label="NS TUNNELING VIP · ADMINISTRATOR ONLY" if role == "admin" else "NS TUNNELING VIP · MEMBER AREA", ip_field=ip_field, quota_field=quota_field, days_field=days_field, trial_script=trial_script, trial_max=trial_max)
    csrf_now = created["csrf"] if created else ""
    content = content.replace('<section class="card">', nav_block("dashboard", csrf_now) + header_block(info, csrf_now, role) + '<section class="card">', 1)
    panel_html = ""
    if panel:
        panel_html = account_result_block(panel) + yaml_block(panel)
    members_html = members_block(load_members(), csrf_now) if role == "admin" else ""
    activity_html = activity_block() if role == "admin" else ""
    portal_html = portal_status_block(csrf_now, portal_disabled()) if role == "admin" else ""
    content = content.replace('<div class="footer">', stats_block(info, accounts, role=role, member_count=len(load_members())) + panel_html + list_block(accounts, active_filter, csrf_now, role) + members_html + activity_html + portal_html + member_info_html + '<div class="footer">', 1)
    return page_shell(content)


def nav_block(active, csrf):
    dash = "nav-on" if active == "dashboard" else ""
    return """<div class="nav"><a href="/account/" class="nav-link {dash}">BUAT AKUN</a><form method="post" action="/" class="nav-logout"><input type="hidden" name="action" value="logout"><input type="hidden" name="csrf" value="{csrf}"><button type="submit" class="nav-link">Keluar</button></form></div>""".format(dash=dash, csrf=escape(csrf))


class PortalHandler(BaseHTTPRequestHandler):
    server_version = "NSTunnelingPortal"
    sys_version = ""

    def log_message(self, fmt, *args):
        # Do not write usernames, passwords, request targets, or client details to logs.
        return

    def _set_cookies(self, cookie):
        items = []
        def _add(value):
            if isinstance(value, (list, tuple)):
                for v in value:
                    _add(v)
            elif value:
                items.append(value)
        _add(cookie)
        _add(getattr(self, "_new_device_cookie", None))
        for item in items:
            self.send_header("Set-Cookie", item)

    def ensure_device(self):
        """ID perangkat (cookie) untuk batas pembuatan akun member v50.
        Bila belum ada, buat token acak dan tandai agar dikirim di respons."""
        raw = self.headers.get("Cookie", "")
        for item in raw.split(";"):
            name, sep, value = item.strip().partition("=")
            if sep and name == DEVICE_COOKIE and value:
                return value
        token = secrets.token_urlsafe(24)
        self._new_device_cookie = self._dual_cookie(DEVICE_COOKIE, token, DEVICE_MAX_AGE)
        return token

    def send_html(self, document, status=200, cookie=None):
        body = document.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store, max-age=0")
        self.send_header("Pragma", "no-cache")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'")
        if self.is_https():
            self.send_header("Strict-Transport-Security", "max-age=31536000")
        self._set_cookies(cookie)
        self.end_headers()
        self.wfile.write(body)

    def send_json(self, payload, status=200):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        # CORS: respons JSON API dipakai lintas origin oleh aplikasi
        # Tunneling SSH Xray (WebView Capacitor). Auth tetap lewat header
        # X-API-Key; header ini hanya mengizinkan browser membaca respons.
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Cache-Control", "no-store, max-age=0")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        if self.is_https():
            self.send_header("Strict-Transport-Security", "max-age=31536000")
        self.end_headers()
        self.wfile.write(body)

    def redirect(self, location="/", cookie=None):
        self.send_response(303)
        self.send_header("Location", location)
        self.send_header("Cache-Control", "no-store")
        self._set_cookies(cookie)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def client_ip(self):
        if self.client_address[0] not in ("127.0.0.1", "::1"):
            return str(self.client_address[0])
        candidate = self.headers.get("X-Forwarded-For", "").split(",", 1)[0].strip()
        try:
            return str(ipaddress.ip_address(candidate))
        except ValueError:
            return str(self.client_address[0])

    def is_https(self):
        # nginx menandai skema asli klien lewat X-NS-Scheme (di-set per
        # server block 1010=https / 1011=http, tidak bisa dipalsukan klien
        # karena proxy_set_header menimpa). Fallback X-Forwarded-Proto.
        scheme = self.headers.get("X-NS-Scheme", "").strip().lower()
        if scheme in ("http", "https"):
            return scheme == "https"
        return self.headers.get("X-Forwarded-Proto", "").split(",", 1)[0].strip().lower() == "https"

    def _cookie_flags(self):
        return "; Secure" if self.is_https() else ""

    def _dual_cookie(self, name, token, max_age):
        # Kirim DUA varian cookie nama sama: tanpa Secure dan dengan Secure.
        # Alasan: rantai proxy lama bisa menandai request HTTP sebagai https
        # (X-Forwarded-Proto https dari nginx 1010), sehingga cookie Secure
        # saja dibuang browser dan login loop. Browser menyimpan varian
        # non-Secure di HTTP, keduanya di HTTPS (token sama, get_session
        # menerima token ganda). Portal memang mendukung login HTTP.
        base = "{}={}; Path=/; Max-Age={}".format(name, token, max_age)
        # v82: satu varian saja. HTTPS -> Secure; HTTP -> tanpa Secure
        # (login HTTP tetap jalan, tapi cookie tidak bocor ganda).
        if self.is_https():
            return [base + "; Secure; HttpOnly; SameSite=Lax"]
        return [base + "; HttpOnly; SameSite=Lax"]

    def session_cookie(self, token):
        return self._dual_cookie("NSPORTALSESSION", token, SESSION_SECONDS)

    def remember_cookie(self, token):
        return self._dual_cookie("NSPORTALREMEMBER", token, REMEMBER_SECONDS)

    def get_session(self):
        raw = self.headers.get("Cookie", "")
        tokens = []
        remember = ""
        for item in raw.split(";"):
            name, sep, value = item.strip().partition("=")
            if sep and name == "NSPORTALSESSION":
                tokens.append(value)
            elif sep and name == "NSPORTALREMEMBER":
                remember = value
        now = time.time()
        with state_lock:
            for key in [key for key, value in sessions.items() if value["expires"] <= now]:
                sessions.pop(key, None)
            for token in tokens:
                session = sessions.get(token)
                if session:
                    session["expires"] = now + SESSION_SECONDS
                    return token, session
        if not remember:
            return "", None
        data = load_remember()
        try:
            digest = hashlib.sha256(remember.encode("ascii")).hexdigest()
        except (UnicodeEncodeError, ValueError):
            return "", None
        entry = data.get(digest)
        if not entry:
            return "", None
        try:
            config = load_config()
        except (OSError, ValueError, RuntimeError):
            return "", None
        role = entry.get("role", "admin")
        username = entry.get("username", "")
        if role == "member":
            record = load_members().get(username)
            current_hash = record.get("password_hash") if record else None
        else:
            current_hash = config.get("password_hash")
        member_blocked = role == "member" and bool(member_blocked_reason(username))
        if member_blocked or entry.get("expires", 0) <= now or not current_hash or entry.get("password_hash") != current_hash:
            with state_lock:
                data.pop(digest, None)
                save_remember(data)
            return "", None
        with state_lock:
            token = secrets.token_urlsafe(32)
            csrf = secrets.token_urlsafe(32)
            sessions[token] = {"csrf": csrf, "expires": now + SESSION_SECONDS, "admin_username": username or config.get("username", "admin"), "role": role, "username": username}
        return token, sessions[token]

    def read_form(self):
        if self.headers.get("Content-Type", "").split(";", 1)[0].strip().lower() != "application/x-www-form-urlencoded":
            return None
        try:
            size = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            return None
        if size < 0 or size > MAX_BODY:
            return None
        raw = self.rfile.read(size).decode("utf-8", errors="strict")
        return parse_qs(raw, keep_blank_values=True, max_num_fields=32)

    def do_OPTIONS(self):
        # Preflight CORS untuk POST /api/v1/accounts dari aplikasi
        # Tunneling SSH Xray (WebView Capacitor — origin berbeda, header
        # X-API-Key + Content-Type: application/json). Tanpa jawaban ini
        # browser memblokir fetch dan aplikasi hanya melihat "Failed to fetch".
        path = self.path.split("?", 1)[0]
        if path != "/api/v1/accounts":
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, X-API-Key")
        self.send_header("Access-Control-Max-Age", "86400")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        parts = urlsplit(self.path)
        path = parts.path
        if path == "/api/v1/accounts":
            self.send_json({"ok": False, "error": "Gunakan POST untuk membuat akun."}, 405)
            return
        if path not in ("/", "/account/", "/account"):
            self.send_html(page_shell(brand_block() + '<section class="card"><h1 style="font-size:32px">Page not found</h1><p class="desc">Halaman tidak ditemukan.</p><a class="button" href="/">Kembali</a></section>'), 404)
            return
        query = parse_qs(parts.query)
        active_filter = (query.get("proto", ["all"])[0] or "all").lower()
        if active_filter not in ("all", "ssh", "slowdns", "vless", "vmess", "trojan", "ss", "hysteria"):
            active_filter = "all"
        self.ensure_device()
        token, session = self.get_session()
        if session and session.get("role") == "member":
            blocked = member_blocked_reason(session.get("username", ""))
            if blocked:
                with state_lock:
                    sessions.pop(token, None)
                self.send_html(login_html(blocked), 401)
                return
        if session:
            if session.get("role") == "member" and portal_disabled():
                self.send_html(maintenance_html(session.get("csrf", "")), cookie=self.session_cookie(token))
            else:
                self.send_html(dashboard_html(created={"csrf": session["csrf"]}, admin_username=session.get("admin_username", "admin"), active_filter=active_filter, role=session.get("role", "admin")), cookie=self.session_cookie(token))
        else:
            self.send_html(login_html())

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        if path == "/api/v1/accounts":
            self.handle_api_create()
            return
        if path not in ("/", "/login", "/account/login", "/create", "/account/create", "/logout", "/account/logout"):
            self.send_html(login_html("Permintaan tidak dikenali."), 404)
            return
        try:
            form = self.read_form()
        except (UnicodeDecodeError, ValueError):
            form = None
        if form is None:
            self.send_html(login_html("Format permintaan tidak valid."), 400)
            return
        values = {key: fields[0] if fields else "" for key, fields in form.items()}
        action = values.get("action", "") if path == "/" else path.rsplit("/", 1)[-1]
        if action == "login":
            self.handle_login(values)
        elif action in ("create", "logout", "links", "renew", "delete", "reset-quota", "backup", "add-member", "delete-member", "suspend-member", "activate-member", "delete-expired", "edit-member", "reset-member-password", "change-password", "toggle-portal", "lock", "unlock", "kill", "passwd"):
            self.handle_authenticated(values, action)
        else:
            self.send_html(login_html("Permintaan tidak dikenali."), 404)

    def handle_api_create(self):
        """POST /api/v1/accounts — buat akun langsung ke VPS untuk aplikasi
        Tunneling SSH Xray (v1.1.0). Auth: header X-API-Key (field api_key di
        portal.json, dibuat update-portal-api.sh). Login web/session/CSRF
        tidak dipakai dan tidak berubah di sini."""
        try:
            config = load_config()
        except (OSError, ValueError, RuntimeError):
            self.send_json({"ok": False, "error": "Portal belum siap."}, 503)
            return
        api_key = config.get("api_key") or ""
        if not api_key:
            self.send_json({"ok": False, "error": "API key belum dibuat \u2014 jalankan update-portal-api.sh"}, 503)
            return
        supplied = self.headers.get("X-API-Key", "")
        try:
            key_ok = hmac.compare_digest(supplied.encode("ascii"), str(api_key).encode("ascii"))
        except (UnicodeEncodeError, ValueError):
            key_ok = False
        if not key_ok:
            self.send_json({"ok": False, "error": "API key tidak valid."}, 401)
            return
        if portal_disabled():
            self.send_json({"ok": False, "error": "Portal sedang dinonaktifkan."}, 503)
            return
        try:
            size = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            size = -1
        if size < 0 or size > MAX_BODY:
            self.send_json({"ok": False, "error": "Body terlalu besar (maks 8192 byte)."}, 413)
            return
        try:
            raw = self.rfile.read(size) if size > 0 else b""
            data = json.loads(raw.decode("utf-8")) if raw else {}
        except (ValueError, UnicodeDecodeError):
            self.send_json({"ok": False, "error": "Body harus JSON yang valid."}, 400)
            return
        if not isinstance(data, dict):
            self.send_json({"ok": False, "error": "Body harus objek JSON."}, 400)
            return

        def bad_int(value):
            if isinstance(value, bool) or not isinstance(value, int):
                return None
            return value

        protocol = str(data.get("protocol", "")).strip().lower()
        username = str(data.get("username", "")).strip().lower()
        password = data.get("password", "")
        days = bad_int(data.get("days", 30))
        ip_limit = bad_int(data.get("ip_limit", 0))
        quota_gb = bad_int(data.get("quota_gb", 0))
        error = ""
        if protocol not in ALL_PROTOCOLS:
            error = "Protocol tidak dikenal."
        elif not USERNAME_RE.fullmatch(username) or len(username) < 2:
            error = "Username harus 2-32 karakter: huruf kecil di awal, lalu huruf, angka, _ atau -."
        elif days is None or not 1 <= days <= 365:
            error = "Masa aktif harus antara 1 dan 365 hari."
        elif ip_limit is None or not 0 <= ip_limit <= ADMIN_MAX_IP:
            error = "Batas IP harus antara 0 dan {} (0 = tanpa batas).".format(ADMIN_MAX_IP)
        elif quota_gb is None or not 0 <= quota_gb <= ADMIN_MAX_QUOTA_GB:
            error = "Kuota harus antara 0 dan {} GB (0 = tanpa batas).".format(ADMIN_MAX_QUOTA_GB)
        elif not isinstance(password, str):
            error = "Password harus berupa teks."
        elif password and not ACCOUNT_PASSWORD_RE.fullmatch(password):
            error = "Password hanya boleh huruf, angka, dan karakter aman (!@#$%^&*._+-), maksimal 64 karakter."
        if error:
            self.send_json({"ok": False, "error": error}, 400)
            return
        if protocol in ("ssh", "slowdns") and not password:
            password = "".join(secrets.choice(ALLOWED_PASSWORD_CHARS) for _ in range(20))
        helper_input = (password + "\n") if protocol in ("ssh", "slowdns") else None
        result = run_helper_full([protocol, username, str(days), str(ip_limit), str(quota_gb)],
                                 input_text=helper_input)
        if result is None:
            self.send_json({"ok": False, "error": "Helper tidak dapat dijalankan (timeout atau sudo gagal)."}, 502)
            return
        returncode, stdout, stderr = result
        if returncode != 0:
            message = clean_helper_text(stderr) or "Akun tidak dibuat."
            status = 400 if "already exists" in message.lower() else 502
            self.send_json({"ok": False, "error": message}, status)
            return
        info = parse_kv(stdout)
        if protocol in ("ssh", "slowdns"):
            # Helper SSH/SlowDNS TIDAK mengembalikan password di outputnya
            # (hanya protocol/domain/expires) — secret = password yang
            # dikirim/dibuat API ini.
            secret = password
        elif protocol == "hysteria":
            secret = info.get("password", "")
        else:
            secret = info.get("uuid", "")
        if not secret:
            self.send_json({"ok": False, "error": "Helper tidak mengembalikan kredensial akun."}, 502)
            return
        links = {}
        if info.get("link_tls"):
            links["tls"] = info["link_tls"]
        if info.get("link_onering"):
            links["onering"] = info["link_onering"]
        if info.get("link_ntls"):
            links["ntls"] = info["link_ntls"]
        if info.get("link_grpc"):
            links["grpc"] = info["link_grpc"]
        if info.get("link"):
            links["link"] = info["link"]
        log_activity("api", "buat", protocol, username, "{} hari".format(days))
        self.send_json({"ok": True, "protocol": protocol, "username": username,
                        "secret": secret, "domain": info.get("domain", ""),
                        "expires": info.get("expires", ""), "links": links}, 200)

    def handle_login(self, values):
        now = time.time()
        ip = self.client_ip()
        with state_lock:
            for failed_ip, attempts in list(login_failures.items()):
                remaining = [stamp for stamp in attempts if now - stamp < LOGIN_WINDOW_SECONDS]
                if remaining:
                    login_failures[failed_ip] = remaining
                else:
                    login_failures.pop(failed_ip, None)
            recent = [stamp for stamp in login_failures.get(ip, []) if now - stamp < LOGIN_WINDOW_SECONDS]
            login_failures[ip] = recent
            blocked = len(recent) >= MAX_LOGIN_ATTEMPTS
        if blocked:
            self.send_html(login_html("Terlalu banyak percobaan. Coba lagi setelah 15 menit."), 429)
            return
        supplied_username = values.get("username", "").strip()
        supplied = values.get("password", "")
        try:
            config = load_config()
        except (OSError, ValueError, RuntimeError):
            # Tanpa ini, config rusak/hilang membuat thread handler mati
            # dan koneksi putus tanpa respons.
            self.send_html(login_html("Portal belum siap. Coba lagi nanti."), 500)
            return
        role = ""
        password_hash = ""
        member_record = None
        if supplied_username == config.get("username", "admin") and check_password(supplied, config["salt"], config["password_hash"], config["iterations"]):
            role = "admin"
            password_hash = config["password_hash"]
        else:
            record = load_members().get(supplied_username)
            if record and check_password(supplied, record.get("salt", ""), record.get("password_hash", ""), record.get("iterations", MEMBER_ITERATIONS)):
                role = "member"
                password_hash = record["password_hash"]
                member_record = record
        if not role:
            with state_lock:
                login_failures.setdefault(ip, []).append(now)
            self.send_html(login_html("Kata sandi tidak cocok."), 401)
            return
        if role == "member" and member_record and member_record.get("suspended"):
            self.send_html(login_html("Akun member ini sedang dinonaktifkan. Hubungi admin."), 401)
            return
        if role == "member" and member_is_expired(member_record):
            self.send_html(login_html("Masa aktif member ini sudah berakhir. Hubungi admin."), 401)
            return
        if role == "member" and portal_disabled():
            self.send_html(login_html("Portal web sedang dinonaktifkan oleh admin. Coba lagi nanti."), 401)
            return
        with state_lock:
            login_failures.pop(ip, None)
            token = secrets.token_urlsafe(32)
            csrf = secrets.token_urlsafe(32)
            sessions[token] = {"csrf": csrf, "expires": now + SESSION_SECONDS, "admin_username": supplied_username, "role": role, "username": supplied_username}
            remember_token = secrets.token_urlsafe(32)
            data = load_remember()
            data[hashlib.sha256(remember_token.encode("ascii")).hexdigest()] = {
                "username": supplied_username,
                "role": role,
                "expires": now + REMEMBER_SECONDS,
                "password_hash": password_hash,
            }
            save_remember(data)
        self.redirect(cookie=[self.session_cookie(token), self.remember_cookie(remember_token)])

    def handle_authenticated(self, values, action):
        token, session = self.get_session()
        if not session:
            self.redirect()
            return
        supplied_csrf = values.get("csrf", "")
        try:
            csrf_valid = hmac.compare_digest(supplied_csrf.encode("ascii"), session["csrf"].encode("ascii"))
        except UnicodeEncodeError:
            csrf_valid = False
        if not csrf_valid:
            doc = dashboard_html("Sesi tidak valid; muat ulang halaman dan coba lagi.", True, created={"csrf": session["csrf"]}, admin_username=session.get("admin_username", "admin"), role=session.get("role", "admin"))
            self.send_html(doc, 403, self.session_cookie(token))
            return
        role = session.get("role", "admin")
        if role == "member" and action != "logout":
            blocked = member_blocked_reason(session.get("username", ""))
            if blocked:
                with state_lock:
                    sessions.pop(token, None)
                self.send_html(login_html(blocked), 401)
                return
        if action == "toggle-portal":
            if role != "admin":
                doc = dashboard_html("Akses ditolak: hanya admin yang bisa mengaktifkan/menonaktifkan portal.", True, created={"csrf": session["csrf"]}, admin_username=session.get("admin_username", "admin"), role=role)
                self.send_html(doc, 403, self.session_cookie(token))
                return
            now_disabled = not portal_disabled()
            if set_portal_disabled(now_disabled):
                log_activity("admin", "nonaktifkan-portal" if now_disabled else "aktifkan-portal", "", "")
                session["csrf"] = secrets.token_urlsafe(32)
                msg = "Portal web berhasil dinonaktifkan. Member tidak bisa login atau membuat akun." if now_disabled else "Portal web berhasil diaktifkan kembali. Member bisa login dan membuat akun lagi."
                self.send_html(dashboard_html(msg, False, created={"csrf": session["csrf"]}, admin_username=session.get("admin_username", "admin"), role="admin"), cookie=self.session_cookie(token))
            else:
                session["csrf"] = secrets.token_urlsafe(32)
                self.send_html(dashboard_html("Gagal mengubah status portal web.", True, created={"csrf": session["csrf"]}, admin_username=session.get("admin_username", "admin"), role="admin"), cookie=self.session_cookie(token))
            return
        if role == "member" and portal_disabled() and action != "logout":
            self.send_html(maintenance_html(session["csrf"]), cookie=self.session_cookie(token))
            return
        if action in ("add-member", "delete-member", "suspend-member", "activate-member", "edit-member", "reset-member-password"):
            if role != "admin":
                doc = dashboard_html("Akses ditolak: hanya admin yang bisa mengelola member.", True, created={"csrf": session["csrf"]}, admin_username=session.get("admin_username", "admin"), role=role)
                self.send_html(doc, 403, self.session_cookie(token))
                return
            self.member_action(values, action, token, session)
            return
        if action == "change-password":
            self.change_own_password(values, token, session)
            return
        if role == "member" and action in ("delete", "reset-quota", "backup", "delete-expired", "lock", "unlock", "kill", "passwd"):
            doc = dashboard_html("Akses ditolak: member hanya bisa membuat akun.", True, created={"csrf": session["csrf"]}, admin_username=session.get("admin_username", "admin"), role=role)
            self.send_html(doc, 403, self.session_cookie(token))
            return
        if action == "logout":
            with state_lock:
                sessions.pop(token, None)
                raw = self.headers.get("Cookie", "")
                for item in raw.split(";"):
                    name, sep, value = item.strip().partition("=")
                    if sep and name == "NSPORTALREMEMBER" and value:
                        try:
                            data = load_remember()
                            data.pop(hashlib.sha256(value.encode("ascii")).hexdigest(), None)
                            save_remember(data)
                        except (UnicodeEncodeError, ValueError):
                            pass
            self.redirect(cookie=[
                self._dual_cookie("NSPORTALSESSION", "", 0),
                self._dual_cookie("NSPORTALREMEMBER", "", 0),
            ])
            return
        if action == "delete-expired":
            if role != "admin":
                doc = dashboard_html("Akses ditolak: hanya admin yang bisa menghapus akun kedaluwarsa.", True, created={"csrf": session["csrf"]}, admin_username=session.get("admin_username", "admin"), role=role)
                self.send_html(doc, 403, self.session_cookie(token))
                return
            self.delete_expired(token, session)
            return
        if action in ("links", "renew", "delete", "reset-quota", "backup", "lock", "unlock", "kill", "passwd"):
            self.account_action(values, action, token, session)
            return
        self.create_account(values, token, session)

    def send_bytes(self, data, content_type, disposition):
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Disposition", disposition)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(data)

    def parse_member_settings(self, values):
        """Baca pengaturan member dari form (v56): tingkat, batas khusus,
        masa aktif, protokol, saldo. Nilai kosong = pakai bawaan tingkat."""
        tier = values.get("member_tier", "biasa").strip().lower()
        if tier not in ("biasa", "vip"):
            tier = "biasa"
        limits = {}
        for key, field, cap in (("ip", "member_limit_ip", ADMIN_MAX_IP),
                                ("quota_gb", "member_limit_quota", ADMIN_MAX_QUOTA_GB),
                                ("days", "member_limit_days", 365),
                                ("max_accounts", "member_limit_max", 1000)):
            try:
                value = int(values.get(field, "") or 0)
            except ValueError:
                value = 0
            # Batas khusus tidak boleh melewati batas helper bash (aritmetika
            # meluber) — nilai lebih besar dipotong, bukan ditolak diam-diam.
            if value > 0:
                limits[key] = min(value, cap)
        expires = 0
        raw_exp = values.get("member_expires", "").strip()
        if raw_exp:
            try:
                expires = int(datetime.datetime.strptime(raw_exp, "%Y-%m-%d").replace(
                    tzinfo=datetime.timezone.utc).timestamp())
            except ValueError:
                expires = 0
        protocols = []
        for proto in ALL_PROTOCOLS:
            if values.get("member_proto_" + proto, "") in ("1", "on", "true", "yes"):
                protocols.append(proto)
        balance = None
        raw_bal = values.get("member_balance", "").strip()
        if raw_bal != "":
            try:
                balance = max(0, int(raw_bal))
            except ValueError:
                balance = None
        return {"tier": tier, "limits": limits, "expires": expires,
                "protocols": protocols, "balance": balance}

    def member_action(self, values, action, token, session):
        admin_username = session.get("admin_username", "admin")

        def render(message, error=False):
            session["csrf"] = secrets.token_urlsafe(32)
            self.send_html(dashboard_html(message, error, created={"csrf": session["csrf"]}, admin_username=admin_username, role="admin"), cookie=self.session_cookie(token))

        if action == "add-member":
            username = values.get("member_username", "").strip().lower()
            password = values.get("member_password", "")
            config = load_config()
            if not USERNAME_RE.fullmatch(username) or len(username) < 2:
                render("Username member harus 2-32 karakter: huruf kecil di awal, lalu huruf, angka, _ atau -.", True)
                return
            if username == config.get("username", "admin"):
                render("Username itu sudah dipakai admin.", True)
                return
            if not ACCOUNT_PASSWORD_RE.fullmatch(password):
                render("Password member hanya boleh huruf, angka, dan karakter aman (!@#$%^&*._+-), maksimal 64 karakter.", True)
                return
            members = load_members()
            if username in members:
                render("Member sudah ada.", True)
                return
            settings = self.parse_member_settings(values)
            salt = secrets.token_bytes(24)
            record = {"salt": salt.hex(), "password_hash": hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, MEMBER_ITERATIONS).hex(), "iterations": MEMBER_ITERATIONS, "created": int(time.time()),
                      "tier": settings["tier"], "limits": settings["limits"],
                      "expires": settings["expires"], "protocols": settings["protocols"],
                      "balance": settings["balance"]}
            members[username] = record
            save_members(members)
            render("Member {} berhasil ditambahkan dan langsung bisa login.".format(username))
            return
        if action == "edit-member":
            username = values.get("member_username", "").strip().lower()
            members = load_members()
            if username not in members:
                render("Member tidak ditemukan.", True)
                return
            settings = self.parse_member_settings(values)
            record = members[username]
            record["tier"] = settings["tier"]
            record["limits"] = settings["limits"]
            record["expires"] = settings["expires"]
            record["protocols"] = settings["protocols"]
            # Saldo: hanya diubah bila diisi (kosong = biarkan, agar tidak
            # menghapus sisa jatah secara tidak sengaja).
            if settings["balance"] is not None:
                record["balance"] = settings["balance"]
            members[username] = record
            save_members(members)
            log_activity("admin", "ubah-member", "", username)
            render("Pengaturan member {} berhasil disimpan.".format(username))
            return
        if action == "reset-member-password":
            username = values.get("member_username", "").strip().lower()
            password = values.get("member_password", "")
            members = load_members()
            if username not in members:
                render("Member tidak ditemukan.", True)
                return
            if not ACCOUNT_PASSWORD_RE.fullmatch(password):
                render("Password member hanya boleh huruf, angka, dan karakter aman (!@#$%^&*._+-), maksimal 64 karakter.", True)
                return
            salt = secrets.token_bytes(24)
            members[username]["salt"] = salt.hex()
            members[username]["password_hash"] = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, MEMBER_ITERATIONS).hex()
            members[username]["iterations"] = MEMBER_ITERATIONS
            save_members(members)
            # Cabut semua sesi "ingat saya" member itu (password berubah).
            data = load_remember()
            for digest in [d for d, e in data.items() if e.get("role") == "member" and e.get("username") == username]:
                data.pop(digest, None)
            save_remember(data)
            # Cabut juga sesi aktif member itu (lihat change_own_password).
            with state_lock:
                for tok in [t for t, s in sessions.items()
                            if s.get("username") == username and s.get("role") == "member"]:
                    sessions.pop(tok, None)
            log_activity("admin", "reset-password-member", "", username)
            render("Password member {} berhasil direset.".format(username))
            return
        if action in ("suspend-member", "activate-member"):
            username = values.get("member_username", "").strip().lower()
            members = load_members()
            if username not in members:
                render("Member tidak ditemukan.", True)
                return
            suspended = action == "suspend-member"
            members[username]["suspended"] = suspended
            save_members(members)
            log_activity("admin", "nonaktifkan-member" if suspended else "aktifkan-member", "", username)
            render("Member {} berhasil {}.".format(username, "dinonaktifkan" if suspended else "diaktifkan kembali"))
            return
        if action == "delete-member":
            username = values.get("member_username", "").strip().lower()
            members = load_members()
            if username not in members:
                render("Member tidak ditemukan.", True)
                return
            members.pop(username, None)
            save_members(members)
            owners = load_owners()
            for key in [key for key, value in owners.items() if value == username]:
                owners.pop(key, None)
            save_owners(owners)
            render("Member {} berhasil dihapus.".format(username))
            return

    def change_own_password(self, values, token, session):
        """Member ganti password portalnya sendiri (v56)."""
        username = session.get("username", "")
        role = session.get("role", "admin")

        def render(message, error=False):
            session["csrf"] = secrets.token_urlsafe(32)
            self.send_html(dashboard_html(message, error, created={"csrf": session["csrf"]}, admin_username=session.get("admin_username", "admin"), role=role), cookie=self.session_cookie(token))

        old = values.get("old_password", "")
        new = values.get("new_password", "")
        if role == "member":
            record = load_members().get(username) or {}
            if not check_password(old, record.get("salt", ""), record.get("password_hash", ""), record.get("iterations", MEMBER_ITERATIONS)):
                render("Password lama tidak cocok.", True)
                return
            if not ACCOUNT_PASSWORD_RE.fullmatch(new):
                render("Password baru hanya boleh huruf, angka, dan karakter aman (!@#$%^&*._+-), maksimal 64 karakter.", True)
                return
            salt = secrets.token_bytes(24)
            members = load_members()
            members[username]["salt"] = salt.hex()
            members[username]["password_hash"] = hashlib.pbkdf2_hmac("sha256", new.encode("utf-8"), salt, MEMBER_ITERATIONS).hex()
            members[username]["iterations"] = MEMBER_ITERATIONS
            save_members(members)
        else:
            config = load_config()
            if not check_password(old, config["salt"], config["password_hash"], config["iterations"]):
                render("Password lama tidak cocok.", True)
                return
            if not PASSWORD_RE.fullmatch(new):
                render("Password baru admin harus 12-64 karakter (huruf, angka, karakter aman).", True)
                return
            # Portal jalan sebagai www-data dan portal.json milik root:www-data
            # 0640 (tanpa hak tulis) — tulis langsung dari sini selalu gagal.
            # Pakai helper sudo yang memang disediakan untuk ini.
            try:
                completed = subprocess.run(
                    ["/usr/bin/sudo", "-n", "/usr/local/sbin/ns-tunneling-portal-update-auth"],
                    input=json.dumps({"current_password": old,
                                      "new_username": config.get("username", "admin"),
                                      "new_password": new}),
                    stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                    text=True, timeout=30, check=False,
                )
            except (OSError, subprocess.TimeoutExpired):
                completed = None
            if completed is None or completed.returncode != 0 or completed.stdout.strip() != "OK":
                render("Gagal mengganti password. Periksa apakah helper portal terpasang dengan benar.", True)
                return
        # Cabut token "ingat saya" lama agar password baru yang berlaku.
        data = load_remember()
        for digest in [d for d, e in data.items() if e.get("username") == username and e.get("role") == role]:
            data.pop(digest, None)
        save_remember(data)
        # Cabut juga sesi aktif (in-memory): token "ingat saya" saja tidak
        # cukup — sesi yang sudah login tetap berlaku sampai kedaluwarsa.
        with state_lock:
            for tok in [t for t, s in sessions.items()
                        if s.get("username") == username and s.get("role") == role]:
                sessions.pop(tok, None)
        render("Password berhasil diganti. Silakan login ulang dengan password baru.")

    def delete_expired(self, token, session):
        admin_username = session.get("admin_username", "admin")

        def render(message, error=False):
            session["csrf"] = secrets.token_urlsafe(32)
            self.send_html(dashboard_html(message, error, created={"csrf": session["csrf"]}, admin_username=admin_username, role="admin"), cookie=self.session_cookie(token))

        today = datetime.date.today()
        expired = find_expired_accounts()
        if not expired:
            render("Tidak ada akun kedaluwarsa yang perlu dihapus.")
            return
        ok, fail = 0, 0
        owners = load_owners()
        for proto, user in expired:
            if run_helper(["delete", proto, user]):
                ok += 1
                owners.pop(proto + ":" + user, None)
            else:
                fail += 1
        save_owners(owners)
        log_activity("admin", "hapus-kedaluwarsa-massal", "", "", "{} akun".format(ok))
        if fail:
            render("Berhasil menghapus {} akun kedaluwarsa; {} gagal dihapus.".format(ok, fail), True)
        else:
            render("Berhasil menghapus {} akun kedaluwarsa.".format(ok))

    def account_action(self, values, action, token, session):
        admin_username = session.get("admin_username", "admin")

        def render(message, error=False, panel=None):
            session["csrf"] = secrets.token_urlsafe(32)
            self.send_html(dashboard_html(message, error, created={"csrf": session["csrf"]}, panel=panel, admin_username=admin_username, role=session.get("role", "admin")), cookie=self.session_cookie(token))

        if action == "backup":
            try:
                completed = subprocess.run(
                    ["/usr/bin/sudo", "-n", "/usr/local/sbin/ns-tunneling-create-user", "backup"],
                    stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60, check=False,
                )
            except (OSError, subprocess.TimeoutExpired):
                completed = None
            if completed is None or completed.returncode != 0 or not completed.stdout:
                render("Backup gagal dibuat.", True)
                return
            self.send_bytes(completed.stdout, "application/gzip", 'attachment; filename="ns-tunneling-backup.tar.gz"')
            return

        proto = values.get("proto", "").strip().lower()
        user = values.get("username", "").strip()
        if proto not in ("ssh", "slowdns", "vless", "vmess", "trojan", "ss", "hysteria") or not USERNAME_RE.fullmatch(user):
            render("Permintaan tidak valid.", True)
            return

        if action == "links":
            if session.get("role") == "member":
                owners = load_owners()
                if owners.get(proto + ":" + user) != session.get("username"):
                    render("Akun ini bukan milikmu.", True)
                    return
            info_kv = parse_kv(run_helper(["links", proto, user]) or "")
            if not info_kv:
                render("Akun tidak ditemukan.", True)
                return
            row = next((a for a in fetch_accounts() if a["protocol"] == proto and a["username"] == user), {})
            panel = {"username": user, "protocol": proto,
                     "password": info_kv.get("password", ""), "uuid": info_kv.get("uuid", ""),
                     "domain": info_kv.get("domain", ""), "link_tls": info_kv.get("link_tls", ""),
                     "link_onering": info_kv.get("link_onering", ""),
                     "link_ntls": info_kv.get("link_ntls", ""), "link_grpc": info_kv.get("link_grpc", ""),
                     "link_grpc_ntls": info_kv.get("link_grpc_ntls", ""), "link": info_kv.get("link", ""),
                     "expires": info_kv.get("expires", ""),
                     "ns": info_kv.get("ns", ""), "pubkey": info_kv.get("pubkey", ""), "target": info_kv.get("target", ""),
                     "ip_limit": row.get("ip_limit_disp", "-"), "quota": row.get("quota_disp", "-"),
                     "csrf": session["csrf"]}
            render("Detail akun {}.".format(user), False, panel=panel)
            return

        if action == "renew":
            try:
                add = int(values.get("days", "30"))
            except ValueError:
                add = 0
            if not 1 <= add <= 365:
                render("Jumlah hari perpanjangan harus 1-365.", True)
                return
            if session.get("role") == "member":
                owners = load_owners()
                if owners.get(proto + ":" + user) != session.get("username"):
                    render("Akun ini bukan milikmu.", True)
                    return
                max_days = member_effective_limits(session.get("username", "")).get("days", MEMBER_MAX_DAYS)
                # Batasi TOTAL masa aktif (sisa + tambahan), bukan hanya
                # tambahan per klik — tanpa ini member bisa renew berulang
                # sampai bertahun-tahun.
                row = next((a for a in fetch_accounts()
                            if a["protocol"] == proto and a["username"] == user), None)
                remaining = 0
                if row:
                    try:
                        remaining = max(0, (datetime.date.fromisoformat(row["expires_iso"])
                                            - datetime.date.today()).days)
                    except (ValueError, KeyError):
                        remaining = 0
                allowed = max_days - remaining
                if allowed <= 0:
                    render("Total masa aktif akun ini sudah mencapai batas member ({} hari).".format(max_days), True)
                    return
                if add > allowed:
                    add = allowed
            info_kv = parse_kv(run_helper(["renew", proto, user, str(add)]) or "")
            if not info_kv:
                render("Perpanjangan gagal. Akun tidak ditemukan atau layanan bermasalah.", True)
                return
            if session.get("role") == "member":
                log_activity(session.get("username", ""), "perpanjang", proto, user, "+{} hari".format(add))
            render("Masa aktif {} diperpanjang sampai {}.".format(user, info_kv.get("expires", "")))
            return

        if action == "delete":
            if not run_helper(["delete", proto, user]):
                render("Penghapusan gagal. Akun tidak ditemukan atau layanan bermasalah.", True)
                return
            owners = load_owners()
            owners.pop(proto + ":" + user, None)
            save_owners(owners)
            render("Akun {} berhasil dihapus.".format(user))
            return

        if action == "reset-quota":
            if not run_helper(["reset-quota", proto, user]):
                render("Reset kuota gagal.", True)
                return
            render("Kuota {} berhasil direset.".format(user))
            return

        if action in ("lock", "unlock"):
            if session.get("role") != "admin":
                render("Akses ditolak: hanya admin yang bisa lock/unlock akun.", True)
                return
            if not run_helper([action, proto, user]):
                render("{} akun {} gagal. Akun tidak ditemukan atau layanan bermasalah.".format(
                    "Lock" if action == "lock" else "Unlock", user), True)
                return
            log_activity("admin", action, proto, user, "")
            render("Akun {} berhasil di-{}.".format(user, action))
            return

        if action == "kill":
            if session.get("role") != "admin":
                render("Akses ditolak: hanya admin yang bisa memutus sesi user.", True)
                return
            if proto not in ("ssh", "slowdns"):
                render("Kill sesi hanya untuk akun SSH/SlowDNS.", True)
                return
            if not run_helper(["kill", user]):
                render("Gagal memutus sesi {}. Akun tidak ditemukan.".format(user), True)
                return
            log_activity("admin", "kill", proto, user, "")
            render("Semua sesi {} diputus.".format(user))
            return

        if action == "passwd":
            if session.get("role") != "admin":
                render("Akses ditolak: hanya admin yang bisa mengganti password akun.", True)
                return
            if proto not in ("ssh", "slowdns", "hysteria"):
                render("Ganti password hanya untuk SSH/SlowDNS/Hysteria2.", True)
                return
            new_password = values.get("new_password", "")
            if not ACCOUNT_PASSWORD_RE.fullmatch(new_password or ""):
                render("Password hanya boleh huruf, angka, dan karakter aman (!@#$%^&*._+-), maksimal 64 karakter.", True)
                return
            result = run_helper_full(["passwd", proto, user], input_text=new_password + "\n")
            if not result or result[0] != 0:
                render("Ganti password {} gagal. Akun tidak ditemukan atau layanan bermasalah.".format(user), True)
                return
            log_activity("admin", "ganti-password", proto, user, "")
            render("Password {} berhasil diganti.".format(user))
            return

    def create_account(self, values, token, session):
        role = session.get("role", "admin")
        username = values.get("username", "").strip().lower()
        protocol = values.get("protocol", "ssh").strip().lower()
        days_text = values.get("days", "")
        ip_text = values.get("ip_limit", "")
        quota_text = values.get("quota_gb", "")
        password = values.get("password", "")
        is_trial = values.get("trial", "") in ("1", "on", "true", "yes")
        minutes_text = values.get("trial_minutes", "")
        error = ""
        if protocol not in ("ssh", "slowdns", "vless", "vmess", "trojan", "ss", "hysteria"):
            error = "Jenis akun tidak dikenal."
        if not is_trial and (not USERNAME_RE.fullmatch(username) or len(username) < 2):
            error = error or "Username harus 2-32 karakter: huruf kecil di awal, lalu huruf, angka, _ atau -."
        try:
            ip_limit = int(ip_text)
            quota = int(quota_text)
        except ValueError:
            ip_limit, quota = -1, -1
            error = error or "Batas IP dan kuota harus berupa angka."
        minutes = 0
        if is_trial:
            try:
                minutes = int(minutes_text)
            except ValueError:
                error = error or "Durasi trial harus berupa angka menit."
            if not error and not (TRIAL_MIN_MINUTES <= minutes <= TRIAL_MAX_MINUTES):
                error = "Durasi trial harus antara {} dan {} menit.".format(TRIAL_MIN_MINUTES, TRIAL_MAX_MINUTES)
            days = 1
        else:
            try:
                days = int(days_text)
            except ValueError:
                days = 0
                error = error or "Masa aktif harus berupa angka."
            if not error and not 1 <= days <= 365:
                error = "Masa aktif harus antara 1 dan 365 hari."
        if not error and ip_limit < 0:
            error = "Batas IP tidak boleh negatif."
        if not error and quota < 0:
            error = "Kuota tidak boleh negatif."
        # Batas atas admin: angka raksasa meluber di helper bash (kuota GB *
        # 1024^3 membungkus jadi negatif). Member dipotong ke batasnya
        # sendiri di bawah, jadi cek ini hanya untuk admin.
        if not error and role != "member" and ip_limit > ADMIN_MAX_IP:
            error = "Batas IP maksimal {} (isi 0 untuk tanpa batas).".format(ADMIN_MAX_IP)
        if not error and role != "member" and quota > ADMIN_MAX_QUOTA_GB:
            error = "Kuota maksimal {} GB (isi 0 untuk tanpa batas).".format(ADMIN_MAX_QUOTA_GB)
        if not error and password and not ACCOUNT_PASSWORD_RE.fullmatch(password):
            error = "Password hanya boleh huruf, angka, dan karakter aman (!@#$%^&*._+-), maksimal 64 karakter."
        if not error and not is_trial and protocol in ("ssh", "slowdns") and not password:
            password = "".join(secrets.choice(ALLOWED_PASSWORD_CHARS) for _ in range(20))
        # Batas member v50: IP maks 2, pembuatan maks 3 akun per IP/device.
        # v53: kuota data member maks 1000 GB (0 = tanpa batas ikut dikunci jadi 1000).
        # v55: masa aktif member maks 30 hari.
        # v56: batas efektif mengikuti tingkat (biasa/VIP) + batas khusus member;
        # masa aktif member, batas protokol, saldo/jatah akun, dan trial maks 60 menit.
        member_ip = ""
        member_device = ""
        member_limits = {}
        if not error and role == "member":
            member_name = session.get("username", "")
            record = load_members().get(member_name) or {}
            if member_is_expired(record):
                error = "Masa aktif member kamu sudah berakhir. Hubungi admin."
            elif protocol not in member_allowed_protocols(member_name):
                error = "Protokol {} tidak diizinkan untuk member kamu.".format(protocol.upper())
            else:
                balance = member_balance(member_name)
                if balance is not None and balance <= 0:
                    error = "Saldo/jatah akun kamu sudah habis. Hubungi admin untuk tambah jatah."
                else:
                    member_limits = member_effective_limits(member_name)
                    if is_trial and minutes > MEMBER_MAX_TRIAL_MINUTES:
                        minutes = MEMBER_MAX_TRIAL_MINUTES
                    if ip_limit == 0 or ip_limit > member_limits["ip"]:
                        ip_limit = member_limits["ip"]
                    if quota == 0 or quota > member_limits["quota_gb"]:
                        quota = member_limits["quota_gb"]
                    if not is_trial and days > member_limits["days"]:
                        days = member_limits["days"]
                    member_ip = self.client_ip()
                    member_device = self.ensure_device()
                    allowed, count = member_creation_allowed(member_ip, member_device, member_limits["max_accounts"])
                    if not allowed:
                        error = "Batas pembuatan tercapai: maksimal {} akun untuk IP atau perangkat ini (saat ini {} akun aktif).".format(member_limits["max_accounts"], count)
        if error:
            session["csrf"] = secrets.token_urlsafe(32)
            self.send_html(dashboard_html(error, True, created={"csrf": session["csrf"]}, username=username, protocol=protocol, admin_username=session.get("admin_username", "admin"), role=role), cookie=self.session_cookie(token))
            return
        try:
            if is_trial:
                helper_args = ["trial", protocol, str(minutes), str(ip_limit), str(quota)]
                helper_input = ""
            else:
                helper_args = [protocol, username, str(days), str(ip_limit), str(quota)]
                helper_input = (password + "\n") if protocol in ("ssh", "slowdns") else ""
            completed = subprocess.run(
                ["/usr/bin/sudo", "-n", "/usr/local/sbin/ns-tunneling-create-user"] + helper_args,
                input=helper_input,
                stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                text=True, timeout=30, check=False,
            )
        except (OSError, subprocess.TimeoutExpired):
            completed = None
        if completed is None or completed.returncode != 0:
            session["csrf"] = secrets.token_urlsafe(32)
            message = "Akun tidak dibuat. Periksa apakah username tersedia dan layanan portal terpasang dengan benar."
            self.send_html(dashboard_html(message, True, created={"csrf": session["csrf"]}, username=username, protocol=protocol, admin_username=session.get("admin_username", "admin"), role=role), cookie=self.session_cookie(token))
            return
        info = {}
        for line in completed.stdout.splitlines():
            if "=" in line:
                key, value = line.split("=", 1)
                info[key.strip()] = value.strip()
        expires = info.get("expires") or completed.stdout.strip() or "sesuai masa aktif"
        created_username = info.get("username", username)
        created_password = info.get("password", password)
        session["csrf"] = secrets.token_urlsafe(32)
        created = {"username": created_username, "protocol": protocol, "password": created_password, "uuid": info.get("uuid", ""), "domain": info.get("domain", ""), "link_tls": info.get("link_tls", ""), "link_onering": info.get("link_onering", ""), "link_ntls": info.get("link_ntls", ""), "link_grpc": info.get("link_grpc", ""), "link_grpc_ntls": info.get("link_grpc_ntls", ""), "link": info.get("link", ""), "ns": info.get("ns", ""), "pubkey": info.get("pubkey", ""), "target": info.get("target", ""), "expires": expires, "ip_limit": "Tanpa batas" if ip_limit == 0 else str(ip_limit), "quota": "Tanpa batas" if quota == 0 else "{} GB".format(quota), "trial_minutes": info.get("trial_minutes", ""), "csrf": session["csrf"]}
        if role == "member":
            owners = load_owners()
            owners["{}:{}".format(protocol, created_username)] = session.get("username", "")
            save_owners(owners)
            member_record_creation(member_ip, member_device, session.get("username", ""), protocol, created_username)
            log_activity(session.get("username", ""), "buat-trial" if is_trial else "buat", protocol, created_username, "{} menit".format(minutes) if is_trial else "{} hari".format(days))
            # Saldo/jatah akun (v56): kurangi 1 bila member punya batas saldo.
            if member_balance(session.get("username", "")) is not None:
                members = load_members()
                rec = members.get(session.get("username", "")) or {}
                try:
                    rec["balance"] = max(0, int(rec.get("balance") or 0) - 1)
                except (TypeError, ValueError):
                    rec["balance"] = 0
                members[session.get("username", "")] = rec
                save_members(members)
        self.send_html(dashboard_html("Akun siap digunakan.", False, created=created, protocol=protocol, admin_username=session.get("admin_username", "admin"), role=role), cookie=self.session_cookie(token))


def main():
    load_config()
    server = ThreadingHTTPServer((HOST, PORT), PortalHandler)
    server.daemon_threads = True
    server.serve_forever()


if __name__ == "__main__":
    main()
