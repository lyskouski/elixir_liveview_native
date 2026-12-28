#!/usr/bin/env bash
# Installs a systemd user timer that runs one factory stage every 10 minutes.
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UNITS="$HOME/.config/systemd/user"
bash "$DIR/run.sh" doctor || { echo "Fix the MISS lines first."; exit 1; }
mkdir -p "$UNITS"
# The current PATH is stored so systemd finds claude (nvm) and mix.
sed -e "s|@DIR@|$DIR|g" -e "s|@PATH@|$PATH|g" "$DIR/systemd/elixir-factory.service" > "$UNITS/elixir-factory.service"
cp "$DIR/systemd/elixir-factory.timer" "$UNITS/"
systemctl --user daemon-reload
systemctl --user enable --now elixir-factory.timer
echo "Running. Watch it with: bash factory/run.sh status"
