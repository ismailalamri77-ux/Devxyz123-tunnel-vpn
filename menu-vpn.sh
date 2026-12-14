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
    wget -O /usr/local/bin/bot-vpn.py https://raw.githubusercontent.com/ismailalamri77-ux/Devxyz123-tunnel-vpn/main/bot-vpn.py || true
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
  echo "wget -O install-vpn.sh https://raw.githubusercontent.com/ismailalamri77-ux/Devxyz123-tunnel-vpn/main/install-vpn.sh && chmod +x install-vpn.sh && ./install-vpn.sh"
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
    14) wget -O /usr/local/bin/menu https://raw.githubusercontent.com/ismailalamri77-ux/Devxyz123-tunnel-vpn/main/menu-vpn.sh && chmod +x /usr/local/bin/menu && echo "Menu diperbarui, jalankan lagi: menu" ;;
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
