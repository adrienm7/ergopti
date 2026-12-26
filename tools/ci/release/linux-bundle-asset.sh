#!/usr/bin/env bash
# tools/ci/release/linux-bundle-asset.sh
#
# Prints linux_bundle=<name>, the Linux tarball's release asset name, for a
# step's GITHUB_OUTPUT. ci.yml's plan and the fast prerelease plan both run it:
# the Linux build names its tarball with it and the release writes it into the
# notes and a shell command, so a malformed name fails the plan before any
# runner time is spent. It can only come from a checked-in bug in
# defaults.json.
set -euo pipefail
# The defaults file is located through manifest/paths.json, never by a literal folder.
here="$(dirname "${BASH_SOURCE[0]}")"
asset_name=$(node -p "require(require(require('node:path').resolve(process.argv[1])).shared('updater', 'data', 'defaults.json')).release_assets.linux_bundle" "$here/../../lib/paths.cjs")
# In Turkish, [a-z] leaves the letter i out: from here on, only compares and prints.
LC_ALL=C
if [[ ! "$asset_name" =~ ^[A-Za-z0-9._+-]+\.tar\.gz$ ]]; then
    echo "::error::unsafe Linux bundle asset name: $asset_name" >&2
    exit 1
fi
echo "linux_bundle=$asset_name"
