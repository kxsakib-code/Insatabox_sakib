#!/usr/bin/env bash
set -Eeuo pipefail

if [ "$EUID" -ne 0 ]; then
  echo "[ERROR] Run this script with sudo: sudo bash scripts/install-new-api.sh" >&2
  exit 1
fi

STACK_DIR="${STACK_DIR:-/opt/ai-stack}"
CONFIG_FILE="$STACK_DIR/config/new-api.env.template"
ENV_FILE="$STACK_DIR/.env"

if [ ! -f "$CONFIG_FILE" ]; then
  echo "[ERROR] Missing gateway config: $CONFIG_FILE" >&2
  exit 1
fi

set -a
source "$CONFIG_FILE"
if [ -f "$ENV_FILE" ]; then
  source "$ENV_FILE"
fi
set +a

NEW_API_PORT="${NEW_API_PORT:-3000}"
SQLITE_PATH="${SQLITE_PATH:-$STACK_DIR/new-api/data/one-api.db}"

case "$(uname -m)" in
  x86_64)
    ASSET_NAME_PREFIX="new-api-"
    ;;
  aarch64|arm64)
    ASSET_NAME_PREFIX="new-api-arm64-"
    ;;
  *)
    echo "[ERROR] Unsupported CPU architecture: $(uname -m)" >&2
    exit 1
    ;;
esac

echo "[INFO] Finding the latest New API Linux release..."
RELEASE_JSON=$(curl --fail --silent --show-error --location \
  https://api.github.com/repos/QuantumNous/new-api/releases/latest)
RELEASE_TAG=$(jq --exit-status --raw-output '.tag_name' <<<"$RELEASE_JSON")
ASSET_NAME="${ASSET_NAME_PREFIX}${RELEASE_TAG}"
DOWNLOAD_URL=$(jq --exit-status --raw-output --arg name "$ASSET_NAME" \
  '.assets[] | select(.name == $name) | .browser_download_url' <<<"$RELEASE_JSON")

install -d -m 0755 "$STACK_DIR/new-api/data"
TEMP_BINARY=$(mktemp)
trap 'rm -f "$TEMP_BINARY"' EXIT

echo "[INFO] Downloading $ASSET_NAME..."
curl --fail --silent --show-error --location --retry 3 "$DOWNLOAD_URL" -o "$TEMP_BINARY"
test -s "$TEMP_BINARY" || {
  echo "[ERROR] Downloaded New API binary is empty." >&2
  exit 1
}
install -o root -g root -m 0755 "$TEMP_BINARY" "$STACK_DIR/new-api/new-api"

cat >/etc/systemd/system/new-api.service <<EOF
[Unit]
Description=New API Self-Hosted LLM Gateway
After=network-online.target tailscaled.service
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$STACK_DIR/new-api
Environment="PORT=$NEW_API_PORT"
Environment="SQLITE_PATH=$SQLITE_PATH"
ExecStart=$STACK_DIR/new-api/new-api
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now new-api
systemctl is-active --quiet new-api || {
  systemctl status new-api --no-pager
  echo "[ERROR] New API did not become active." >&2
  exit 1
}

echo "[OK] New API is active on port $NEW_API_PORT."
echo "[INFO] Local check:"
curl --connect-timeout 5 --silent --output /dev/null \
  --write-out 'HTTP response: %{http_code}\n' "http://127.0.0.1:$NEW_API_PORT" || true
