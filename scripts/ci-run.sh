#!/usr/bin/env bash
# Runs a build in CI and, when it fails, puts its last lines in the run's
# annotations (readable without signing in, unlike the log).
#
#     scripts/ci-run.sh scripts/build-linux.sh
set -uo pipefail
log=$(mktemp)
"$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
if [ "$status" -ne 0 ]; then
  tail=$(tail -n 40 "$log" | cut -c1-300)
  tail=${tail//'%'/'%25'}
  tail=${tail//$'\r'/}
  tail=${tail//$'\n'/'%0A'}
  echo "::error title=$1 failed::$tail"
fi
rm -f "$log"
exit "$status"
