#!/usr/bin/env bash
# Runs every check of one platform and fails if any of them fails.
# The smoke test in ci/smoke/ is left out on pull requests.
# A script is stopped after 20 minutes. One that needs longer says so in a line
# such as "# time limit: 40 minutes".
# Usage: bash factory/ci_platform_run.sh linux|windows|macos|android|ios
set -uo pipefail
platform="${1:?platform missing}"
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
mkdir -p ci/output
failed=0 count=0 failures=""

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

windows=0; case "$(uname -s)" in MINGW* | MSYS*) windows=1 ;; esac
running() { tasklist //FI "IMAGENAME eq $1" 2>/dev/null | grep -i "$1" > /dev/null; }

# On Windows the file watcher of the hot reload (inotifywait) outlives Erlang and
# keeps the output open, so that "mix test | tee" would wait for it forever.
stop_orphans() {
  if [[ $windows == 1 ]] && running inotifywait.exe && ! running erl.exe; then
    orphan=$((orphan + 1))
    if [[ $orphan -ge 2 ]]; then
      echo "=== stopping inotifywait, which Erlang left running"
      taskkill //F //IM inotifywait.exe > /dev/null 2>&1; orphan=0
    fi
  else orphan=0; fi
}

run_check() {  # run_check <script>: its exit code, or 124 when it took too long
  local minutes pid end orphan=0
  minutes="$(sed -nE 's/^# time limit: ([0-9]+) minutes.*/\1/p' "$1" | head -n 1)"
  end=$((SECONDS + ${CHECK_SECONDS:-$((${minutes:-20} * 60))}))
  if [[ $windows == 0 ]]; then set -m; fi   # own process group, so all of it can be stopped
  bash "$1" < /dev/null &
  pid=$!; set +m
  while kill -0 "$pid" 2>/dev/null; do
    if [[ $SECONDS -ge $end ]]; then
      echo "=== TIME LIMIT reached. The last lines above show where it hung. Still running:"
      if [[ $windows == 1 ]]; then
        tasklist 2>/dev/null | grep -iE 'erl|inotify|webview|powershell|elixir'
        kill -9 "$pid"
        for name in erl.exe inotifywait.exe msedgewebview2.exe; do taskkill //F //T //IM "$name" > /dev/null 2>&1; done
      else
        ps -axo pgid,pid,args | awk -v g="$pid" '$1 == g' | cut -c1-200
        kill -9 -- "-$pid"
      fi
      wait "$pid" 2>/dev/null; return 124
    fi
    stop_orphans; sleep 3
  done
  wait "$pid"
}

for script in "ci/smoke/$platform.sh" ci/platform/"$platform"/*.sh; do
  [[ -f "$script" ]] || continue
  if [[ "$script" == ci/smoke/* && "${GITHUB_EVENT_NAME:-}" == pull_request ]]; then continue; fi
  count=$((count + 1))
  echo "=== $script"
  if run_check "$script"; then echo "=== ok: $script"; else echo "=== FAILED: $script"; failed=1; failures+=" $script"; fi
  name="${script#ci/}"; name="${name%.sh}"
  device_report "${name//\//-}" || true
done
if [[ $count == 0 ]]; then echo "No checks for $platform"; exit 1; fi
# The last script may have passed, so say at the end which one did not.
if [[ $failed == 1 ]]; then echo; echo "Failed:$failures. Search this log for \"=== FAILED\"."; fi
exit $failed
