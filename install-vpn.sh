#!/usr/bin/env bash
# ============================================================
#  DevXYZ123 Tunneling - Script Install VPN All-in-One
#  SSH WebSocket | VMess | VLESS | Trojan | Shadowsocks
#  WireGuard | Cloudflare WARP | Nginx | SSL Let's Encrypt
#  Untuk VPS Debian 11/12 dan Ubuntu 20.04/22.04/24.04
#  Jalankan sebagai root di VPS milik sendiri.
# ============================================================
set -e

# ---------- Warna ----------
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC} $*"; }
warn()  { echo -e "${YELLOW}[PERINGATAN]${NC} $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# ---------- Cek root & OS ----------
[ "$(id -u)" -eq 0 ] || error "Jalankan script ini sebagai root: sudo bash install-vpn.sh"
. /etc/os-release
case "$ID" in
  debian|ubuntu) info "Sistem terdeteksi: $PRETTY_NAME" ;;
  *) error "Script ini hanya untuk Debian / Ubuntu. Sistem kamu: $PRETTY_NAME" ;;
esac

# ---------- Input ----------
# Bisa diisi lewat environment, contoh:
# DOMAIN=vpn.domainkamu.com EMAIL=kamu@email.com VPN_USER=pengguna VPN_PASS=rahasia bash install-vpn.sh
DOMAIN="${DOMAIN:-}"
EMAIL="${EMAIL:-}"
VPN_USER="${VPN_USER:-}"
VPN_PASS="${VPN_PASS:-}"
INSTALL_WARP="${INSTALL_WARP:-}"

if [ -z "$DOMAIN" ]; then
  read -rp "Domain VPS (sudah pointing ke IP VPS ini, contoh vpn.domainkamu.com): " DOMAIN
fi
[ -n "$DOMAIN" ] || error "Domain wajib diisi dan harus sudah pointing ke IP VPS ini."
if [ -z "$EMAIL" ]; then
  read -rp "Email untuk SSL Let's Encrypt: " EMAIL
fi
if [ -z "$VPN_USER" ]; then
  read -rp "Username akun VPN/SSH [vpnuser]: " VPN_USER
  VPN_USER="${VPN_USER:-vpnuser}"
fi
if [ -z "$VPN_PASS" ]; then
  read -rsp "Password akun VPN/SSH (kosongkan untuk dibuat otomatis): " VPN_PASS
  echo
  VPN_PASS="${VPN_PASS:-$(openssl rand -base64 12 | tr -dc 'A-Za-z0-9' | head -c 14)}"
fi
if [ -z "$INSTALL_WARP" ]; then
  read -rp "Pasang Cloudflare WARP juga? [Y/n]: " INSTALL_WARP
  INSTALL_WARP="${INSTALL_WARP:-y}"
fi
case "$INSTALL_WARP" in
  y|Y|yes|YES|ya|YA) INSTALL_WARP=1 ;;
  *) INSTALL_WARP=0 ;;
esac

UUID="$(cat /proc/sys/kernel/random/uuid)"
SS_PASS="$(openssl rand -base64 16 | tr -dc 'A-Za-z0-9' | head -c 20)"
TROJAN_PASS="$VPN_PASS"
WG_PORT=51820
SERVER_IP="$(curl -s4 ifconfig.me || hostname -I | awk '{print $1}')"

info "Domain      : $DOMAIN"
info "IP Server   : $SERVER_IP"
info "Username    : $VPN_USER"
info "UUID Xray   : $UUID"
echo

# ---------- Install paket dasar ----------
info "Memperbarui paket dan memasang kebutuhan dasar..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y curl wget nginx certbot python3-certbot-nginx \
  wireguard qrencode uuid-runtime jq openssl ufw iptables \
  dropbear python3

# ---------- Akun SSH ----------
info "Membuat akun SSH $VPN_USER ..."
if ! id "$VPN_USER" >/dev/null 2>&1; then
  useradd -m -s /bin/false "$VPN_USER"
fi
echo "$VPN_USER:$VPN_PASS" | chpasswd

# Dropbear di port 109 (SSH alternatif)
sed -i 's/^NO_START=.*/NO_START=0/' /etc/default/dropbear 2>/dev/null || true
sed -i 's/^DROPBEAR_PORT=.*/DROPBEAR_PORT=109/' /etc/default/dropbear 2>/dev/null || true
systemctl enable dropbear >/dev/null 2>&1 || true
systemctl restart dropbear || true

# ---------- SSH WebSocket (port 8880 -> Dropbear 109) ----------
info "Memasang SSH WebSocket di port 8880 ..."
cat > /usr/local/bin/ssh-ws.py <<'PYEOF'
#!/usr/bin/env python3
"""Proxy WebSocket sederhana: menerima HTTP Upgrade lalu meneruskan ke SSH/Dropbear."""
import socket, threading, sys

LISTEN = ("0.0.0.0", 8880)
TARGET = ("127.0.0.1", 109)
RESPONSE = (
    b"HTTP/1.1 101 Switching Protocols\r\n"
    b"Upgrade: websocket\r\n"
    b"Connection: Upgrade\r\n"
    b"Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n\r\n"
)

def pipe(src, dst):
    try:
        while True:
            data = src.recv(65536)
            if not data:
                break
            dst.sendall(data)
    except OSError:
        pass
    finally:
        for s in (src, dst):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass

def handle(client):
    try:
        request = b""
        while b"\r\n\r\n" not in request and len(request) < 65536:
            chunk = client.recv(4096)
            if not chunk:
                client.close(); return
            request += chunk
        target = socket.create_connection(TARGET, timeout=10)
        client.sendall(RESPONSE)
        threading.Thread(target=pipe, args=(client, target), daemon=True).start()
        pipe(target, client)
    except OSError:
        try:
            client.close()
        except OSError:
            pass

def main():
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind(LISTEN)
    server.listen(200)
    print(f"SSH WebSocket berjalan di {LISTEN[0]}:{LISTEN[1]} -> {TARGET[0]}:{TARGET[1]}", flush=True)
    while True:
        client, _ = server.accept()
        threading.Thread(target=handle, args=(client,), daemon=True).start()

if __name__ == "__main__":
    main()
PYEOF
chmod +x /usr/local/bin/ssh-ws.py

cat > /etc/systemd/system/ssh-ws.service <<'EOF'
[Unit]
Description=SSH WebSocket Proxy
After=network.target dropbear.service

[Service]
ExecStart=/usr/bin/python3 /usr/local/bin/ssh-ws.py
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable ssh-ws >/dev/null 2>&1 || true
systemctl restart ssh-ws

# ---------- Install Xray (VMess, VLESS, Trojan, Shadowsocks) ----------
info "Memasang Xray-core ..."
bash -c "$(curl -L https://github.com/XTLS/Xray-install/raw/main/install-release.sh)" @ install

mkdir -p /usr/local/etc/xray
cat > /usr/local/etc/xray/config.json <<EOF
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "vmess-ws",
      "listen": "127.0.0.1",
      "port": 10001,
      "protocol": "vmess",
      "settings": { "clients": [{ "id": "$UUID", "alterId": 0 }] },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/vmess" } }
    },
    {
      "tag": "vless-ws",
      "listen": "127.0.0.1",
      "port": 10002,
      "protocol": "vless",
      "settings": { "clients": [{ "id": "$UUID" }], "decryption": "none" },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/vless" } }
    },
    {
      "tag": "trojan-ws",
      "listen": "127.0.0.1",
      "port": 10003,
      "protocol": "trojan",
      "settings": { "clients": [{ "password": "$TROJAN_PASS" }] },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "/trojan" } }
    },
    {
      "tag": "shadowsocks",
      "listen": "0.0.0.0",
      "port": 8388,
      "protocol": "shadowsocks",
      "settings": { "method": "aes-256-gcm", "password": "$SS_PASS", "network": "tcp,udp" }
    }
  ],
  "outbounds": [
    { "tag": "direct", "protocol": "freedom" },
    { "tag": "blocked", "protocol": "blackhole" }
  ]
}
EOF
systemctl enable xray >/dev/null 2>&1 || true
systemctl restart xray

# ---------- Nginx reverse proxy WebSocket ----------
info "Mengatur Nginx untuk $DOMAIN ..."
cat > /etc/nginx/sites-available/vpn <<EOF
server {
    listen 80;
    server_name $DOMAIN;

    location /vmess {
        proxy_pass http://127.0.0.1:10001;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    }
    location /vless {
        proxy_pass http://127.0.0.1:10002;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    }
    location /trojan {
        proxy_pass http://127.0.0.1:10003;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    }
    location /ssh-ws {
        proxy_pass http://127.0.0.1:8880;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host \$host;
    }
    location / {
        return 200 "Server VPN $DOMAIN berjalan.\n";
        add_header Content-Type text/plain;
    }
}
EOF
ln -sf /etc/nginx/sites-available/vpn /etc/nginx/sites-enabled/vpn
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl restart nginx

# ---------- SSL Let's Encrypt ----------
if [ -n "$EMAIL" ]; then
  info "Meminta sertifikat SSL Let's Encrypt untuk $DOMAIN ..."
  if certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos -m "$EMAIL" --redirect; then
    info "SSL berhasil dipasang. VMess/VLESS/Trojan/SSH-WS kini bisa lewat port 443."
  else
    warn "SSL gagal. Pastikan domain $DOMAIN sudah pointing ke $SERVER_IP dan port 80 terbuka, lalu jalankan: certbot --nginx -d $DOMAIN"
  fi
else
  warn "Email kosong, SSL dilewati. Pasang nanti dengan: certbot --nginx -d $DOMAIN"
fi

# ---------- WireGuard ----------
info "Memasang WireGuard di port $WG_PORT ..."
mkdir -p /etc/wireguard
chmod 700 /etc/wireguard
if [ ! -f /etc/wireguard/server_private.key ]; then
  wg genkey | tee /etc/wireguard/server_private.key | wg pubkey > /etc/wireguard/server_public.key
  wg genkey | tee /etc/wireguard/client_private.key | wg pubkey > /etc/wireguard/client_public.key
  chmod 600 /etc/wireguard/*_private.key
fi
SERVER_PRIV="$(cat /etc/wireguard/server_private.key)"
SERVER_PUB="$(cat /etc/wireguard/server_public.key)"
CLIENT_PRIV="$(cat /etc/wireguard/client_private.key)"
CLIENT_PUB="$(cat /etc/wireguard/client_public.key)"
IFACE="$(ip route get 1.1.1.1 | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}')"

cat > /etc/wireguard/wg0.conf <<EOF
[Interface]
Address = 10.8.0.1/24
ListenPort = $WG_PORT
PrivateKey = $SERVER_PRIV
PostUp = iptables -A FORWARD -i wg0 -j ACCEPT; iptables -t nat -A POSTROUTING -o $IFACE -j MASQUERADE
PostDown = iptables -D FORWARD -i wg0 -j ACCEPT; iptables -t nat -D POSTROUTING -o $IFACE -j MASQUERADE

[Peer]
PublicKey = $CLIENT_PUB
AllowedIPs = 10.8.0.2/32
EOF
chmod 600 /etc/wireguard/wg0.conf

cat > /root/client-wireguard.conf <<EOF
[Interface]
PrivateKey = $CLIENT_PRIV
Address = 10.8.0.2/32
DNS = 1.1.1.1, 8.8.8.8

[Peer]
PublicKey = $SERVER_PUB
Endpoint = $DOMAIN:$WG_PORT
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = 25
EOF
chmod 600 /root/client-wireguard.conf

echo 'net.ipv4.ip_forward=1' > /etc/sysctl.d/99-vpn-forward.conf
sysctl -p /etc/sysctl.d/99-vpn-forward.conf >/dev/null
systemctl enable wg-quick@wg0 >/dev/null 2>&1 || true
systemctl restart wg-quick@wg0 || warn "WireGuard gagal start, cek: systemctl status wg-quick@wg0"

# ---------- Cloudflare WARP (wgcf) ----------
WARP_STATUS="Tidak dipasang"
if [ "$INSTALL_WARP" -eq 1 ]; then
  info "Memasang Cloudflare WARP dengan wgcf ..."
  case "$(uname -m)" in
    x86_64|amd64)  WGCF_ARCH="amd64" ;;
    aarch64|arm64) WGCF_ARCH="arm64" ;;
    armv7l)        WGCF_ARCH="armv7" ;;
    *)             WGCF_ARCH="" ;;
  esac
  if [ -z "$WGCF_ARCH" ]; then
    warn "Arsitektur $(uname -m) tidak didukung wgcf, WARP dilewati."
  else
    WGCF_VERSION="2.2.22"
    if curl -fsSL -o /usr/local/bin/wgcf \
      "https://github.com/ViRb3/wgcf/releases/download/v${WGCF_VERSION}/wgcf_${WGCF_VERSION}_linux_${WGCF_ARCH}"; then
      chmod +x /usr/local/bin/wgcf
      mkdir -p /etc/warp
      cd /etc/warp
      if [ ! -f wgcf-account.toml ]; then
        # Mendaftar akun WARP gratis; menyetujui ketentuan Cloudflare
        wgcf register --accept-tos || warn "Pendaftaran WARP gagal, coba lagi nanti: cd /etc/warp && wgcf register --accept-tos"
      fi
      if [ -f wgcf-account.toml ]; then
        wgcf generate || warn "Pembuatan profil WARP gagal, coba lagi: cd /etc/warp && wgcf generate"
      fi
      if [ -f /etc/warp/wgcf-profile.conf ]; then
        # Salin jadi interface WireGuard bernama warp.
        # Table = off supaya rute utama VPS tidak dibajak WARP;
        # aktifkan manual bila memang ingin semua trafik keluar lewat WARP.
        cp /etc/warp/wgcf-profile.conf /etc/wireguard/warp.conf
        sed -i '/^\[Interface\]/a Table = off\nMTU = 1280' /etc/wireguard/warp.conf
        chmod 600 /etc/wireguard/warp.conf /etc/warp/wgcf-account.toml
        cp /etc/wireguard/warp.conf /root/client-warp.conf
        chmod 600 /root/client-warp.conf
        WARP_STATUS="Terpasang, profil di /root/client-warp.conf dan /etc/wireguard/warp.conf"
        info "WARP terpasang. Profil WireGuard WARP: /root/client-warp.conf"
        info "Nyalakan interface WARP di VPS:  wg-quick up warp"
        info "Matikan lagi:                     wg-quick down warp"
        info "Cek IP setelah WARP aktif:        curl https://www.cloudflare.com/cdn-cgi/trace"
        warn "WARP tidak otomatis dinyalakan agar koneksi SSH dan VPN kamu tidak terputus."
      else
        warn "Profil WARP belum terbentuk. Ulangi manual: cd /etc/warp && wgcf register --accept-tos && wgcf generate"
      fi
      cd /root
    else
      warn "Unduh wgcf gagal, WARP dilewati. Cek koneksi VPS lalu ulangi script ini."
    fi
  fi
fi

# ---------- Firewall ----------
info "Membuka port firewall ..."
ufw allow 22/tcp    >/dev/null 2>&1 || true
ufw allow 80/tcp    >/dev/null 2>&1 || true
ufw allow 443/tcp   >/dev/null 2>&1 || true
ufw allow 109/tcp   >/dev/null 2>&1 || true
ufw allow 8880/tcp  >/dev/null 2>&1 || true
ufw allow 8388/tcp  >/dev/null 2>&1 || true
ufw allow 8388/udp  >/dev/null 2>&1 || true
ufw allow $WG_PORT/udp >/dev/null 2>&1 || true
ufw --force enable  >/dev/null 2>&1 || true

# ---------- Menu akun VPN (menu 1-19) ----------
info "Memasang menu akun VPN, jalankan dengan perintah: menu"
echo "$DOMAIN" > /etc/vpn-domain
cat > /usr/local/bin/menu <<'MENU_EOF'
#!/usr/bin/env bash
# ============================================================
#  Menu Akun VPN - DevXYZ123 Tunneling
#  Menu 1 sampai 19 untuk membuat dan mengelola akun VPS:
#  SSH, SSH WebSocket, VMess, VLESS, Trojan, Shadowsocks,
#  WireGuard, dan Cloudflare WARP.
#  Jalankan sebagai root: menu
# ============================================================

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'
XRAY_CONFIG="/usr/local/etc/xray/config.json"
REGISTRY="/root/akun-vpn-registry.txt"
DOMAIN_FILE="/etc/vpn-domain"

[ "$(id -u)" -eq 0 ] || { echo "Jalankan sebagai root: sudo menu"; exit 1; }
touch "$REGISTRY"; chmod 600 "$REGISTRY"

get_domain() {
  if [ -f "$DOMAIN_FILE" ]; then
    DOMAIN="$(cat "$DOMAIN_FILE")"
  else
    read -rp "Domain VPS (contoh vpn.domainkamu.com): " DOMAIN
    echo "$DOMAIN" > "$DOMAIN_FILE"
  fi
}

pause() { read -rp "Tekan Enter untuk kembali ke menu..." _; }

save_registry() { echo "$1" >> "$REGISTRY"; }

restart_xray() {
  if [ -f "$XRAY_CONFIG" ]; then
    systemctl restart xray && echo -e "${GREEN}Xray direstart.${NC}" || echo -e "${RED}Xray gagal restart, cek: systemctl status xray${NC}"
  else
    echo -e "${YELLOW}Config Xray belum ada. Jalankan install-vpn.sh dulu.${NC}"
  fi
}

add_xray_client() {
  # $1 = tag inbound, $2 = JSON client
  local tag="$1" client="$2" tmp
  tmp="$(mktemp)"
  if jq --arg tag "$tag" --argjson client "$client" \
    '(.inbounds[] | select(.tag == $tag) | .settings.clients) += [$client]' \
    "$XRAY_CONFIG" > "$tmp"; then
    mv "$tmp" "$XRAY_CONFIG"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

create_ssh() {
  get_domain
  read -rp "Username SSH: " user
  read -rp "Password SSH (kosongkan = otomatis): " pass
  pass="${pass:-$(openssl rand -base64 12 | tr -dc 'A-Za-z0-9' | head -c 12)}"
  read -rp "Masa aktif hari [30]: " days; days="${days:-30}"
  if id "$user" >/dev/null 2>&1; then echo -e "${YELLOW}User $user sudah ada, password diperbarui.${NC}"; else useradd -m -s /bin/false "$user"; fi
  echo "$user:$pass" | chpasswd
  chage -E "$(date -d "+$days days" +%Y-%m-%d)" "$user"
  local exp; exp="$(date -d "+$days days" +%Y-%m-%d)"
  echo
  echo "================ AKUN SSH ================"
  echo "Host          : $DOMAIN"
  echo "Port SSH      : 22"
  echo "Port Dropbear : 109"
  echo "Port SSH-WS   : 8880 / 443 path /ssh-ws"
  echo "Username      : $user"
  echo "Password      : $pass"
  echo "Berlaku sampai: $exp"
  echo "Payload WS    : GET /ssh-ws HTTP/1.1[crlf]Host: $DOMAIN[crlf]Upgrade: websocket[crlf][crlf]"
  echo "=========================================="
  save_registry "SSH | $user | $pass | exp $exp | $DOMAIN:22/109/8880"
}

create_vmess() {
  get_domain
  read -rp "Nama akun VMess: " name
  read -rp "Masa aktif hari [30]: " days; days="${days:-30}"
  local uuid exp json link
  uuid="$(cat /proc/sys/kernel/random/uuid)"
  exp="$(date -d "+$days days" +%Y-%m-%d)"
  add_xray_client "vmess-ws" "{\"id\":\"$uuid\",\"alterId\":0,\"email\":\"$name\"}" || { echo "Gagal menambah client VMess."; return; }
  restart_xray
  json="{\"v\":\"2\",\"ps\":\"$name\",\"add\":\"$DOMAIN\",\"port\":\"443\",\"id\":\"$uuid\",\"aid\":\"0\",\"scy\":\"auto\",\"net\":\"ws\",\"type\":\"none\",\"host\":\"$DOMAIN\",\"path\":\"/vmess\",\"tls\":\"tls\",\"sni\":\"$DOMAIN\"}"
  link="vmess://$(echo -n "$json" | base64 -w 0)"
  echo
  echo "================ AKUN VMESS ================"
  echo "Nama          : $name"
  echo "Host          : $DOMAIN"
  echo "Port          : 443"
  echo "Path          : /vmess"
  echo "UUID          : $uuid"
  echo "Berlaku sampai: $exp"
  echo "Link          : $link"
  echo "============================================"
  save_registry "VMESS | $name | $uuid | exp $exp | $link"
}

create_vless() {
  get_domain
  read -rp "Nama akun VLESS: " name
  read -rp "Masa aktif hari [30]: " days; days="${days:-30}"
  local uuid exp link
  uuid="$(cat /proc/sys/kernel/random/uuid)"
  exp="$(date -d "+$days days" +%Y-%m-%d)"
  add_xray_client "vless-ws" "{\"id\":\"$uuid\",\"email\":\"$name\"}" || { echo "Gagal menambah client VLESS."; return; }
  restart_xray
  link="vless://$uuid@$DOMAIN:443?encryption=none&security=tls&type=ws&host=$DOMAIN&path=%2Fvless&sni=$DOMAIN#$name"
  echo
  echo "================ AKUN VLESS ================"
  echo "Nama          : $name"
  echo "Host          : $DOMAIN"
  echo "Port          : 443"
  echo "Path          : /vless"
  echo "UUID          : $uuid"
  echo "Berlaku sampai: $exp"
  echo "Link          : $link"
  echo "============================================"
  save_registry "VLESS | $name | $uuid | exp $exp | $link"
}

create_trojan() {
  get_domain
  read -rp "Nama akun Trojan: " name
  read -rp "Password Trojan (kosongkan = otomatis): " pass
  pass="${pass:-$(openssl rand -base64 12 | tr -dc 'A-Za-z0-9' | head -c 14)}"
  read -rp "Masa aktif hari [30]: " days; days="${days:-30}"
  local exp link
  exp="$(date -d "+$days days" +%Y-%m-%d)"
  add_xray_client "trojan-ws" "{\"password\":\"$pass\",\"email\":\"$name\"}" || { echo "Gagal menambah client Trojan."; return; }
  restart_xray
  link="trojan://$pass@$DOMAIN:443?security=tls&type=ws&host=$DOMAIN&path=%2Ftrojan&sni=$DOMAIN#$name"
  echo
  echo "================ AKUN TROJAN ================"
  echo "Nama          : $name"
  echo "Host          : $DOMAIN"
  echo "Port          : 443"
  echo "Path          : /trojan"
  echo "Password      : $pass"
  echo "Berlaku sampai: $exp"
  echo "Link          : $link"
  echo "============================================="
  save_registry "TROJAN | $name | $pass | exp $exp | $link"
}

create_ss() {
  get_domain
  echo "Shadowsocks memakai satu password bersama dari install awal."
  echo "Lihat akunnya di: cat /root/akun-vpn.txt"
  grep -A3 "Shadowsocks" /root/akun-vpn.txt 2>/dev/null || echo "File /root/akun-vpn.txt belum ada, jalankan install-vpn.sh dulu."
}

create_wireguard() {
  get_domain
  read -rp "Nama akun WireGuard: " name
  if [ ! -f /etc/wireguard/server_public.key ]; then
    echo -e "${YELLOW}WireGuard belum terpasang. Jalankan install-vpn.sh dulu.${NC}"; return
  fi
  local priv pub last ip file server_pub
  priv="$(wg genkey)"; pub="$(echo "$priv" | wg pubkey)"
  last="$(grep -o '10\.8\.0\.[0-9]*' /etc/wireguard/wg0.conf | tail -1 | cut -d. -f4)"
  ip="10.8.0.$(( ${last:-1} + 1 ))"
  server_pub="$(cat /etc/wireguard/server_public.key)"
  cat >> /etc/wireguard/wg0.conf <<EOF

# $name
[Peer]
PublicKey = $pub
AllowedIPs = $ip/32
EOF
  file="/root/wireguard-$name.conf"
  cat > "$file" <<EOF
[Interface]
PrivateKey = $priv
Address = $ip/32
DNS = 1.1.1.1, 8.8.8.8

[Peer]
PublicKey = $server_pub
Endpoint = $DOMAIN:51820
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = 25
EOF
  chmod 600 "$file"
  systemctl restart wg-quick@wg0 || wg syncconf wg0 <(wg-quick strip wg0) || true
  echo
  echo "================ AKUN WIREGUARD ================"
  echo "Nama     : $name"
  echo "Endpoint : $DOMAIN:51820"
  echo "IP client: $ip"
  echo "File     : $file"
  echo "QR code  :"
  qrencode -t ansiutf8 < "$file" || true
  echo "================================================"
  save_registry "WIREGUARD | $name | $ip | file $file"
}

show_accounts() {
  echo "================ DAFTAR AKUN ================"
  if [ -s "$REGISTRY" ]; then cat -n "$REGISTRY"; else echo "Belum ada akun tercatat di $REGISTRY"; fi
  echo "============================================="
  echo "Ringkasan install awal: cat /root/akun-vpn.txt"
}

delete_ssh() {
  read -rp "Username SSH yang dihapus: " user
  if id "$user" >/dev/null 2>&1; then
    userdel -r "$user" 2>/dev/null || userdel "$user"
    sed -i "/^SSH | $user |/d" "$REGISTRY"
    echo -e "${GREEN}Akun SSH $user dihapus.${NC}"
  else
    echo -e "${YELLOW}User $user tidak ditemukan.${NC}"
  fi
}

check_services() {
  for svc in xray nginx ssh-ws dropbear wg-quick@wg0; do
    printf "%-16s : " "$svc"
    systemctl is-active "$svc" 2>/dev/null || echo "tidak aktif / belum terpasang"
  done
  echo
  ss -tulpn 2>/dev/null | grep -E ':(22|80|109|443|8388|8880|51820)\b' || true
}

restart_services() {
  systemctl restart xray nginx ssh-ws dropbear 2>/dev/null || true
  systemctl restart wg-quick@wg0 2>/dev/null || true
  echo -e "${GREEN}Semua layanan direstart.${NC}"
  check_services
}

warp_menu() {
  echo "1. Nyalakan WARP   : wg-quick up warp"
  echo "2. Matikan WARP    : wg-quick down warp"
  echo "3. Cek status WARP : wg show warp"
  echo "4. Cek IP keluar   : curl https://www.cloudflare.com/cdn-cgi/trace"
  read -rp "Pilih 1-4: " w
  case "$w" in
    1) wg-quick up warp ;;
    2) wg-quick down warp ;;
    3) wg show warp ;;
    4) curl -s https://www.cloudflare.com/cdn-cgi/trace ;;
    *) echo "Pilihan tidak dikenal." ;;
  esac
}


create_bot_telegram() {
  get_domain
  echo "Buat bot dulu di Telegram lewat @BotFather:"
  echo "1. Chat @BotFather, ketik /newbot"
  echo "2. Isi nama bot dan username bot berakhiran bot"
  echo "3. Salin token bot dari BotFather"
  echo "4. Cek ID Telegram kamu di @userinfobot"
  echo
  read -rp "Token bot dari @BotFather: " bot_token
  read -rp "ID Telegram admin (angka): " admin_id
  if [ -z "$bot_token" ] || [ -z "$admin_id" ]; then
    echo -e "${YELLOW}Token dan ID admin wajib diisi.${NC}"; return
  fi
  cat > /etc/vpn-bot.conf <<EOF
BOT_TOKEN=$bot_token
ADMIN_ID=$admin_id
DOMAIN=$DOMAIN
EOF
  chmod 600 /etc/vpn-bot.conf
  if [ ! -f /usr/local/bin/bot-vpn.py ]; then
    wget -O /usr/local/bin/bot-vpn.py https://raw.githubusercontent.com/ismailalamri77-ux/Scrip-VPN-Ismail/main/bot-vpn.py || true
  fi
  chmod +x /usr/local/bin/bot-vpn.py 2>/dev/null || true
  cat > /etc/systemd/system/vpn-bot.service <<'EOF'
[Unit]
Description=Bot Telegram Akun VPN
After=network.target

[Service]
ExecStart=/usr/bin/python3 /usr/local/bin/bot-vpn.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable vpn-bot >/dev/null 2>&1 || true
  systemctl restart vpn-bot
  sleep 2
  if systemctl is-active --quiet vpn-bot; then
    echo -e "${GREEN}Bot Telegram berjalan.${NC}"
    echo "Buka bot kamu di Telegram, ketik /menu"
    echo "Contoh buat akun: /vmess budi 30"
  else
    echo -e "${RED}Bot gagal jalan, cek: journalctl -u vpn-bot -n 30${NC}"
  fi
}


auto_reinstall_os() {
  echo -e "${RED}============================================================${NC}"
  echo -e "${RED}  PERINGATAN: AUTO REINSTALL OS MENGHAPUS SEMUA DATA VPS${NC}"
  echo -e "${RED}============================================================${NC}"
  echo "Semua akun VPN, file, dan pengaturan di VPS ini akan hilang."
  echo "Pastikan kamu sudah mencadangkan /root/akun-vpn.txt dan file penting."
  echo "Setelah reinstall, VPS kembali kosong dan install-vpn.sh harus"
  echo "dijalankan lagi dari awal. Domain harus tetap pointing ke IP VPS."
  echo
  echo "Pilih OS baru:"
  echo "  1. Debian 12"
  echo "  2. Debian 11"
  echo "  3. Ubuntu 24.04"
  echo "  4. Ubuntu 22.04"
  echo "  5. Ubuntu 20.04"
  echo "  6. Batal"
  read -rp "Pilih OS 1-6: " os_choice
  case "$os_choice" in
    1) os_name="debian"; os_ver="12" ;;
    2) os_name="debian"; os_ver="11" ;;
    3) os_name="ubuntu"; os_ver="24.04" ;;
    4) os_name="ubuntu"; os_ver="22.04" ;;
    5) os_name="ubuntu"; os_ver="20.04" ;;
    *) echo "Dibatalkan."; return ;;
  esac
  read -rsp "Password root baru setelah reinstall: " root_pass; echo
  read -rsp "Ulangi password root baru: " root_pass2; echo
  if [ -z "$root_pass" ] || [ "$root_pass" != "$root_pass2" ]; then
    echo -e "${RED}Password kosong atau tidak sama, dibatalkan.${NC}"; return
  fi
  echo
  echo "OS baru       : $os_name $os_ver"
  echo "Password root : (yang baru kamu isi)"
  read -rp "Ketik REINSTALL untuk melanjutkan, selain itu batal: " confirm
  if [ "$confirm" != "REINSTALL" ]; then
    echo "Dibatalkan, tidak ada yang diubah."; return
  fi
  echo "Mengunduh script reinstall..."
  if ! curl -fsSL -o /root/reinstall.sh https://raw.githubusercontent.com/bin456789/reinstall/main/reinstall.sh; then
    echo -e "${RED}Unduh reinstall.sh gagal, cek koneksi VPS.${NC}"; return
  fi
  chmod +x /root/reinstall.sh
  echo "Memulai auto reinstall $os_name $os_ver ..."
  echo "VPS akan restart dan proses berjalan 10-30 menit."
  echo "Setelah selesai, login SSH sebagai root dengan password baru, lalu jalankan:"
  echo "wget -O install-vpn.sh https://raw.githubusercontent.com/ismailalamri77-ux/Scrip-VPN-Ismail/main/install-vpn.sh && chmod +x install-vpn.sh && ./install-vpn.sh"
  bash /root/reinstall.sh "$os_name" "$os_ver" --password "$root_pass"
}


backup_menu() {
  mkdir -p /root/backup-vpn
  echo "================ MENU FILE BACKUP ================"
  echo "  1. Backup sekarang (akun, config Xray, WireGuard, WARP, bot, Nginx, SSL)"
  echo "  2. Lihat daftar file backup"
  echo "  3. Restore dari file backup"
  echo "  4. Hapus backup lama (sisakan 3 terbaru)"
  echo "  5. Kembali"
  echo "=================================================="
  read -rp "Pilih backup 1-5: " b
  case "$b" in
    1)
      local stamp file
      stamp="$(date +%Y%m%d-%H%M%S)"
      file="/root/backup-vpn/backup-vpn-$stamp.tar.gz"
      tar -czf "$file" --ignore-failed-read         /root/akun-vpn.txt /root/akun-vpn-registry.txt         /root/client-wireguard.conf /root/client-warp.conf /root/wireguard-*.conf         /etc/vpn-domain /etc/vpn-bot.conf         /usr/local/etc/xray/config.json         /etc/wireguard /etc/warp         /etc/nginx/sites-available/vpn         /etc/letsencrypt 2>/dev/null || true
      chmod 600 "$file"
      echo -e "${GREEN}Backup selesai:${NC} $file"
      ls -lh "$file"
      echo "Unduh file ini ke HP/komputer kamu, misalnya dengan aplikasi SFTP/Termux:"
      echo "scp root@DOMAIN_KAMU:$file ."
      echo "File backup berisi password, UUID, kunci WireGuard, dan token bot."
      echo "Jangan upload file backup ke GitHub Public."
      ;;
    2)
      echo "Daftar backup di /root/backup-vpn:"
      ls -lh /root/backup-vpn/ 2>/dev/null || echo "Belum ada backup."
      ;;
    3)
      echo "Daftar backup:"
      ls -1 /root/backup-vpn/*.tar.gz 2>/dev/null || { echo "Belum ada file backup."; return; }
      read -rp "Nama file backup yang direstore (contoh backup-vpn-20261214-220000.tar.gz): " name
      if [ ! -f "/root/backup-vpn/$name" ]; then
        echo -e "${RED}File /root/backup-vpn/$name tidak ditemukan.${NC}"; return
      fi
      echo -e "${YELLOW}Restore akan menimpa config akun dan VPN saat ini.${NC}"
      read -rp "Ketik RESTORE untuk melanjutkan, selain itu batal: " confirm
      if [ "$confirm" != "RESTORE" ]; then echo "Dibatalkan."; return; fi
      tar -xzf "/root/backup-vpn/$name" -C /
      systemctl restart xray nginx ssh-ws dropbear 2>/dev/null || true
      systemctl restart wg-quick@wg0 2>/dev/null || true
      systemctl restart vpn-bot 2>/dev/null || true
      echo -e "${GREEN}Restore selesai, layanan direstart.${NC}"
      ;;
    4)
      ls -t /root/backup-vpn/*.tar.gz 2>/dev/null | tail -n +4 | while read -r old; do
        rm -f "$old"; echo "Dihapus: $old"
      done
      echo "Backup lama dibersihkan, 3 terbaru disisakan."
      ls -lh /root/backup-vpn/ 2>/dev/null || true
      ;;
    *) echo "Kembali ke menu utama." ;;
  esac
}


install_udp_menu() {
  get_domain
  echo "================ MENU INSTALL UDP ================"
  echo "  1. Install BadVPN UDPGW (port 7100-7900, untuk SSH UDP)"
  echo "  2. Install Hysteria2 UDP (port 36712, password otomatis)"
  echo "  3. Install keduanya (BadVPN + Hysteria2)"
  echo "  4. Cek status UDP"
  echo "  5. Kembali"
  echo "=================================================="
  read -rp "Pilih UDP 1-5: " u
  case "$u" in
    1|3)
      echo "Memasang BadVPN UDPGW ..."
      export DEBIAN_FRONTEND=noninteractive
      apt-get update -y
      if apt-get install -y badvpn; then
        for port in 7100 7200 7300 7400 7500 7600 7700 7800 7900; do
          cat > /etc/systemd/system/badvpn-$port.service <<EOF
[Unit]
Description=BadVPN UDPGW port $port
After=network.target

[Service]
ExecStart=/usr/bin/badvpn-udpgw --listen-addr 127.0.0.1:$port --max-clients 500 --max-connections-for-client 10
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
          systemctl enable badvpn-$port >/dev/null 2>&1 || true
          systemctl restart badvpn-$port || true
        done
        systemctl daemon-reload
        echo -e "${GREEN}BadVPN UDPGW terpasang di port 7100-7900.${NC}"
        echo "Di aplikasi SSH/HTTP Custom, isi UDPGW: 127.0.0.1:7300"
        save_registry "UDPGW | BadVPN | port 7100-7900 | $DOMAIN"
      else
        echo -e "${RED}Paket badvpn tidak ditemukan di OS ini.${NC}"
      fi
      ;;&
    2|3)
      echo "Memasang Hysteria2 UDP ..."
      if curl -fsSL https://get.hy2.sh/ -o /tmp/hy2.sh && bash /tmp/hy2.sh; then
        local hy_pass
        hy_pass="$(openssl rand -base64 12 | tr -dc 'A-Za-z0-9' | head -c 14)"
        mkdir -p /etc/hysteria
        if [ -f "/etc/letsencrypt/live/$DOMAIN/fullchain.pem" ]; then
          cat > /etc/hysteria/config.yaml <<EOF
listen: :36712
tls:
  cert: /etc/letsencrypt/live/$DOMAIN/fullchain.pem
  key: /etc/letsencrypt/live/$DOMAIN/privkey.pem
auth:
  type: password
  password: $hy_pass
masquerade:
  type: proxy
  proxy:
    url: https://www.google.com
    rewriteHost: true
EOF
        else
          echo -e "${YELLOW}Sertifikat SSL $DOMAIN belum ada, Hysteria2 memakai sertifikat sementara.${NC}"
          openssl req -x509 -nodes -newkey rsa:2048 -days 365             -keyout /etc/hysteria/key.pem -out /etc/hysteria/cert.pem             -subj "/CN=$DOMAIN" >/dev/null 2>&1
          cat > /etc/hysteria/config.yaml <<EOF
listen: :36712
tls:
  cert: /etc/hysteria/cert.pem
  key: /etc/hysteria/key.pem
auth:
  type: password
  password: $hy_pass
masquerade:
  type: proxy
  proxy:
    url: https://www.google.com
    rewriteHost: true
EOF
        fi
        chmod 600 /etc/hysteria/config.yaml
        systemctl enable hysteria-server >/dev/null 2>&1 || true
        systemctl restart hysteria-server || true
        ufw allow 36712/udp >/dev/null 2>&1 || true
        local hy_link="hysteria2://$hy_pass@$DOMAIN:36712/?insecure=1&sni=$DOMAIN#Hysteria2-$DOMAIN"
        echo -e "${GREEN}Hysteria2 UDP terpasang di port 36712.${NC}"
        echo "Password : $hy_pass"
        echo "Link     : $hy_link"
        save_registry "HYSTERIA2 | $DOMAIN:36712 | $hy_pass | $hy_link"
      else
        echo -e "${RED}Install Hysteria2 gagal, cek koneksi VPS.${NC}"
      fi
      ;;
    4)
      echo "Status BadVPN UDPGW:"
      systemctl is-active badvpn-7300 2>/dev/null || echo "badvpn-7300 tidak aktif / belum terpasang"
      echo "Status Hysteria2:"
      systemctl is-active hysteria-server 2>/dev/null || echo "hysteria-server tidak aktif / belum terpasang"
      ss -ulnp 2>/dev/null | grep -E ':(36712|7100|7200|7300|7400|7500|7600|7700|7800|7900|51820)\b' || true
      ;;
    *) echo "Kembali ke menu utama." ;;
  esac
}

show_menu() {
  clear
  echo -e "${CYAN}============================================================${NC}"
  echo -e "${CYAN}        MENU AKUN VPN - DevXYZ123 Tunneling${NC}"
  echo -e "${CYAN}============================================================${NC}"
  echo "  1. Buat akun SSH + SSH WebSocket"
  echo "  2. Buat akun VMess WebSocket TLS"
  echo "  3. Buat akun VLESS WebSocket TLS"
  echo "  4. Buat akun Trojan WebSocket TLS"
  echo "  5. Lihat akun Shadowsocks"
  echo "  6. Buat akun WireGuard + QR code"
  echo "  7. Menu Cloudflare WARP"
  echo "  8. Lihat daftar semua akun"
  echo "  9. Hapus akun SSH"
  echo " 10. Cek status layanan dan port"
  echo " 11. Restart semua layanan"
  echo " 12. Lihat ringkasan akun install awal"
  echo " 13. Ganti domain VPS"
  echo " 14. Perbarui script menu dari GitHub"
  echo " 15. Buat / pasang Bot Telegram akun VPN"
  echo " 16. Auto reinstall OS VPS (HAPUS SEMUA DATA)"
  echo " 17. Menu file backup dan restore"
  echo " 18. Menu install UDP (BadVPN UDPGW + Hysteria2)"
  echo " 19. Keluar"
  echo -e "${CYAN}============================================================${NC}"
}

while true; do
  show_menu
  read -rp "Pilih menu 1-19: " choice
  echo
  case "$choice" in
    1) create_ssh ;;
    2) create_vmess ;;
    3) create_vless ;;
    4) create_trojan ;;
    5) create_ss ;;
    6) create_wireguard ;;
    7) warp_menu ;;
    8) show_accounts ;;
    9) delete_ssh ;;
    10) check_services ;;
    11) restart_services ;;
    12) cat /root/akun-vpn.txt 2>/dev/null || echo "Belum ada /root/akun-vpn.txt, jalankan install-vpn.sh dulu." ;;
    13) read -rp "Domain baru: " DOMAIN; echo "$DOMAIN" > "$DOMAIN_FILE"; echo "Domain diganti menjadi $DOMAIN" ;;
    14) wget -O /usr/local/bin/menu https://raw.githubusercontent.com/ismailalamri77-ux/Scrip-VPN-Ismail/main/menu-vpn.sh && chmod +x /usr/local/bin/menu && echo "Menu diperbarui, jalankan lagi: menu" ;;
    15) create_bot_telegram ;;
    16) auto_reinstall_os ;;
    17) backup_menu ;;
    18) install_udp_menu ;;
    19) echo "Sampai jumpa."; exit 0 ;;
    *) echo -e "${RED}Pilihan tidak dikenal, pilih 1-19.${NC}" ;;
  esac
  echo
  pause
done
MENU_EOF
chmod +x /usr/local/bin/menu
cp /usr/local/bin/menu /usr/local/bin/menu-vpn
chmod +x /usr/local/bin/menu-vpn

# ---------- Bot Telegram akun VPN ----------
info "Memasang Bot Telegram akun VPN (aktifkan lewat menu nomor 15) ..."
cat > /usr/local/bin/bot-vpn.py <<'BOT_EOF'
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
BOT_EOF
chmod +x /usr/local/bin/bot-vpn.py
cat > /etc/systemd/system/vpn-bot.service <<'EOF'
[Unit]
Description=Bot Telegram Akun VPN
After=network.target

[Service]
ExecStart=/usr/bin/python3 /usr/local/bin/bot-vpn.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
# Bot belum dinyalakan: token dan ID admin diisi lewat menu nomor 15,
# atau isi /etc/vpn-bot.conf lalu: systemctl enable --now vpn-bot

# ---------- Ringkasan akun & link ----------
VMESS_JSON="{\"v\":\"2\",\"ps\":\"VMess-$DOMAIN\",\"add\":\"$DOMAIN\",\"port\":\"443\",\"id\":\"$UUID\",\"aid\":\"0\",\"scy\":\"auto\",\"net\":\"ws\",\"type\":\"none\",\"host\":\"$DOMAIN\",\"path\":\"/vmess\",\"tls\":\"tls\",\"sni\":\"$DOMAIN\"}"
VMESS_LINK="vmess://$(echo -n "$VMESS_JSON" | base64 -w 0)"
VLESS_LINK="vless://$UUID@$DOMAIN:443?encryption=none&security=tls&type=ws&host=$DOMAIN&path=%2Fvless&sni=$DOMAIN#VLESS-$DOMAIN"
TROJAN_LINK="trojan://$TROJAN_PASS@$DOMAIN:443?security=tls&type=ws&host=$DOMAIN&path=%2Ftrojan&sni=$DOMAIN#Trojan-$DOMAIN"
SS_LINK="ss://$(echo -n "aes-256-gcm:$SS_PASS" | base64 -w 0)@$DOMAIN:8388#SS-$DOMAIN"

cat > /root/akun-vpn.txt <<EOF
============================================================
 DevXYZ123 Tunneling - AKUN VPN $DOMAIN
============================================================
IP Server        : $SERVER_IP
Domain           : $DOMAIN

SSH / Dropbear
  Host           : $DOMAIN
  Port SSH       : 22
  Port Dropbear  : 109
  Port SSH-WS    : 8880 (path /ssh-ws lewat 443 bila SSL aktif)
  Username       : $VPN_USER
  Password       : $VPN_PASS
  Payload WS     : GET /ssh-ws HTTP/1.1[crlf]Host: $DOMAIN[crlf]Upgrade: websocket[crlf][crlf]

VMess WebSocket TLS
  Port 443, Path /vmess, UUID $UUID
  $VMESS_LINK

VLESS WebSocket TLS
  Port 443, Path /vless, UUID $UUID
  $VLESS_LINK

Trojan WebSocket TLS
  Port 443, Path /trojan, Password $TROJAN_PASS
  $TROJAN_LINK

Shadowsocks
  Port 8388, Method aes-256-gcm, Password $SS_PASS
  $SS_LINK

WireGuard
  Port $WG_PORT/udp
  File client    : /root/client-wireguard.conf
  QR code        : qrencode -t ansiutf8 < /root/client-wireguard.conf

Cloudflare WARP
  Status         : $WARP_STATUS
  Nyalakan       : wg-quick up warp
  Matikan        : wg-quick down warp
  Cek status     : wg show warp
  Cek IP keluar  : curl https://www.cloudflare.com/cdn-cgi/trace

Menu akun VPN    : ketik menu  (menu 1-19: buat akun, Bot Telegram, auto reinstall OS, backup/restore, install UDP SSH/VMess/VLESS/Trojan/WireGuard, WARP, daftar akun)

Perintah cek layanan:
  systemctl status xray nginx ssh-ws wg-quick@wg0 dropbear
============================================================
EOF
chmod 600 /root/akun-vpn.txt

echo
info "============================================================"
info " INSTALL SELESAI"
info "============================================================"
cat /root/akun-vpn.txt
echo
warn "Simpan ringkasan akun di /root/akun-vpn.txt dan jangan bagikan password, UUID, serta kunci WireGuard ke publik."
info "QR WireGuard untuk aplikasi di HP:"
qrencode -t ansiutf8 < /root/client-wireguard.conf || true
