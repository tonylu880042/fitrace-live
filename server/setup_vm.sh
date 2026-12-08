#!/usr/bin/env bash
set -euo pipefail

# 在 GCP Debian 12 VM 上安裝環境、編譯 fitrace_live、設定 systemd 與 Caddy 自動 HTTPS。
# 設計為可重複執行（idempotent）：不會覆寫既有 /etc/fitrace-live.env 或 /var/lib/fitrace-live/fitrace.db。

echo "=== [1/7] Checking swap (2GB for safe Rust release build on 2GB RAM) ==="
if [ ! -f /swapfile ]; then
  sudo fallocate -l 2G /swapfile
  sudo chmod 600 /swapfile
  sudo mkswap /swapfile
  sudo swapon /swapfile
  if ! grep -q '/swapfile' /etc/fstab; then
    echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
  fi
fi

echo "=== [2/7] Installing build tools and Caddy ==="
sudo apt-get update -y
sudo apt-get install -y build-essential pkg-config curl ca-certificates debian-keyring debian-archive-keyring apt-transport-https gnupg

if ! command -v caddy >/dev/null 2>&1; then
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | sudo gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg --yes
  curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | sudo tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
  sudo apt-get update -y
  sudo apt-get install -y caddy
fi

echo "=== [3/7] Installing Rust stable (supports edition 2024) ==="
if [ ! -x "$HOME/.cargo/bin/cargo" ]; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain stable
fi
export PATH="$HOME/.cargo/bin:$PATH"
rustc --version
cargo --version

echo "=== [4/7] Unpacking fitrace-live into /opt/fitrace-live ==="
sudo mkdir -p /opt/fitrace-live /var/lib/fitrace-live
sudo chown -R "$USER:$USER" /opt/fitrace-live
rm -rf /opt/fitrace-live/server/src /opt/fitrace-live/web
tar -xzf /tmp/fitrace-live-deploy.tar.gz -C /opt/fitrace-live

echo "=== [5/7] Building fitrace_live release binary ==="
cd /opt/fitrace-live/server
cargo build --release --bin fitrace_live

echo "=== [6/7] Configuring systemd service & persistent env ==="
if [ ! -f /etc/fitrace-live.env ]; then
  ADMIN_KEY="$(openssl rand -hex 16)"
  printf 'FITRACE_PORT=8080\nFITRACE_DB=/var/lib/fitrace-live/fitrace.db\nFITRACE_ADMIN_KEY=%s\n' "$ADMIN_KEY" | sudo tee /etc/fitrace-live.env >/dev/null
  sudo chmod 600 /etc/fitrace-live.env
fi

sudo tee /etc/systemd/system/fitrace-live.service >/dev/null <<'UNIT'
[Unit]
Description=FitRace Live Rust Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=/opt/fitrace-live/server
EnvironmentFile=/etc/fitrace-live.env
ExecStart=/opt/fitrace-live/server/target/release/fitrace_live
Restart=always
RestartSec=2
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
UNIT

sudo systemctl daemon-reload
sudo systemctl enable --now fitrace-live
sudo systemctl restart fitrace-live

echo "=== [7/7] Configuring Caddy with automatic HTTPS/WSS ==="
EXT_IP="$(curl -fsS -H 'Metadata-Flavor: Google' http://metadata.google.internal/computeMetadata/v1/instance/network-interfaces/0/access-configs/0/external-ip)"
DOMAIN="${FITRACE_DOMAIN:-${EXT_IP//./-}.sslip.io}"

sudo tee /etc/caddy/Caddyfile >/dev/null <<CADDY
${DOMAIN} {
    reverse_proxy 127.0.0.1:8080
}
CADDY

sudo systemctl enable --now caddy
sudo systemctl reload caddy

echo "=== DEPLOY COMPLETE ==="
echo "EXTERNAL_IP=${EXT_IP}"
echo "DOMAIN=${DOMAIN}"
sudo systemctl is-active fitrace-live caddy
