#!/usr/bin/env bash
set -euo pipefail

STACK_DIR="${STACK_DIR:-/opt/ai-stack}"
cd "$STACK_DIR"

if [ -f ".env" ]; then
  set -a
  source .env
  set +a
fi

MODE="${1:-sync}"
BRANCH="${GITHUB_BRANCH:-main}"

if [ -z "${GITHUB_TOKEN:-}" ] || [ -z "${GITHUB_REPO_URL:-}" ]; then
  echo "[WARN] GITHUB_TOKEN or GITHUB_REPO_URL missing. Skipping memory sync."
  exit 0
fi

# Inject the token only into this process's remote URL.
AUTH_URL=$(echo "$GITHUB_REPO_URL" | sed "s|https://|https://x-access-token:${GITHUB_TOKEN}@|")

git config user.name "${GIT_USER_NAME:-Hermes-Agent-Bot}"
git config user.email "${GIT_USER_EMAIL:-hermes-bot@users.noreply.github.com}"
git remote set-url origin "$AUTH_URL"
trap 'git remote set-url origin "$GITHUB_REPO_URL"' EXIT

pull_memory() {
  echo "[INFO] Pulling latest memory from GitHub..."
  git fetch origin "$BRANCH" || true
  git pull --rebase origin "$BRANCH" || true
}

push_memory() {
  mkdir -p memory skills
  if [ -d "$HOME/.hermes/sessions" ]; then
    cp -ru "$HOME/.hermes/sessions/"* "$STACK_DIR/memory/" 2>/dev/null || true
  fi
  if [ -f "$HOME/.hermes/MEMORY.md" ]; then
    cp -u "$HOME/.hermes/MEMORY.md" "$STACK_DIR/memory/MEMORY.md" 2>/dev/null || true
  fi

  git add memory/ skills/
  if ! git diff --cached --quiet; then
    TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
    git commit -m "chore(memory): auto-sync agent memory [$TIMESTAMP]"
    git push origin "$BRANCH"
    echo "[INFO] Memory pushed to GitHub at $TIMESTAMP"
  else
    echo "[INFO] No new memory changes to push."
  fi
}

case "$MODE" in
  pull)
    pull_memory
    ;;
  push)
    push_memory
    ;;
  sync)
    pull_memory
    push_memory
    ;;
  *)
    echo "[ERROR] Unknown mode: $MODE (use pull, push, or sync)"
    exit 2
    ;;
esac
