# DevXYZ123 Tunneling - Script Install VPN All-in-One

Script install VPN untuk VPS milik sendiri, dalam Bahasa Indonesia.
Satu file `install-vpn.sh` memasang SSH WebSocket, VMess, VLESS, Trojan,
Shadowsocks, WireGuard, dan Cloudflare WARP, lengkap dengan Nginx dan
SSL Let's Encrypt otomatis.

Blog: https://devxyz123.blogspot.com/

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

## Syarat

- VPS Debian 11/12 atau Ubuntu 20.04/22.04/24.04
- Akses root lewat SSH
- Domain yang sudah pointing ke IP VPS, contoh `vpn.domainkamu.com`
- Port 80 dan 443 bebas, untuk SSL Let's Encrypt dan WebSocket TLS
- Port 22, 109, 8880, 8388, dan 51820/udp boleh dibuka di firewall VPS

## Cara pasang dari GitHub

```bash
wget -O install-vpn.sh https://raw.githubusercontent.com/ismailalamri77-ux/Script-Install-VPN/main/install-vpn.sh
chmod +x install-vpn.sh
./install-vpn.sh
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
# Cek layanan
systemctl status xray nginx ssh-ws wg-quick@wg0 dropbear

# Restart layanan
systemctl restart xray nginx ssh-ws dropbear

# Lihat ringkasan akun
cat /root/akun-vpn.txt

# QR WireGuard untuk HP
qrencode -t ansiutf8 < /root/client-wireguard.conf

# Cloudflare WARP: nyalakan, cek, matikan
wg-quick up warp
wg show warp
curl https://www.cloudflare.com/cdn-cgi/trace
wg-quick down warp
```

WARP tidak otomatis dinyalakan oleh script, dan profilnya memakai
`Table = off`, supaya rute utama VPS tidak dibajak dan koneksi SSH serta
VPN tidak terputus saat install. Nyalakan manual dengan `wg-quick up warp`
bila memang ingin trafik keluar lewat Cloudflare WARP.

## Keamanan

- Jangan tempel password, UUID, kunci pribadi WireGuard, akun WARP, atau
  token kamu di repository GitHub Public, karena semua orang bisa
  membacanya.
- Script ini berjalan sebagai root dan mengubah VPS. Baca isinya sebelum
  menjalankan, dan hanya jalankan di VPS milik kamu sendiri.
- Sebelum menjalankan script dari GitHub milik orang lain, periksa dulu
  isinya. Script install VPN yang jahat bisa mengambil alih VPS kamu.
- Ganti password akun VPN secara berkala dan jangan bagikan ringkasan
  akun di `/root/akun-vpn.txt` ke publik.

## Catatan

- Script ini belum tentu berhasil di semua VPS. Keberhasilan install
  bergantung pada domain yang sudah pointing ke IP VPS, port 80/443 yang
  bebas, dan koneksi VPS ke GitHub, Let's Encrypt, serta Cloudflare.
- Bila SSL gagal, pastikan domain sudah pointing dan port 80 terbuka,
  lalu jalankan:

```bash
certbot --nginx -d vpn.domainkamu.com
```

- Bila pendaftaran WARP gagal, ulangi manual:

```bash
cd /etc/warp
wgcf register --accept-tos
wgcf generate
```

## Lisensi

Untuk dipakai pada VPS pembeli / pemilik sendiri. Dilarang menjual kembali
script ini tanpa izin penulis.
