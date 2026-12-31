#!/usr/bin/env bash
# Opens the counter example in Chrome on the Android emulator.
source "$(dirname "${BASH_SOURCE[0]}")/counter.sh"
start_counter
# The device reaches the server on this computer under its own localhost.
adb reverse "tcp:$PORT" "tcp:$PORT"
# Skips Chrome's welcome screens, which would otherwise cover the page.
adb shell "echo '_ --disable-fre --no-default-browser-check --no-first-run' > /data/local/tmp/chrome-command-line"
adb shell am set-debug-app --persistent com.android.chrome
adb shell am start -W -a android.intent.action.VIEW -d "$URL" com.android.chrome
wait_for_device
