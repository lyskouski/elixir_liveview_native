#!/usr/bin/env bash
# Opens the counter example in Safari on the iPhone simulator, which shares the
# network of this computer.
source "$(dirname "${BASH_SOURCE[0]}")/counter.sh"
start_counter
xcrun simctl openurl "${SIMULATOR_UDID:?no simulator}" "$URL"
wait_for_device
