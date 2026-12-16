#!/usr/bin/env bash
set -euo pipefail

STACK_DIR="${STACK_DIR:-/opt/ai-stack}"
cd "$STACK_DIR"

if [ ! -f ".env" ]; then
  echo "[ERROR] .env file not found! Run: cp .env.example .env and fill your credentials first."
  exit 1
fi

set -a
source "$STACK_DIR/config/new-api.env.template"
source .env
set +a

echo "=== [1/6] Updating System & Installing Core Packages ==="
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y curl wget git unzip tmux jq ufw sqlite3 python3 python3-pip python3-venv ca-certificates gnupg

echo "=== [2/6] Installing Tailscale & Locking Firewall (Zero Public Ports) ==="
if ! command -v tailscale >/dev/null 2>&1; then
  curl -fsSL https://tailscale.com/install.sh | sh
fi
systemctl enable --now tailscaled
tailscale up --authkey="${TAILSCALE_AUTHKEY}" --hostname="${TAILSCALE_HOSTNAME:-hermes-vps}" --accept-routes

ufw --force reset
ufw default deny incoming
ufw default allow outgoing
ufw allow in on tailscale0
ufw --force enable

echo "=== [3/6] Installing New API LLM Router (Web UI on Port ${NEW_API_PORT:-3000}) ==="
mkdir -p "$STACK_DIR/new-api/data"
ARCH=$(uname -m)
if [ "$ARCH" = "x86_64" ]; then
  NEW_API_ARCH="linux-amd64"
else
  NEW_API_ARCH="linux-arm64"
fi

LATEST_TAG=$(curl -fsSL https://api.github.com/repos/QuantumNous/new-api/releases/latest | jq -r .tag_name)
curl -fsSL "https://github.com/QuantumNous/new-api/releases/download/${LATEST_TAG}/new-api-${NEW_API_ARCH}" -o "$STACK_DIR/new-api/new-api"
chmod +x "$STACK_DIR/new-api/new-api"

cat <<EOF >/etc/systemd/system/new-api.service
[Unit]
Description=New API Self-Hosted LLM Gateway
After=network-online.target tailscaled.service
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$STACK_DIR/new-api
Environment="PORT=${NEW_API_PORT:-3000}"
Environment="SQLITE_PATH=${SQLITE_PATH:-$STACK_DIR/new-api/data/one-api.db}"
ExecStart=$STACK_DIR/new-api/new-api
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now new-api

echo "=== [4/6] Installing NousResearch Hermes Agent ==="
curl -fsSL https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.sh | bash || true

mkdir -p "$STACK_DIR/memory" "$STACK_DIR/skills" "$HOME/.hermes"
ln -sfn "$STACK_DIR/memory" "$HOME/.hermes/synced_memory"
ln -sfn "$STACK_DIR/skills" "$HOME/.hermes/custom_skills"

echo "=== [5/6] Configuring Automated GitHub Memory Sync ==="
chmod +x "$STACK_DIR/scripts/memory-sync.sh"
bash "$STACK_DIR/scripts/memory-sync.sh" pull

cat <<EOF >/etc/systemd/system/hermes-memory-sync.service
[Unit]
Description=Sync Hermes Agent Memory with Private GitHub Repo
After=network-online.target

[Service]
Type=oneshot
WorkingDirectory=$STACK_DIR
ExecStart=/bin/bash $STACK_DIR/scripts/memory-sync.sh sync
EOF

cat <<EOF >/etc/systemd/system/hermes-memory-sync.timer
[Unit]
Description=Run Hermes Memory Sync every 20 minutes

[Timer]
OnBootSec=2min
OnUnitActiveSec=20min
Unit=hermes-memory-sync.service

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now hermes-memory-sync.timer

echo "=== [6/6] Setup Complete! ==="
TS_IP=$(tailscale ip -4 | head -n 1)
echo "------------------------------------------------------------"
echo "1. New API Web UI : http://${TS_IP}:${NEW_API_PORT:-3000}"
echo "2. SSH Access     : ssh root@${TS_IP}"
echo "3. Next Step      : Run 'hermes setup' to link Telegram & http://127.0.0.1:${NEW_API_PORT:-3000}/v1"
echo "------------------------------------------------------------"