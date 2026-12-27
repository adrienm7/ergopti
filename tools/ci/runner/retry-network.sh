#!/usr/bin/env bash
# Run one command that reaches the network, again when it fails.
#
# On 2026-12-27 a hosted Mac could not resolve github.com for about three minutes.
# The one git fetch of its step had no second attempt, and the build of the release
# stopped there, after two hours of green jobs. Every failed attempt is reported, and
# the last one gives its own status to the step: a lasting refusal still stops it.
# The output of the command is the output of this script, so it can be read by a pipe.
#
#     bash retry-network.sh git fetch origin <ref>
set -euo pipefail
test "$#" -ge 1 || { echo "usage: $0 <command> [argument…]" >&2; exit 64; }

# Together four minutes, longer than the outage above.
WAITS_SECONDS=(15 30 60 120)

attempts=$((${#WAITS_SECONDS[@]} + 1))
for wait in "${WAITS_SECONDS[@]}" last; do
  status=0
  "$@" || status=$?
  test "$status" -ne 0 || exit 0
  test "$wait" != last || break
  echo "::warning::$1 failed with status $status, one of at most $attempts attempts; again in $wait s." >&2
  sleep "$wait"
done
echo "::error::$1 failed $attempts times, last with status $status." >&2
exit "$status"
