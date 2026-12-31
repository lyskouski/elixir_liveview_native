#!/usr/bin/env bash
# Runs every check of one platform and fails if any of them fails.
# The smoke test in ci/smoke/ is left out on pull requests.
# Usage: bash factory/ci_platform_run.sh linux|windows|macos|android|ios
set -uo pipefail
platform="${1:?platform missing}"
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
mkdir -p ci/output
failed=0 count=0

# Keeps what the device showed and logged. Problems here never fail a check.
device_report() {
  local out="ci/output/$1"
  case "$platform" in
    android)
      adb exec-out screencap -p > "$out.png"
      adb logcat -d > "$out.device.log"
      adb logcat -c ;;
    ios)
      xcrun simctl io "$SIMULATOR_UDID" screenshot "$out.png"
      xcrun simctl spawn "$SIMULATOR_UDID" log show --style compact --last 5m > "$out.device.log" ;;
  esac
} 2>/dev/null

for script in "ci/smoke/$platform.sh" ci/platform/"$platform"/*.sh; do
  [[ -f "$script" ]] || continue
  if [[ "$script" == ci/smoke/* && "${GITHUB_EVENT_NAME:-}" == pull_request ]]; then continue; fi
  count=$((count + 1))
  echo "=== $script"
  if bash "$script"; then echo "=== ok: $script"; else echo "=== FAILED: $script"; failed=1; fi
  name="${script#ci/}"; name="${name%.sh}"
  device_report "${name//\//-}" || true
done
if [[ $count == 0 ]]; then echo "No checks for $platform"; exit 1; fi
exit $failed
