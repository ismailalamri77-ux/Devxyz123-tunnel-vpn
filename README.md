# DevXYZ123 Tunneling - Script Install VPN All-in-One

Script install VPN untuk VPS milik sendiri, dalam Bahasa Indonesia.
Satu file `install-vpn.sh` memasang SSH WebSocket, VMess, VLESS, Trojan,
Shadowsocks, WireGuard, dan Cloudflare WARP, lengkap dengan Nginx,
SSL Let's Encrypt otomatis, menu akun 1-19, dan Bot Telegram.

Blog: https://devxyz123.blogspot.com/

## File di repository ini

- `install-vpn.sh` — script install utama, sudah berisi menu dan bot
- `menu-vpn.sh` — menu akun VPS, dipakai untuk pembaruan menu dari GitHub
- `bot-vpn.py` — Bot Telegram pembuat akun VPN
- `README.md` — penjelasan ini

## Protokol yang dipasang

| Protokol | Port / Path | Keterangan |
|---|---|---|
| SSH | 22 | OpenSSH bawaan VPS |
| Dropbear | 109 | SSH alternatif |
| SSH WebSocket | 8880, path `/ssh-ws` | Lewat Nginx port 443 bila SSL aktif |
| VMess WebSocket TLS | 443, path `/vmess` | Xray-core |
| VLESS WebSocket TLS | 443, path `/vless` | Xray-core |
| Trojan WebSocket TLS | 443, path `/trojan` | Xray-core |
| Shadowsocks | 8388 TCP/UDP | Method `aes-256-gcm` |
| WireGuard | 51820/udp | File client dan QR code untuk HP |
| Cloudflare WARP | WireGuard `warp` | Profil WARP lewat wgcf, dinyalakan manual |
| BadVPN UDPGW | 7100-7900 | Dipasang lewat menu 18, untuk SSH UDP |
| Hysteria2 UDP | 36712/udp | Dipasang lewat menu 18 |

## Syarat

- VPS Debian 11/12 atau Ubuntu 20.04/22.04/24.04
- Akses root lewat SSH
- Domain yang sudah pointing ke IP VPS, contoh `vpn.domainkamu.com`
- Port 80 dan 443 bebas, untuk SSL Let's Encrypt dan WebSocket TLS
- Port 22, 109, 8880, 8388, dan 51820/udp boleh dibuka di firewall VPS

## Cara pasang dari GitHub

```bash
wget -O install-vpn.sh https://raw.githubusercontent.com/ismailalamri77-ux/Devxyz123-tunnel-vpn/main/install-vpn.sh && chmod +x install-vpn.sh && ./install-vpn.sh
```

Script akan bertanya:

1. Domain VPS yang sudah pointing ke IP VPS ini
2. Email untuk SSL Let's Encrypt
3. Username akun VPN/SSH
4. Password akun VPN/SSH, kosongkan untuk dibuat otomatis
5. Pasang Cloudflare WARP juga atau tidak

## Cara pasang tanpa ditanya

```bash
DOMAIN=vpn.domainkamu.com \
EMAIL=kamu@email.com \
VPN_USER=pengguna \
VPN_PASS=passwordkamu \
INSTALL_WARP=1 \
bash install-vpn.sh
```

Ganti `vpn.domainkamu.com`, email, username, dan password dengan data kamu
sendiri. `INSTALL_WARP=1` memasang WARP, `INSTALL_WARP=0` melewatinya.

## Menu akun VPS

Setelah install selesai, ketik di VPS:

```bash
menu
```

Pilihannya:

1. Buat akun SSH + SSH WebSocket
2. Buat akun VMess WebSocket TLS
3. Buat akun VLESS WebSocket TLS
4. Buat akun Trojan WebSocket TLS
5. Lihat akun Shadowsocks
6. Buat akun WireGuard + QR code
7. Menu Cloudflare WARP
8. Lihat daftar semua akun
9. Hapus akun SSH
10. Cek status layanan dan port
11. Restart semua layanan
12. Lihat ringkasan akun install awal
13. Ganti domain VPS
14. Perbarui script menu dari GitHub
15. Buat / pasang Bot Telegram akun VPN
16. Auto reinstall OS VPS (HAPUS SEMUA DATA)
17. Menu file backup dan restore
18. Menu install UDP (BadVPN UDPGW + Hysteria2)
19. Keluar

## Bot Telegram

1. Di Telegram, chat `@BotFather`, ketik `/newbot`
2. Isi nama bot dan username bot berakhiran `bot`
3. Salin token bot dari BotFather
4. Cek ID Telegram kamu di `@userinfobot`
5. Di VPS ketik `menu`, pilih 15, tempel token bot dan ID admin
6. Buka bot kamu di Telegram, ketik `/menu`

Perintah bot: `/ssh nama hari`, `/vmess nama hari`, `/vless nama hari`,
`/trojan nama hari`, `/wireguard nama hari`, `/akun`, `/status`, `/menu`.
Bot hanya melayani ID Telegram admin. Token disimpan di VPS pada
`/etc/vpn-bot.conf` dengan izin 600. Jangan tempel token bot di GitHub Public.

## Backup, UDP, dan reinstall OS

- Menu 17 membuat file `backup-vpn-TANGGAL-JAM.tar.gz` di `/root/backup-vpn`.
  File backup berisi password, UUID, kunci WireGuard, dan token bot, jadi
  hanya untuk pemilik sendiri. Unduh lewat SFTP/Termux, jangan upload ke
  GitHub Public.
- Menu 18 memasang BadVPN UDPGW (di aplikasi SSH/HTTP Custom isi UDPGW
  `127.0.0.1:7300`) dan/atau Hysteria2 UDP port 36712/udp.
- Menu 16 auto reinstall OS menghapus semua data VPS. Backup dulu lewat
  menu 17, dan jangan jalankan di VPS yang masih dipakai pelanggan.

## Hasil install

Ringkasan akun disimpan di VPS pada file:

```text
/root/akun-vpn.txt
/root/client-wireguard.conf
/root/client-warp.conf
```

Isi ringkasannya:

- Host, port, username, dan password SSH / Dropbear / SSH WebSocket
- Payload SSH WebSocket siap salin
- Link `vmess://`, `vless://`, `trojan://`, dan `ss://` siap impor ke
  aplikasi seperti v2rayNG, NekoBox, atau Streisand
- File client WireGuard dan QR code untuk aplikasi WireGuard di HP
- Status dan perintah Cloudflare WARP

## Perintah sehari-hari

```bash
menu
cat /root/akun-vpn.txt
qrencode -t ansiutf8 < /root/client-wireguard.conf
systemctl status xray nginx ssh-ws wg-quick@wg0 dropbear
systemctl restart xray nginx ssh-ws dropbear
wg-quick up warp
wg show warp
wg-quick down warp
```

WARP tidak otomatis dinyalakan oleh script, dan profilnya memakai
`Table = off`, supaya rute utama VPS tidak dibajak. Nyalakan manual dengan
`wg-quick up warp` bila memang ingin trafik keluar lewat Cloudflare WARP.

## Keamanan

- Jangan tempel password, UUID, kunci pribadi WireGuard, akun WARP, token
  bot, atau file backup kamu di repository GitHub Public.
- Script ini berjalan sebagai root dan mengubah VPS. Baca isinya sebelum
  menjalankan, dan hanya jalankan di VPS milik kamu sendiri.
- Ganti password akun VPN secara berkala dan jangan bagikan ringkasan
  akun di `/root/akun-vpn.txt` ke publik.

## Catatan

- Script ini lolos cek sintaks, tetapi keberhasilan install di VPS sungguhan
  bergantung pada domain yang sudah pointing ke IP VPS, port 80/443 yang
  bebas, dan koneksi VPS ke GitHub, Let's Encrypt, serta Cloudflare.
- Masa aktif akun VMess/VLESS/Trojan tercatat di daftar akun, tetapi
  penghapusan otomatis saat masa aktif habis belum ada. Akun SSH memakai
  tanggal kedaluwarsa sistem, jadi otomatis tidak bisa login setelah habis.
- Bila SSL gagal, pastikan domain sudah pointing dan port 80 terbuka,
  lalu jalankan `certbot --nginx -d vpn.domainkamu.com`.
- Bila pendaftaran WARP gagal, ulangi manual dengan
  `cd /etc/warp && wgcf register --accept-tos && wgcf generate`.

## Lisensi

Untuk dipakai pada VPS pembeli / pemilik sendiri. Dilarang menjual kembali
script ini tanpa izin penulis.
