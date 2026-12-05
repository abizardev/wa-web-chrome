#!/usr/bin/env bash
# Siapkan VPS Debian/Ubuntu bersih: Docker + swap.
# Jalankan sebagai root:  sudo bash bootstrap.sh
set -euo pipefail

APP_DIR=/opt/wa-web
SWAP_FILE=/swapfile
SWAP_GB=2

if [[ $EUID -ne 0 ]]; then
  echo "jalankan sebagai root: sudo bash bootstrap.sh" >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq ca-certificates curl gnupg

if ! command -v docker >/dev/null 2>&1; then
  . /etc/os-release
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL "https://download.docker.com/linux/${ID}/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  printf 'deb [arch=%s signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/%s %s stable\n' \
    "$(dpkg --print-architecture)" "$ID" "${VERSION_CODENAME}" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update -qq
  apt-get install -y -qq docker-ce docker-ce-cli containerd.io \
    docker-buildx-plugin docker-compose-plugin
fi

systemctl enable --now docker

# Chromium di 2GB RAM bakal OOM tanpa swap. 2GB swap cukup buat satu tab WA Web.
if ! swapon --show | grep -q .; then
  fallocate -l "${SWAP_GB}G" "$SWAP_FILE"
  chmod 600 "$SWAP_FILE"
  mkswap "$SWAP_FILE" >/dev/null
  swapon "$SWAP_FILE"
  grep -q "^${SWAP_FILE}" /etc/fstab || echo "${SWAP_FILE} none swap sw 0 0" >> /etc/fstab
fi

# swappiness rendah: browser yang idle nggak usah digeser ke disk.
echo "vm.swappiness=10" > /etc/sysctl.d/99-wa-swappiness.conf
sysctl -q -p /etc/sysctl.d/99-wa-swappiness.conf

mkdir -p "$APP_DIR/config"
chown -R 1000:1000 "$APP_DIR/config"

echo
echo "prasyarat beres. selanjutnya:"
echo "  cp docker-compose.yml .env.example $APP_DIR/"
echo "  cd $APP_DIR && cp .env.example .env && nano .env"
echo "  docker compose up -d"
