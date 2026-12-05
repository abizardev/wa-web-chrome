# WhatsApp Web di VPS, diakses dari laptop kentang

Browser Chromium jalan di VPS. Laptop cuma nerima stream, jadi RAM dan CPU
laptop yang kepakai sepersekian dari buka WA Web lokal.

Grup, komunitas, channel, story, voice note, kirim file — semuanya jalan,
karena yang lu buka memang WhatsApp Web asli di dalam Chromium.

## Spesifikasi VPS

| | Minimum | Nyaman |
|---|---|---|
| vCPU | 2 | 2 |
| RAM | 2 GB | 4 GB |
| Disk | 20 GB | 20 GB |
| OS | Ubuntu 24.04 / Debian 12 | sama |
| Lokasi | Jakarta / Singapore | sama |

2 GB wajib pakai swap — `bootstrap.sh` bikin 2 GB swap otomatis.
Jangan pakai VPS 1 GB. Chromium + WA Web aja makan 700 MB–1,2 GB.

Kalau VPS-nya di Eropa/Amerika, latency 180 ms+, ngetik bakal berasa delay.

## 1. Siapkan VPS

```bash
scp -r wa-web-vps/ user@IP_VPS:~/
ssh user@IP_VPS
sudo bash ~/wa-web-vps/bootstrap.sh
```

Cek hasilnya:

```bash
docker --version        # harus keluar versi
swapon --show           # harus ada /swapfile 2G
```

## 2. Pasang config

```bash
sudo mkdir -p /opt/wa-web
sudo cp ~/wa-web-vps/docker-compose.yml ~/wa-web-vps/.env.example /opt/wa-web/
cd /opt/wa-web
sudo cp .env.example .env
sudo nano .env
```

Ganti `WA_PASS`. Ini login buat UI streaming-nya. Huruf dan angka saja.

## 3. Nyalakan

```bash
cd /opt/wa-web
sudo docker compose up -d
sudo docker logs -f wa-web
```

Pertama kali: pull image ~400 MB, boot 1–3 menit. Tunggu sampai log berhenti
di baris yang nyebut nginx/selkies siap. `Ctrl+C` aman, container tetap jalan.

Cek container hidup:

```bash
sudo docker ps --filter name=wa-web
```

`STATUS` harus `Up`, bukan `Restarting`.

## 4. Akses — pilih satu

### Opsi A: Tailscale (disarankan)

Nggak perlu domain, nggak buka port ke internet, tetap HTTPS valid (dan HTTPS
itu wajib — WebCodecs nggak jalan di HTTP biasa).

Di VPS:

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
sudo tailscale serve --bg http://127.0.0.1:3000
tailscale status | head -1
```

Baris terakhir ngasih hostname lu, bentuknya `vps-nama.xxx.ts.net`.
Buka `https://vps-nama.xxx.ts.net` di Firefox laptop.

Syarat: di panel admin Tailscale, HTTPS harus di-enable (DNS → Enable HTTPS).
Pasang Tailscale juga di laptop dan HP, login akun yang sama.

### Opsi B: Domain + Caddy

Butuh domain. A-record `wa.contoh.com` → IP VPS. Port 80 dan 443 kebuka.

```bash
cd /opt/wa-web
sudo cp ~/wa-web-vps/Caddyfile ~/wa-web-vps/docker-compose.caddy.yml .
sudo nano Caddyfile        # ganti wa.contoh.com
sudo docker compose -f docker-compose.yml -f docker-compose.caddy.yml up -d
sudo docker logs -f wa-caddy
```

Tunggu sampai Caddy dapat sertifikat (log bilang `certificate obtained`).
Buka `https://wa.contoh.com`.

Kalau mau auth lapisan luar, ikuti komentar di `Caddyfile`. Hash password:

```bash
docker exec -it wa-caddy caddy hash-password --plaintext 'passwordLu'
```

## 5. Scan QR

Browser bakal minta login (user/password dari `.env`), lalu munculkan
WhatsApp Web dengan QR.

Di HP: WhatsApp → Setelan → Perangkat tertaut → Tautkan perangkat → scan.

Selesai. Tunggu sync chat, grup, dan komunitas. Bisa makan 1–3 menit
tergantung jumlah chat.

Cek sesi kesimpen:

```bash
sudo docker compose restart
# tunggu 60 detik, refresh browser — harusnya nggak minta QR lagi
```

## Yang perlu lu tahu

**Sesi hidup di `./config`.** Itu profil Chromium. Kalau volume ini dihapus,
scan QR ulang. Backup:

```bash
sudo tar czf ~/wa-config-$(date +%F).tar.gz -C /opt/wa-web config
```

**Batas 4 perangkat tertaut.** VPS ini makan satu slot dari kuota WhatsApp lu.

**HP harus sesekali online.** Multi-device jalan tanpa HP sampai ~14 hari,
lewat itu perangkat tertaut putus dan perlu scan ulang.

**File yang lu download dari WA Web masuk ke disk VPS**, bukan laptop. Kalau
butuh, ambil lewat `scp`. Upload dari laptop ke WA Web jalan normal lewat
panel file di sidebar Selkies.

**Notifikasi** cuma muncul kalau tab kebuka. Biarin di workspace lain.

**Suara** — voice note keputar di laptop, tapi klik ikon speaker di sidebar
Selkies sekali buat ngasih izin audio ke tab.

**Update image:**

```bash
cd /opt/wa-web
sudo docker compose pull && sudo docker compose up -d
```

Profil Chromium nggak kesentuh, sesi WhatsApp aman.

## Kalau bermasalah

**Layar hitam, sidebar jalan.** WebSocket upgrade nggak lewat. Di Caddy harus
ada `flush_interval -1` dan timeout 1 jam. Di nginx: header `Upgrade`/`Connection`
plus `proxy_buffering off`.

**Halaman nggak kebuka sama sekali.** Cek container: `docker logs wa-web`.
Kalau ada `Restarting`, biasanya RAM habis — pastikan swap aktif:
`free -h` harus nunjukin baris Swap > 0.

**Login prompt muncul terus.** Password di `.env` mengandung karakter aneh.
Ganti jadi huruf+angka, lalu `docker compose up -d --force-recreate`.

**Berat / delay.** Cek beban VPS: `docker stats wa-web`. Kalau CPU nyentuh
100% terus, VPS-nya kurang vCPU, atau koneksi lu yang lambat — stream butuh
0,5–3 Mbps.

**Layar hitam tapi semua hijau.** Ini bug Wayland di baseimage. Tambahkan ke
`environment`:

```yaml
      WAYLAND_DISPLAY: "wayland-1"
      SELKIES_WAYLAND_SOCKET_INDEX: "1"
```

lalu `docker compose up -d --force-recreate`.

## Keamanan

Image ini ngasih desktop penuh plus terminal dengan sudo tanpa password.
Siapa pun yang bisa buka UI-nya, dia punya root di VPS itu. Makanya port 3000
di-bind ke loopback, bukan `0.0.0.0`. Jangan pernah ubah jadi `3000:3000`
polos, dan jangan buka port itu di firewall.
