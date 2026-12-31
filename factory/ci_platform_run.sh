#!/usr/bin/env bash
# Runs every check of one platform and fails if any of them fails.
# Usage: bash factory/ci_platform_run.sh linux|windows|macos|android|ios
set -uo pipefail
platform="${1:?platform missing}"
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
mkdir -p ci/output
failed=0 count=0
for script in ci/platform/"$platform"/*.sh; do
  [[ -f "$script" ]] || continue
  count=$((count + 1))
  echo "=== $script"
  if bash "$script"; then echo "=== ok: $script"; else echo "=== FAILED: $script"; failed=1; fi
done
if [[ $count == 0 ]]; then echo "No checks in ci/platform/$platform"; exit 1; fi
exit $failed
