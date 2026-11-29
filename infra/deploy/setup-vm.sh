#!/usr/bin/env bash
# Idempotent Ubuntu 24.04 cloud VM bootstrap for Kirana Exchange (Phase 13).
# Usage: sudo DOMAIN=kirana.example.com LETSENCRYPT_EMAIL=ops@example.com bash infra/deploy/setup-vm.sh
set -euo pipefail

DOMAIN="${DOMAIN:?Set DOMAIN (e.g., kirana.example.com)}"
LETSENCRYPT_EMAIL="${LETSENCRYPT_EMAIL:?Set LETSENCRYPT_EMAIL (e.g., ops@example.com)}"
REPO_DIR="${REPO_DIR:-/opt/kirana-exchange}"

echo "==> [1/6] Installing base packages, Nginx, Certbot, and UFW"
apt-get update -y
apt-get install -y --no-install-recommends \
  ca-certificates curl gnupg lsb-release ufw nginx certbot python3-certbot-nginx gettext-base

echo "==> [2/6] Configuring UFW firewall (allow SSH, HTTP, HTTPS only)"
ufw default deny incoming
ufw default allow outgoing
ufw allow OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

echo "==> [3/6] Ensuring 2 GB swap file for small cloud VMs"
if [[ ! -f /swapfile ]]; then
  fallocate -l 2G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

echo "==> [4/6] Installing Docker Engine & Compose plugin (if missing)"
if ! command -v docker >/dev/null 2>&1; then
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
  chmod a+r /etc/apt/keyrings/docker.gpg
  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "$VERSION_CODENAME") stable" > /etc/apt/sources.list.d/docker.list
  apt-get update -y
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
fi

echo "==> [5/6] Rendering Nginx HTTPS reverse proxy & issuing Let's Encrypt certificate"
mkdir -p /var/www/certbot
export DOMAIN
envsubst '${DOMAIN}' < "${REPO_DIR}/infra/nginx/tls.conf.template" > /etc/nginx/sites-available/kirana.conf
ln -sf /etc/nginx/sites-available/kirana.conf /etc/nginx/sites-enabled/kirana.conf
rm -f /etc/nginx/sites-enabled/default

if [[ ! -f "/etc/letsencrypt/live/${DOMAIN}/fullchain.pem" ]]; then
  # Temporary HTTP listener for ACME challenge before full TLS config activates
  cat > /etc/nginx/sites-available/kirana-acme.conf <<EOF
server {
    listen 80;
    server_name ${DOMAIN};

    location /.well-known/acme-challenge/ {
        root /var/www/certbot;
    }

    location / {
        return 200 "acme-ready\n";
    }
}
EOF
  ln -sf /etc/nginx/sites-available/kirana-acme.conf /etc/nginx/sites-enabled/kirana.conf
  nginx -t && systemctl reload nginx
  certbot certonly --webroot -w /var/www/certbot -d "${DOMAIN}" \
    --email "${LETSENCRYPT_EMAIL}" --agree-tos --non-interactive
  rm -f /etc/nginx/sites-available/kirana-acme.conf
  ln -sf /etc/nginx/sites-available/kirana.conf /etc/nginx/sites-enabled/kirana.conf
  nginx -t && systemctl reload nginx
fi

echo "==> [6/6] Installing nightly PostgreSQL backup cron job"
install -m 0644 "${REPO_DIR}/infra/deploy/kirana-backup.cron" /etc/cron.d/kirana-backup
systemctl restart cron || true

echo "VM bootstrap complete for https://${DOMAIN}."
