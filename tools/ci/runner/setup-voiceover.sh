#!/usr/bin/env bash
# Prepare a hosted Mac for VoiceOver: guidepup's setup, then its reader.
#
# On 2026-12-28 the setup could not turn « Do not disturb » on for three minutes and the
# release run stopped there. It opens Control Center with a key and clicks inside, so every
# attempt it makes by itself meets the same process. When it fails, that process is
# restarted, which closes what an attempt left open, and the setup runs once more: it only
# turns on what is off. A second failure stops the step.
#
# It also hid the reason: its report calls Error.isError, which the Node of the repository
# does not have. The import gives it that function.
set -euo pipefail

export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--import=data:text/javascript,Error.isError??=(value)=>value%20instanceof%20Error"

if ! npx --no-install guidepup setup --ci; then
  echo "::warning::guidepup setup failed; once more with a new Control Center." >&2
  # macOS starts it again by itself; none running is no reason to stop.
  killall ControlCenter || true
  npx --no-install guidepup setup --ci
fi
npx --no-install guidepup install voiceover
