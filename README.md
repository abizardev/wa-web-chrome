# WhatsApp Web di VPS, diakses dari laptop kentang

Chromium jalan di VPS. Laptop cuma nerima stream video, jadi RAM dan CPU laptop
yang kepakai sepersekian dari buka WA Web lokal.

Grup, komunitas, channel, story, voice note, kirim file — semuanya jalan,
karena yang lu buka memang WhatsApp Web asli di dalam Chromium, bukan
reimplementasi API.

## Status deploy ini

| | |
|---|---|
| URL | `https://wa.lebihbaik.eu.cc` |
| Lokasi | `/home/uchita/wa-web-vps` |
| Container | `wa-web` (`restart: unless-stopped`) |
| Auth | **tidak ada** — sengaja, sesuai permintaan |
| Origin | `127.0.0.1:3000`, tidak pernah `0.0.0.0` |

Alur: browser laptop → Cloudflare (TLS + WebSocket) → `cloudflared` (systemd,
user `uchita`) → `127.0.0.1:3000` (nginx di container) → Selkies → labwc +
Chromium.

Port 443 di VPS ini dipegang proses lain, jadi tunnel keluar dari sisi VPS —
nggak perlu buka port apa pun di security group. Domain, bukan IP.

## Spesifikasi VPS

| | Minimum | Nyaman |
|---|---|---|
| vCPU | 2 | 2 |
| RAM | 2 GB | 4 GB |
| Disk | 20 GB | 20 GB |
| OS | Ubuntu 24.04 / Debian 12 | sama |
| Lokasi | Jakarta / Singapore | sama |

2 GB wajib pakai swap — `bootstrap.sh` bikin 2 GB swap otomatis. Jangan pakai
VPS 1 GB; Chromium + WA Web aja makan 700 MB–1,2 GB.

Kalau VPS-nya di Eropa/Amerika, latency 180 ms+, ngetik bakal berasa delay.

## 1. Prasyarat

```bash
sudo bash bootstrap.sh
```

Yang dikerjakan: install Docker + compose plugin, bikin 2 GB swap,
`vm.swappiness=10`, lalu `chown` folder `config/` ke user yang menjalankan
`sudo` (bukan root — Chromium di container jalan sebagai `PUID`/`PGID`).

Cek:

```bash
docker --version
swapon --show        # harus ada /swapfile 2G
```

## 2. Config

```bash
cp .env.example .env
nano .env
```

Isinya cuma tiga hal:

```bash
PUID=1002        # id -u
PGID=1002        # id -g
WG_IP=10.77.44.1 # interface WireGuard, port 3001 di-bind ke sini
```

`PUID`/`PGID` harus sama dengan pemilik folder `config/`, kalau tidak Chromium
gagal nulis profil dan sesi WhatsApp nggak kesimpen.

Nggak ada `WA_USER`/`WA_PASS`. Panel streaming ini sengaja tanpa login; lihat
bagian **Keamanan**.

## 3. Nyalakan

```bash
./selkies-patch/build.sh
```

Script ini ambil file client dari image, mem-patch kecepatan scroll, mengunci
versinya, lalu `docker compose up -d`. Jangan `docker compose up -d` polos
sebelum `selkies-patch/` berisi hasil generate — bind-mount-nya nunjuk ke file
yang harus ada.

Pertama kali: pull image ~400 MB, boot 1–3 menit.

```bash
docker ps --filter name=wa-web     # STATUS harus Up
docker logs -f wa-web              # Ctrl+C aman, container tetap jalan
```

Sebelum tunnel dipasang, cek origin langsung:

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:3000/   # 200
```

## 4. Tunnel Cloudflare

`cloudflared` di sini binary manual di `/usr/local/bin`, dijalankan systemd
sebagai user `uchita` (bukan root) supaya file credential nggak perlu dibuka ke
root.

```bash
curl -fsSL -o /usr/local/bin/cloudflared \
  https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64
chmod +x /usr/local/bin/cloudflared
cloudflared tunnel login            # buka URL, pilih zone lebihbaik.eu.cc
cloudflared tunnel create freepi    # simpan tunnel ID + file .json
```

Config di `~/.cloudflared/config.yml`. **File ini dipakai bareng** service lain
(`freepi`, `code`, `vscode`, `oc`, `android-*`) — tambah satu baris, jangan
ganti isinya:

```yaml
tunnel: 4f92a358-7b08-412d-bb93-857db60c083a
credentials-file: /home/uchita/.cloudflared/4f92a358-7b08-412d-bb93-857db60c083a.json

ingress:
  - hostname: wa.lebihbaik.eu.cc
    service: http://127.0.0.1:3000
  # ... hostname lain ...
  - service: http_status:404      # wajib paling bawah
```

Arahkan DNS-nya, lalu jalankan sebagai service:

```bash
cloudflared tunnel route dns --overwrite-dns freepi wa.lebihbaik.eu.cc
sudo systemctl enable --now cloudflared-freepi
cloudflared tunnel info freepi
```

Unit `/etc/systemd/system/cloudflared-freepi.service`:

```ini
[Unit]
Description=Cloudflare Tunnel for FreePi bridge
After=network-online.target
Wants=network-online.target

[Service]
User=uchita
Group=uchita
ExecStart=/usr/local/bin/cloudflared --no-autoupdate --config /home/uchita/.cloudflared/config.yml tunnel run
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

Cek ujung ke ujung:

```bash
curl -s -o /dev/null -w '%{http_code}\n' https://wa.lebihbaik.eu.cc/    # 200
```

## 5. Scan QR

Buka URL-nya. Langsung muncul WhatsApp Web dengan QR — nggak ada prompt login.

Di HP: WhatsApp → Setelan → Perangkat tertaut → Tautkan perangkat → scan.

Tunggu sync chat, grup, dan komunitas; 1–3 menit tergantung jumlah chat.

Cek sesi kesimpen:

```bash
docker compose restart
# tunggu 60 detik, refresh browser — harusnya nggak minta QR lagi
```

## 6. Kecepatan scroll

Scroll di sesi stream jauh lebih cepat dari lokal. Penyebabnya di client
Selkies: tiap wheel event diterjemahkan jadi scroll notch 1:1 tanpa pengali,
jadi satu klik roda yang di lokal mindahin tiga baris di sini mindahin satu
layar. Trackpad lebih parah karena delta kecil menumpuk jadi notch penuh.

`selkies-patch/` menambal dua titik emisi notch dan jalur finger-scroll
(Wayland) supaya tiap delta dikali faktor. Faktornya dibaca dari query string:

```
https://wa.lebihbaik.eu.cc/?scroll=0.5
```

| `?scroll=` | Efek | Pas buat |
|---|---|---|
| `1` | perilaku asli, cepat | — |
| `0.5` | 2 klik = 1 notch (default) | roda mouse biasa |
| `0.35` | 3 klik = 1 notch | masih kerasa cepat |
| `0.25` | 4 klik = 1 notch | trackpad presisi |
| `2` | 2× lebih cepat | scroll jauh |

Dibatasi 0.05–3. Default 0.5 kalau parameter nggak ada. Sisa pembagian
disimpan di accumulator, jadi klik tidak ada yang hilang: 10 klik di 0.5
menghasilkan tepat 5 notch, bukan 0 lalu lompat.

Yang **tidak** diubah: kecepatan gerak pointer (mouse move) dan zoom
(`Ctrl`+wheel). Kalau pointer-nya juga kelamaan, itu slider **Trackpad speed**
di sidebar Selkies, bukan patch ini.

Tiga hal yang bikin patch ini gampang rusak, semuanya sudah ditangani
`build.sh`:

1. `index.html` di-stamp `?v=<hash>`. Tanpa itu Cloudflare masih nyajiin
   `selkies-core.js` lama dari edge cache-nya selama 4 jam — revalidasi ke
   origin nggak dilakukan sebelum TTL habis.
2. Mount-nya ke `/usr/share/selkies/selkies-dashboard/`, **bukan** ke
   `/usr/share/selkies/web/`. `init-nginx` menghapus `web/` lalu menyalin ulang
   dari `selkies-dashboard` tiap boot; mount di `web/` hilang sebelum sempat
   diserve, dan hasilnya halaman 403 "directory index forbidden".
3. `index.html` ikut digenerate ulang tiap build karena dia nunjuk asset
   ber-hash (`assets/index-<hash>.js`). Nyalin `index.html` lama ke image baru
   = halaman putih.

Sesudah `docker compose pull`, **wajib** `./selkies-patch/build.sh` lagi.

## 7. File: download dan upload

File yang lu download dari WA Web mendarat di disk VPS, di
`/config/Downloads` (= `./config/Downloads` di host). Panel **Files** di
sidebar Selkies nge-browse folder itu:

- **Download ke laptop** — buka panel Files, klik file, tombol download.
- **Upload dari laptop** — drag file ke panel Files, dia masuk
  `/config/Downloads`, lalu di dialog attach WA Web buka folder yang sama.

`FILE_MANAGER_PATH` diset ke `/config/Downloads` karena default image-nya
`~/Desktop`, dan Chromium nggak pernah nulis ke situ.

## 8. Hidup sendiri setelah reboot

Mesin ini sering di-stop lalu dinyalakan lagi. Nggak ada yang perlu dijalankan
manual setelah boot — tiap hostname di tunnel punya unit systemd atau container
yang `enabled`.

| Hostname | Port | Layanan | Pemilik |
|---|---|---|---|
| `wa.lebihbaik.eu.cc` | 3000 | Chromium + WA Web | container `wa-web` (compose) |
| `code.` / `vscode.` | 8080 | code-server | `code-server@uchita.service` |
| `oc.` / `opencode3.` | 4096 | OpenCode serve | `opencode-serve.service` |
| `android-wox7o.` | 8000 | ws-scrcpy + redroid | `ws-scrcpy.service` + container `redroid14` |
| `freepi.` | 8787 | FreePi bridge | `freepi-bridge.service` (user unit) |

Empat hal yang bikin itu jalan:

1. **Docker enabled, container `restart: always`.** `unless-stopped` cukup buat
   reboot biasa, tapi `always` juga menghidupkan container yang sempat
   di-`docker stop` manual — cocok buat mesin yang dimatikan mendadak.
2. **Docker diurutkan setelah wg0.** Container `wa-web` mem-bind
   `10.77.44.1:3001`; alamat itu baru ada setelah `doppel-wg0.service` bikin
   interface `wg0`. Drop-in
   `/etc/systemd/system/docker.service.d/10-after-wg0.conf` memaksa urutannya.
3. **Linger aktif untuk `uchita`** (`loginctl show-user uchita --property=Linger`
   → `yes`). Tanpa itu `freepi-bridge` (user unit, `WantedBy=default.target`)
   nggak ikut start kalau nggak ada yang login.
4. **`wa-stack-check.service`** jaga-jaga. Oneshot setelah boot, jalan maksimal
   180 detik: cek empat unit, dua container, lima port, dan `10.77.44.1`.
   Yang mati dicoba dihidupkan sekali, lalu dilaporkan.

Cek hasil boot terakhir:

```bash
journalctl -u wa-stack-check -b --no-pager | tail -5
cat /var/log/wa-stack-check.log | tail -5
systemctl --failed
```

Normalnya cuma satu baris `OK: semua layanan hidup`. Kalau ada yang masih mati,
namanya disebut, dan `systemctl --failed` nunjukin unitnya.

Verifikasi manual seluruh stack (semua harus 200, kecuali `code`/`vscode` 302 ke
halaman login):

```bash
for h in freepi wa code vscode oc opencode3 android-wox7o; do
  printf '%-18s ' "$h"; curl -s -o /dev/null -m 15 -w '%{http_code}\n' "https://$h.lebihbaik.eu.cc/"
done
```

IP publik VPS boleh ganti tiap stop/start; tunnel-nya keluar dari sisi mesin, jadi
nggak ada yang perlu di-update. Yang perlu dicek cuma kalau ada yang mengakses
`35.86.229.85` langsung — itu bukan jalur yang dipakai.

Catatan host: baris `binder /dev/binderfs binder defaults 0 0` di `/etc/fstab`
sudah dihapus. Kernel AWS nggak kenal filesystem `binder`, jadi baris itu bikin
`dev-binderfs.mount` gagal tiap boot dan bisa menahan boot sampai 90 detik.
Container `redroid14` mount binderfs sendiri di dalam namespacenya.

## Yang perlu lu tahu

**Sesi hidup di `./config`.** Itu profil Chromium. Volume ini dihapus = scan QR
ulang. Backup:

```bash
tar czf ~/wa-config-$(date +%F).tar.gz -C /home/uchita/wa-web-vps config
```

**Batas 4 perangkat tertaut.** VPS ini makan satu slot dari kuota WhatsApp lu.

**HP harus sesekali online.** Multi-device jalan tanpa HP sampai ~14 hari;
lewat itu perangkat tertaut putus dan perlu scan ulang.

**Notifikasi** cuma muncul kalau tab kebuka. Biarin di workspace lain.

**Suara** — voice note keputar di laptop, tapi klik ikon speaker di sidebar
Selkies sekali buat ngasih izin audio ke tab.

## Kalau bermasalah

**Halaman 403 "directory index of /usr/share/selkies/web/ is forbidden".**
Ada yang nge-mount file ke dalam `/usr/share/selkies/web/`. `init-nginx`
melakukan `rm -Rf` di folder itu tiap boot; `rm` gagal karena mount-nya nggak
bisa di-unlink, folder nggak jadi terhapus, lalu `cp -a` menaruh
`selkies-dashboard/` di dalamnya. Mount ke `selkies-dashboard/`, bukan `web/`.

**Scroll masih cepat / patch nggak kepakai.** Cek yang diserve, bukan yang ada
di disk:

```bash
curl -s https://wa.lebihbaik.eu.cc/ | grep -o 'selkies-core[^"]*'
curl -s "https://wa.lebihbaik.eu.cc/selkies-core.js?v=<hash>" | grep -c _scrollScale
```

Kalau `?v=`-nya beda dari hash di `selkies-patch/`, `index.html` di browser
masih versi lama — hard reload. Kalau file tanpa `?v=` yang balik dari cache,
itu edge cache Cloudflare; jangan hapus parameternya.

**Layar hitam, sidebar jalan.** WebSocket upgrade nggak lewat. Cloudflare Tunnel
sudah handle upgrade; kalau pakai reverse proxy lain, `Upgrade`/`Connection`
plus `proxy_buffering off` dan timeout 1 jam.

**Layar hitam tapi semua hijau.** Bug Wayland di baseimage. Tambahkan ke
`environment`:

```yaml
      WAYLAND_DISPLAY: "wayland-1"
      SELKIES_WAYLAND_SOCKET_INDEX: "1"
```

lalu `docker compose up -d --force-recreate`.

**Berat / delay.** `docker stats wa-web`. Kalau CPU nyentuh 100% terus, cek
proses lain di VPS yang makan core (`ps aux --sort=-%cpu | head`); di 2 vCPU,
satu container tetangga aja udah bikin stream nge-frame. Stream butuh
0,5–3 Mbps.

**Container `Restarting`.** Biasanya RAM habis. `free -h` harus nunjukin baris
Swap > 0.

## Keamanan

Image ini kasih desktop penuh plus terminal dengan sudo tanpa password. Siapa
pun yang bisa buka UI-nya, dia punya root di VPS ini. Itu diterima di sini:
akses lewat URL, tanpa login, sesuai permintaan.

Konsekuensinya, konsekuensi nyata:

- Jangan pernah ubah port jadi `3000:3000` polos. Pemetaan sekarang
  `127.0.0.1:3000` dan `10.77.44.1:3001`.
- URL-nya jangan ditempel di tempat publik. Nggak ada rate limit, nggak ada
  lockout.
- `cloudflared` jalan sebagai `uchita`, jadi proses tunnel sendiri bukan root —
  tapi yang masuk lewat situ tetap dapat root di dalam container.
