#!/usr/bin/env bash
# Install packages of the Android SDK, from nothing.
#
# On 2026-12-31 Google cut the download of a phone's image and sdkmanager stopped with
# « Premature EOF »: one attempt, a red job. Run by retry-network.sh, this script starts
# each attempt with none of what the last one left, a cut archive included, and says no
# before the emulator does when a package is not there.
#
#     bash retry-network.sh install-android-sdk.sh <package> [<package>…]
set -euo pipefail
test "$#" -ge 1 || { echo "usage: $0 <package> [<package>…]" >&2; exit 64; }

manager="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
rm -rf "$ANDROID_HOME/.temp" "$ANDROID_HOME/.downloadIntermediates"
# « yes » is ended by a pipe that closes: what matters is that the packages install.
yes | "$manager" --licenses > /dev/null || true
"$manager" --install "$@" > /dev/null

for package in "$@"; do
  # Written last: a package without it is none.
  test -f "$ANDROID_HOME/${package//;//}/package.xml" || { echo "::error::$package is not installed." >&2; exit 1; }
done
