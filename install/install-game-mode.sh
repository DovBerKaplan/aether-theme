#!/usr/bin/env bash
# Install the automatic game mode: a user service that watches for Steam games (see system/aether-game-mode).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$HOME/.local/bin" "$HOME/.config/systemd/user"
install -m 755 "$ROOT/system/aether-game-mode" "$HOME/.local/bin/aether-game-mode"
cat > "$HOME/.config/systemd/user/aether-game-mode.service" <<EOF
[Unit]
Description=Aether game mode (performance profile, no blur, browsers paused while a Steam game runs)
After=graphical-session.target
PartOf=graphical-session.target

[Service]
ExecStart=$HOME/.local/bin/aether-game-mode
Restart=on-failure
RestartSec=5
Nice=10

[Install]
WantedBy=graphical-session.target
EOF
systemctl --user daemon-reload
systemctl --user enable --now aether-game-mode.service
echo "game mode: active (starts with the session)"
