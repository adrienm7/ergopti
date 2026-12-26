#!/usr/bin/env bash
# tools/build/linux/add-linux-legacy-update-probes.sh
#
# Adds to a staged Linux tarball the paths that installed
# Linux updaters released before the structure move probe before they accept
# an update (decided by the coordinator on 2026-11-13, to review by the
# maintainer):
#
#   _shared/data/locales/en.json  a file: their infra/paths.lua
#                                 SHARED_PROBE_FILE and their
#                                 install/ownership_schema.sh
#                                 OWNERSHIP_SHARED_SENTINEL;
#   _shared/lua/                  a directory: v1.0.9's validate_candidate
#                                 requires the old shared Lua tree;
#   linux/infra/version.lua       a file: v1.0.9's validate_candidate
#                                 requires it, copied from its new home.
#
# The move put the locales under core/i18n/data/locales and the shared Lua
# modules at the shared root, so without these an installed v1.0.9 ...
# v1.0.10-dev.175 refused every newer tarball (« staged archive is missing the
# shared Lua tree ») and could never update again. The locale copy is
# generated from the moved file: no second tracked source exists.
#
# The updater move (S35) put linux/infra/version.lua at
# linux/updater/engine/version.lua; the probe is a copy of the moved file, so
# no second tracked source exists either.
#
# Remove this step, its call in build-linux-bundle-archive.sh, its test and the
# released helpers it runs (tools/test/fixtures/linux-pre-move-ownership)
# once the first release whose updater finds a staged shared root by its
# build stamp (modules/updater/installer.lua staged_shared_root) has been out
# for one full release cycle (TODO.md « Legacy Linux updater probes »).
#
# Usage:
#   bash tools/build/linux/add-linux-legacy-update-probes.sh <staged tarball root>

set -euo pipefail

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
	echo "Usage: $0 <staged tarball root>" >&2
	exit 2
fi
SHARED="$1/_shared"
DRIVER="$1/linux"
DRIVER_VERSION_SOURCE="$DRIVER/updater/engine/version.lua"
# The probe is written, never read: the source tree has no infra/ folder.
DRIVER_VERSION="$DRIVER/infra/version.lua"
SOURCE="$SHARED/core/i18n/data/locales/en.json"
LOCALE="$SHARED/data/locales/en.json"
LEGACY_LUA="$SHARED/lua"

if [ ! -f "$DRIVER_VERSION_SOURCE" ] || [ -L "$DRIVER_VERSION_SOURCE" ]; then
	echo "[ERR] The moved driver version file is missing: $DRIVER_VERSION_SOURCE" >&2
	exit 1
fi
if [ ! -f "$SOURCE" ] || [ -L "$SOURCE" ]; then
	echo "[ERR] The moved English locale is missing: $SOURCE" >&2
	exit 1
fi
# A present path means the layout changed again: refuse instead of guessing.
for path in "$LOCALE" "$LEGACY_LUA" "$DRIVER_VERSION"; do
	if [ -e "$path" ] || [ -L "$path" ]; then
		echo "[ERR] Legacy updater probe already exists: $path" >&2
		exit 1
	fi
done

mkdir -p -- "$(dirname -- "$LOCALE")"
cp -- "$SOURCE" "$LOCALE"
mkdir -p -- "$(dirname -- "$DRIVER_VERSION")"
cp -- "$DRIVER_VERSION_SOURCE" "$DRIVER_VERSION"
mkdir -- "$LEGACY_LUA"
printf '%s\n' \
	"Probe for Linux updaters released before the structure move; no module lives here." \
	> "$LEGACY_LUA/README.txt"
echo "Legacy updater probes added: data/locales/en.json, lua/, the driver version file"
