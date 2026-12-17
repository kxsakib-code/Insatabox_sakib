# InstaBox VPS access checklist (Phase 1)

## Prepare your PC and credentials

- [ ] Keep the GitHub repository private. Make sure the Phase 1 files are on its `main` branch.
- [ ] Install Tailscale on your PC and sign in to the Tailnet you will use for the VPS.
- [ ] Prepare a Tailscale auth key, Telegram bot token, your numeric Telegram user ID, and a fine-grained GitHub token with Contents read/write access to this repository.
- [ ] Never put real credentials in GitHub or share them in chat.

## Provision and install on InstaBox

- [ ] Create the Ubuntu 24.04 VPS.
- [ ] Clone the private repository into `/opt/ai-stack`; `setup.sh` should be at `/opt/ai-stack/setup.sh`.
- [ ] On the VPS, create and secure your local environment file:

  ```bash
  cd /opt/ai-stack
  cp .env.example .env
  chmod 600 .env
  nano .env
  ```

- [ ] Replace the sample values in `.env` with your own Tailscale, Telegram, and GitHub credentials. Keep `GITHUB_REPO_URL` set to the HTTPS clone URL of your private repository.
- [ ] Run the installer:

  ```bash
  sudo bash /opt/ai-stack/setup.sh
  ```

- [ ] Save the Tailscale IP printed at the end. Do not open ports 3000 or 22 to the public internet.

## Connect from your PC and configure the Web UI

- [ ] Confirm Tailscale is connected on both the PC and VPS.
- [ ] On your PC, open `http://<VPS-TAILSCALE-IP>:3000`.
- [ ] Complete New API's initial admin setup and change the default password.
- [ ] In New API, add your LLM provider channels, configure model aliases and priorities, and create an internal API token.
- [ ] Connect to the VPS with SSH (`ssh root@<VPS-TAILSCALE-IP>`) or VS Code Remote-SSH.
- [ ] Run `hermes setup` on the VPS. Configure its API base URL as `http://127.0.0.1:3000/v1`, enter the New API token, and finish Telegram setup.
- [ ] Send a test message to the Telegram bot and confirm you get a response.
- [ ] Verify automated memory sync is scheduled with `systemctl status hermes-memory-sync.timer`.

The New API Web UI manages LLM channels, model routing, and API tokens. Use SSH for VPS administration, Hermes setup, and troubleshooting; the Web UI does not manage the whole VPS.

For copy-ready terminal commands for the full Phase 1 procedure, see [`VPS-PHASE1-COMMANDS.txt`](VPS-PHASE1-COMMANDS.txt).

## Repair an incomplete install and collect a status report

If New API was not installed successfully, update the public repository copy and run the focused repair script. This does not reset UFW or rerun the interactive Hermes setup:

```bash
cd /opt/ai-stack
git pull --ff-only origin main
sudo bash scripts/install-new-api.sh
bash scripts/status-report.sh
```

The report lists inactive/missing services, the local New API HTTP response, listening SSH/Web UI ports, and UFW status. It does not print `.env` credentials. Share the report output for troubleshooting, but never share `.env`.

The PC connects to the VPS over Tailscale with `ssh user@<VPS-TAILSCALE-IP>` (replace `user` with the VPS login name). A Telegram bot also needs Hermes to have a model/provider configured; a running gateway alone does not mean it can answer messages.
