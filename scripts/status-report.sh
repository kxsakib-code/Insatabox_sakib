#!/usr/bin/env bash
set -u

echo "=== InstaBox VPS status report ==="
printf 'Host: %s\n' "$(hostname)"
if [ -r /etc/os-release ]; then
  . /etc/os-release
  printf 'OS: %s\n' "${PRETTY_NAME:-unknown}"
fi

if command -v tailscale >/dev/null 2>&1; then
  printf 'Tailscale IPv4: %s\n' "$(tailscale ip -4 2>/dev/null || echo INACTIVE)"
else
  echo "Tailscale: NOT INSTALLED"
fi

show_system_unit() {
  local unit="$1"
  local state
  if sudo systemctl cat "$unit" >/dev/null 2>&1; then
    state=$(sudo systemctl is-active "$unit" 2>/dev/null || true)
    printf '%-34s %s\n' "$unit" "${state:-inactive/unknown}"
  else
    printf '%-34s NOT INSTALLED\n' "$unit"
  fi
}

echo
echo "System services:"
for unit in tailscaled ssh new-api hermes-memory-sync.timer hermes-memory-sync.service; do
  show_system_unit "$unit"
done

echo
echo "Firewall status:"
sudo ufw status verbose 2>&1 || true

echo
echo "Hermes user service:"
if systemctl --user cat hermes-gateway.service >/dev/null 2>&1; then
  state=$(systemctl --user is-active hermes-gateway.service 2>/dev/null || true)
  printf 'hermes-gateway.service            %s\n' "${state:-inactive/unknown}"
else
  echo "hermes-gateway.service            NOT INSTALLED or user session unavailable"
fi

USER_HOME=$(getent passwd "$(id -un)" | cut -d: -f6)
if command -v hermes >/dev/null 2>&1; then
  echo "Hermes CLI: available"
elif [ -n "$USER_HOME" ] && [ -x "$USER_HOME/.local/bin/hermes" ]; then
  echo "Hermes CLI: available at $USER_HOME/.local/bin/hermes"
else
  echo "Hermes CLI: NOT FOUND in this user's PATH"
fi

echo
echo "New API local HTTP check:"
if command -v curl >/dev/null 2>&1; then
  curl --connect-timeout 3 --silent --output /dev/null \
    --write-out 'HTTP response: %{http_code}\n' http://127.0.0.1:3000 \
    || echo "New API: NOT RESPONDING on port 3000"
else
  echo "curl: NOT INSTALLED"
fi

echo
echo "Listening TCP ports (SSH 22 / New API 3000):"
if command -v ss >/dev/null 2>&1; then
  sudo ss -lnt 2>/dev/null | grep -E 'Local Address|:22([[:space:]]|$)|:3000([[:space:]]|$)' \
    || echo "No matching listener found"
else
  echo "ss: NOT INSTALLED"
fi

echo
echo "=== End of report (no credentials displayed) ==="
