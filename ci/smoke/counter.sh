# shellcheck shell=bash
# Shared by the mobile smoke tests: starts examples/counter and waits until the
# device's browser has connected its LiveView. Loading the page is not enough.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
mkdir -p ci/output
export MIX_ENV=dev PORT=4010
URL="http://localhost:$PORT/"
LOG="$PWD/ci/output/counter-server.log"

start_counter() {
  (cd examples/counter && mix deps.get && mix compile)
  (cd examples/counter && exec mix phx.server) > "$LOG" 2>&1 &
  SERVER=$!
  trap 'kill "$SERVER" 2>/dev/null || true' EXIT
  for _ in $(seq 60); do
    if curl -fs -o /dev/null "$URL"; then return 0; fi
    sleep 1
  done
  echo "The counter example did not start:"; cat "$LOG"; return 1
}

wait_for_device() {
  for _ in $(seq 120); do
    if grep -q "CONNECTED TO Phoenix.LiveView.Socket" "$LOG"; then
      sleep 3 # lets the page settle before the screenshot
      echo "The device connected to the counter's LiveView."; return 0
    fi
    sleep 1
  done
  echo "The device did not connect within 2 minutes. Server log:"; tail -n 60 "$LOG"; return 1
}
