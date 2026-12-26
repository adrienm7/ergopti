#!/usr/bin/env bash
# tools/build/macos/release/add-macos-published-update-probes.sh
#
# Adds to an application being assembled the files that already installed
# versions look for before they trust a release picked in the Versions window.
# Their swap script runs from the installed version, so it knows only the path
# its own release had, under the first folder the application lived in
# (manifest/paths.json, the former path of {ergoptia}):
#
#   macos/updater/engine/boot_ready.lua   v1.2.0 and the v1.2.1 dev builds;
#                                         this version too, so that the next
#                                         folder move changes nothing;
#   macos/infra/updater_boot_ready.lua    v1.0.10 to v1.1.5.
#
# Without it they open the new application unchecked, never put the previous
# one back, and leave a copy of it that refuses the next pick. Each probe is a
# copy of the boot reporter: only its presence is read. It must run before
# codesign seals the resources.
#
# Usage:
#   bash add-macos-published-update-probes.sh <Contents/Resources> <driver folder>

set -euo pipefail

if [ "$#" -ne 2 ] || [ ! -d "$1" ] || [ ! -d "$2" ]; then
	echo "Usage: $0 <Contents/Resources> <driver folder>" >&2
	exit 2
fi
MANIFEST="$(cd "$(dirname "$0")/../../../.." && pwd)/manifest/paths.json"
# The root the macOS driver sits in, then the first path that root ever had.
FORMER_ROOT="$(node -p '
	const { anchors, former } = require(process.argv[1]);
	former[/^\{(\w+)\}/.exec(anchors["ergoptia.macos"])[1]][0];
' "$MANIFEST")"
PUBLISHED="$1/$FORMER_ROOT/macos"
REPORTER="$2/updater/engine/boot_ready.lua"

if [ ! -f "$REPORTER" ] || [ -L "$REPORTER" ]; then
	echo "[ERR] The boot reporter is missing: $REPORTER" >&2
	exit 1
fi
for probe in "$PUBLISHED/updater/engine/boot_ready.lua" "$PUBLISHED/infra/updater_boot_ready.lua"; do
	if [ -e "$probe" ] || [ -L "$probe" ]; then
		echo "[ERR] Published updater probe already exists: $probe" >&2
		exit 1
	fi
	mkdir -p -- "$(dirname -- "$probe")"
	cp -- "$REPORTER" "$probe"
done
echo "Published updater probes added: the boot reporter at its two former paths"
