#!/usr/bin/env bash
set -euo pipefail

if [ "$EUID" -ne 0 ]; then
  echo "[ERROR] Run this installer with sudo: sudo bash setup.sh" >&2
  exit 1
fi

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

ufw default deny incoming
ufw default allow outgoing
if ! ufw status | grep -Eq 'on tailscale0[[:space:]]+ALLOW IN'; then
  ufw allow in on tailscale0
fi
ufw --force enable

echo "=== [3/6] Installing New API LLM Router ==="
bash "$STACK_DIR/scripts/install-new-api.sh"

echo "=== [4/6] Installing NousResearch Hermes Agent ==="
if [ -z "${SUDO_USER:-}" ] || [ "$SUDO_USER" = "root" ]; then
  echo "[ERROR] Run setup.sh with sudo from your normal VPS user so Hermes installs under that user." >&2
  exit 1
fi
APP_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6)
if [ -z "$APP_HOME" ] || [ ! -d "$APP_HOME" ]; then
  echo "[ERROR] Could not find the home directory for $SUDO_USER." >&2
  exit 1
fi
curl -fsSL https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.sh \
  | runuser -u "$SUDO_USER" -- env HOME="$APP_HOME" bash

mkdir -p "$STACK_DIR/memory" "$STACK_DIR/skills" "$APP_HOME/.hermes"
ln -sfn "$STACK_DIR/memory" "$APP_HOME/.hermes/synced_memory"
ln -sfn "$STACK_DIR/skills" "$APP_HOME/.hermes/custom_skills"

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
Environment="HOME=$APP_HOME"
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