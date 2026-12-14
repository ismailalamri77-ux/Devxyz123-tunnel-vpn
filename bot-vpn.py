#!/usr/bin/env python3
# ============================================================
#  Bot Telegram Akun VPN - DevXYZ123 Tunneling
#  Membuat akun SSH, VMess, VLESS, Trojan, WireGuard dari
#  Telegram. Hanya admin (ADMIN_ID) yang bisa memakai bot.
#  Config: /etc/vpn-bot.conf
#    BOT_TOKEN=123456:ABC...   (dari @BotFather)
#    ADMIN_ID=123456789        (ID Telegram kamu, cek di @userinfobot)
#    DOMAIN=vpn.domainkamu.com
#  Jalankan: systemctl start vpn-bot
# ============================================================
import base64
import json
import os
import secrets
import string
import subprocess
import sys
import time
import urllib.parse
import urllib.request
import uuid
from datetime import date, timedelta

CONFIG = "/etc/vpn-bot.conf"
XRAY_CONFIG = "/usr/local/etc/xray/config.json"
REGISTRY = "/root/akun-vpn-registry.txt"


def load_config():
    cfg = {}
    if os.path.exists(CONFIG):
        with open(CONFIG) as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    k, v = line.split("=", 1)
                    cfg[k.strip()] = v.strip()
    cfg.setdefault("BOT_TOKEN", os.environ.get("BOT_TOKEN", ""))
    cfg.setdefault("ADMIN_ID", os.environ.get("ADMIN_ID", ""))
    if not cfg.get("DOMAIN") and os.path.exists("/etc/vpn-domain"):
        cfg["DOMAIN"] = open("/etc/vpn-domain").read().strip()
    return cfg


CFG = load_config()
TOKEN = CFG.get("BOT_TOKEN", "")
ADMIN_ID = str(CFG.get("ADMIN_ID", ""))
DOMAIN = CFG.get("DOMAIN", "")
API = f"https://api.telegram.org/bot{TOKEN}"


def api(method, **params):
    data = urllib.parse.urlencode(params).encode()
    req = urllib.request.Request(f"{API}/{method}", data=data)
    with urllib.request.urlopen(req, timeout=35) as resp:
        return json.loads(resp.read().decode())


def send(chat_id, text):
    # Telegram membatasi 4096 karakter per pesan
    for i in range(0, len(text), 4000):
        api("sendMessage", chat_id=chat_id, text=text[i:i + 4000])


def rand_pass(n=12):
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(n))


def registry(line):
    with open(REGISTRY, "a") as f:
        f.write(line + "\n")
    os.chmod(REGISTRY, 0o600)


def add_xray_client(tag, client):
    with open(XRAY_CONFIG) as f:
        cfg = json.load(f)
    for inbound in cfg.get("inbounds", []):
        if inbound.get("tag") == tag:
            inbound.setdefault("settings", {}).setdefault("clients", []).append(client)
            break
    else:
        raise RuntimeError(f"Inbound {tag} tidak ditemukan di config Xray")
    with open(XRAY_CONFIG, "w") as f:
        json.dump(cfg, f, indent=2)
    subprocess.run(["systemctl", "restart", "xray"], check=False)


def expiry(days):
    return (date.today() + timedelta(days=days)).isoformat()


def create_ssh(name, days):
    password = rand_pass()
    exists = subprocess.run(["id", name], capture_output=True).returncode == 0
    if not exists:
        subprocess.run(["useradd", "-m", "-s", "/bin/false", name], check=True)
    subprocess.run(["chpasswd"], input=f"{name}:{password}\n", text=True, check=True)
    exp = expiry(days)
    subprocess.run(["chage", "-E", exp, name], check=False)
    registry(f"SSH | {name} | {password} | exp {exp} | {DOMAIN}:22/109/8880 | via bot")
    return (
        "AKUN SSH BERHASIL DIBUAT\n"
        f"Host          : {DOMAIN}\n"
        "Port SSH      : 22\n"
        "Port Dropbear : 109\n"
        "Port SSH-WS   : 8880 / 443 path /ssh-ws\n"
        f"Username      : {name}\n"
        f"Password      : {password}\n"
        f"Berlaku sampai: {exp}\n"
        f"Payload WS    : GET /ssh-ws HTTP/1.1[crlf]Host: {DOMAIN}[crlf]Upgrade: websocket[crlf][crlf]"
    )


def create_vmess(name, days):
    uid = str(uuid.uuid4())
    exp = expiry(days)
    add_xray_client("vmess-ws", {"id": uid, "alterId": 0, "email": name})
    payload = {
        "v": "2", "ps": name, "add": DOMAIN, "port": "443", "id": uid,
        "aid": "0", "scy": "auto", "net": "ws", "type": "none",
        "host": DOMAIN, "path": "/vmess", "tls": "tls", "sni": DOMAIN,
    }
    link = "vmess://" + base64.b64encode(json.dumps(payload).encode()).decode()
    registry(f"VMESS | {name} | {uid} | exp {exp} | {link} | via bot")
    return (
        "AKUN VMESS BERHASIL DIBUAT\n"
        f"Nama          : {name}\nHost          : {DOMAIN}\nPort          : 443\n"
        f"Path          : /vmess\nUUID          : {uid}\nBerlaku sampai: {exp}\nLink:\n{link}"
    )


def create_vless(name, days):
    uid = str(uuid.uuid4())
    exp = expiry(days)
    add_xray_client("vless-ws", {"id": uid, "email": name})
    link = (f"vless://{uid}@{DOMAIN}:443?encryption=none&security=tls&type=ws"
            f"&host={DOMAIN}&path=%2Fvless&sni={DOMAIN}#{name}")
    registry(f"VLESS | {name} | {uid} | exp {exp} | {link} | via bot")
    return (
        "AKUN VLESS BERHASIL DIBUAT\n"
        f"Nama          : {name}\nHost          : {DOMAIN}\nPort          : 443\n"
        f"Path          : /vless\nUUID          : {uid}\nBerlaku sampai: {exp}\nLink:\n{link}"
    )


def create_trojan(name, days):
    password = rand_pass(14)
    exp = expiry(days)
    add_xray_client("trojan-ws", {"password": password, "email": name})
    link = (f"trojan://{password}@{DOMAIN}:443?security=tls&type=ws"
            f"&host={DOMAIN}&path=%2Ftrojan&sni={DOMAIN}#{name}")
    registry(f"TROJAN | {name} | {password} | exp {exp} | {link} | via bot")
    return (
        "AKUN TROJAN BERHASIL DIBUAT\n"
        f"Nama          : {name}\nHost          : {DOMAIN}\nPort          : 443\n"
        f"Path          : /trojan\nPassword      : {password}\nBerlaku sampai: {exp}\nLink:\n{link}"
    )


def create_wireguard(name, days):
    if not os.path.exists("/etc/wireguard/server_public.key"):
        return "WireGuard belum terpasang. Jalankan install-vpn.sh dulu."
    priv = subprocess.check_output(["wg", "genkey"], text=True).strip()
    pub = subprocess.check_output(["wg", "pubkey"], input=priv, text=True).strip()
    conf = open("/etc/wireguard/wg0.conf").read()
    used = [int(x.split(".")[-1]) for x in
            __import__("re").findall(r"10\.8\.0\.\d+", conf)]
    ip = f"10.8.0.{(max(used) if used else 1) + 1}"
    server_pub = open("/etc/wireguard/server_public.key").read().strip()
    with open("/etc/wireguard/wg0.conf", "a") as f:
        f.write(f"\n# {name}\n[Peer]\nPublicKey = {pub}\nAllowedIPs = {ip}/32\n")
    client = (
        "[Interface]\n"
        f"PrivateKey = {priv}\nAddress = {ip}/32\nDNS = 1.1.1.1, 8.8.8.8\n\n"
        "[Peer]\n"
        f"PublicKey = {server_pub}\nEndpoint = {DOMAIN}:51820\n"
        "AllowedIPs = 0.0.0.0/0, ::/0\nPersistentKeepalive = 25\n"
    )
    path = f"/root/wireguard-{name}.conf"
    with open(path, "w") as f:
        f.write(client)
    os.chmod(path, 0o600)
    subprocess.run(["systemctl", "restart", "wg-quick@wg0"], check=False)
    registry(f"WIREGUARD | {name} | {ip} | file {path} | via bot")
    return (
        "AKUN WIREGUARD BERHASIL DIBUAT\n"
        f"Nama     : {name}\nEndpoint : {DOMAIN}:51820\nIP client: {ip}\n"
        f"File di VPS: {path}\n\nSalin config ini ke aplikasi WireGuard:\n{client}"
    )


HELP = """BOT AKUN VPN - DevXYZ123 Tunneling

Perintah:
1. /ssh nama hari        - buat akun SSH + WebSocket
2. /vmess nama hari      - buat akun VMess
3. /vless nama hari      - buat akun VLESS
4. /trojan nama hari     - buat akun Trojan
5. /wireguard nama hari  - buat akun WireGuard
6. /akun                 - lihat daftar akun
7. /status               - cek status layanan
8. /menu                 - tampilkan menu ini

Contoh: /vmess budi 30
Artinya buat akun VMess nama budi, masa aktif 30 hari."""


def handle(chat_id, text):
    parts = text.strip().split()
    if not parts:
        return
    cmd = parts[0].lower().split("@")[0]
    args = parts[1:]
    name = args[0] if args else ""
    try:
        days = int(args[1]) if len(args) > 1 else 30
    except ValueError:
        days = 30

    creators = {
        "/ssh": create_ssh,
        "/vmess": create_vmess,
        "/vless": create_vless,
        "/trojan": create_trojan,
        "/wireguard": create_wireguard,
        "/wg": create_wireguard,
    }
    try:
        if cmd in ("/start", "/menu", "/help"):
            send(chat_id, HELP)
        elif cmd in creators:
            if not name:
                send(chat_id, f"Format: {cmd} nama hari\nContoh: {cmd} budi 30")
            else:
                send(chat_id, creators[cmd](name, days))
        elif cmd == "/akun":
            if os.path.exists(REGISTRY) and os.path.getsize(REGISTRY):
                send(chat_id, "DAFTAR AKUN\n" + open(REGISTRY).read())
            else:
                send(chat_id, "Belum ada akun tercatat.")
        elif cmd == "/status":
            lines = []
            for svc in ("xray", "nginx", "ssh-ws", "dropbear", "wg-quick@wg0"):
                r = subprocess.run(["systemctl", "is-active", svc],
                                   capture_output=True, text=True)
                lines.append(f"{svc}: {r.stdout.strip() or 'tidak aktif'}")
            send(chat_id, "STATUS LAYANAN\n" + "\n".join(lines))
        else:
            send(chat_id, "Perintah tidak dikenal.\n\n" + HELP)
    except Exception as e:  # laporkan ke admin, jangan sampai bot mati
        send(chat_id, f"Gagal: {e}")


def main():
    if not TOKEN or not ADMIN_ID:
        print(f"Isi BOT_TOKEN dan ADMIN_ID di {CONFIG} dulu.", file=sys.stderr)
        sys.exit(1)
    print(f"Bot VPN berjalan untuk domain {DOMAIN}, admin {ADMIN_ID}", flush=True)
    offset = 0
    while True:
        try:
            result = api("getUpdates", offset=offset, timeout=30)
            for update in result.get("result", []):
                offset = update["update_id"] + 1
                msg = update.get("message") or {}
                chat_id = str((msg.get("chat") or {}).get("id", ""))
                text = msg.get("text", "")
                if not text:
                    continue
                if chat_id != ADMIN_ID:
                    send(chat_id, "Bot ini khusus admin pemilik VPS.")
                    continue
                handle(chat_id, text)
        except Exception as e:
            print(f"Error polling: {e}", flush=True)
            time.sleep(5)


if __name__ == "__main__":
    main()
