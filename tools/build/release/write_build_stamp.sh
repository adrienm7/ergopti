#!/usr/bin/env bash
# tools/build/release/write_build_stamp.sh
#
# Writes, or verifies, the build stamp of a macOS or Linux package.
#
# A packaged Ergoptia.app or Linux package (.deb, .rpm, AppImage, Flatpak,
# tarball) ships no .git, so the drivers' diagnostics (healthcheck, boot
# snapshot, crash report) could not say which commit they were built from and
# printed "unknown". Every package build stamps the commit into the root of the
# shared tree it ships; both Lua drivers read it through
# _shared/diagnostics/engine/snapshot.lua (BUILD_STAMP_FILE, BUILD_STAMP_COMMIT_KEY),
# whose values tools/test/test-package-builds-stamp-commit.cjs pins to the two
# constants below. The Windows build stamps BUNDLE_COMMIT in infra/bundle.ahk.
#
# The commit is ERGOPTI_BUILD_COMMIT when set (CI passes github.sha), else the
# HEAD of this checkout. Anything that is not a full commit id is refused, so a
# package can never ship a stamp its readers would reject.
#
# A release build also stamps the release version (BUILD_STAMP_VERSION_KEY) from
# ERGOPTI_BUILD_VERSION, the version the plan steps of ci.yml's validate job
# computed (ci.yml hands it to the Linux lane). The Linux driver has no other
# version source: infra/version.lua reports this entry, or "local" for a
# checkout. Build metadata ("+...") is refused, so it can never be shown. verify
# requires the same version when ERGOPTI_BUILD_VERSION is set, and a well-formed
# one whenever it is present.
#
# The Linux install.sh copies a git checkout into the user's library: it stamps
# that copy with write-checkout, the HEAD of this checkout and
# BUILD_STAMP_SOURCE_KEY=checkout, which the readers keep a local version, so
# its reports name the commit without claiming a release.
#
# Usage:
#   bash tools/build/release/write_build_stamp.sh write  <shared tree directory>
#   bash tools/build/release/write_build_stamp.sh write-checkout <shared tree directory>
#   bash tools/build/release/write_build_stamp.sh verify <shared tree directory>
#   bash tools/build/release/write_build_stamp.sh read-version <shared tree directory>
#   bash tools/build/release/write_build_stamp.sh path <shared tree directory>

set -euo pipefail

BUILD_STAMP_FILE="build_stamp.txt"
BUILD_STAMP_COMMIT_KEY="commit"
BUILD_STAMP_VERSION_KEY="version"
BUILD_STAMP_SOURCE_KEY="source"
BUILD_STAMP_SOURCE_CHECKOUT="checkout"

# The macOS build runs this under /bin/bash 3.2, whose cd has no -e: -P already
# resolves the physical directory, and an empty PWD is refused below.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
IFS= read -r -d '' REPO_ROOT < <(CDPATH= cd -P -- "${SCRIPT_DIR}/../../.." && printf '%s\0' "$PWD")
[[ -n "$REPO_ROOT" && -d "$REPO_ROOT" ]] || { echo "[ERR] Repository root unresolved." >&2; exit 1; }

fail() { printf '[build-stamp] ERROR: %s\n' "$*" >&2; exit 1; }

[ $# -eq 2 ] || fail "usage: write_build_stamp.sh write|write-checkout|verify|read-version|path <shared tree directory>"
MODE="$1"
SHARED_DIR="$2"
[ -d "$SHARED_DIR" ] || fail "shared tree directory not found: $SHARED_DIR"
STAMP_PATH="${SHARED_DIR%/}/${BUILD_STAMP_FILE}"

# Fails unless the argument is a full, lowercase commit id.
require_full_commit() {
	[[ "$1" =~ ^[0-9a-f]{40}$ ]] || fail "$2 '$1' is not a full commit id"
}

# Fails unless the argument is a release version without build metadata.
require_release_version() {
	# In Turkish, [a-z] leaves the letter i out.
	local LC_ALL=C
	[[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] \
		|| fail "$2 '$1' is not a release version (x.y.z or x.y.z-pre, no build metadata)"
}

case "$MODE" in
	write)
		if [ -n "${ERGOPTI_BUILD_COMMIT:-}" ]; then
			commit="$ERGOPTI_BUILD_COMMIT"
			origin="ERGOPTI_BUILD_COMMIT"
		else
			commit="$(git -C "$REPO_ROOT" rev-parse HEAD)" \
				|| fail "ERGOPTI_BUILD_COMMIT is unset and $REPO_ROOT is not a git checkout"
			origin="git HEAD of $REPO_ROOT"
		fi
		require_full_commit "$commit" "$origin"
		version="${ERGOPTI_BUILD_VERSION:-}"
		[ -z "$version" ] || require_release_version "$version" "ERGOPTI_BUILD_VERSION"
		{
			printf '%s=%s\n' "$BUILD_STAMP_COMMIT_KEY" "$commit"
			[ -z "$version" ] || printf '%s=%s\n' "$BUILD_STAMP_VERSION_KEY" "$version"
		} > "$STAMP_PATH"
		echo "[build-stamp] ${BUILD_STAMP_COMMIT_KEY}=${commit} (${origin}) -> ${STAMP_PATH}"
		if [ -n "$version" ]; then
			echo "[build-stamp] ${BUILD_STAMP_VERSION_KEY}=${version} (ERGOPTI_BUILD_VERSION) -> ${STAMP_PATH}"
		else
			echo "[build-stamp] no ${BUILD_STAMP_VERSION_KEY} entry: ERGOPTI_BUILD_VERSION is unset (not a release build)"
		fi
		;;
	path)
		# The stamp file's path, for an installer that records what it wrote.
		printf '%s\n' "$STAMP_PATH"
		;;
	write-checkout)
		# A checkout copy is never a release: a version here would claim one.
		[ -z "${ERGOPTI_BUILD_VERSION:-}" ] || fail "a checkout copy takes no ERGOPTI_BUILD_VERSION"
		commit="$(git -C "$REPO_ROOT" rev-parse HEAD)" || fail "$REPO_ROOT is not a git checkout"
		require_full_commit "$commit" "git HEAD of $REPO_ROOT"
		printf '%s=%s\n%s=%s\n' "$BUILD_STAMP_COMMIT_KEY" "$commit" \
			"$BUILD_STAMP_SOURCE_KEY" "$BUILD_STAMP_SOURCE_CHECKOUT" > "$STAMP_PATH"
		echo "[build-stamp] ${BUILD_STAMP_COMMIT_KEY}=${commit} (git HEAD of ${REPO_ROOT}, checkout copy) -> ${STAMP_PATH}"
		;;
	verify|read-version)
		[ -f "$STAMP_PATH" ] || fail "no build stamp at $STAMP_PATH — the package would report an unknown commit"
		line="$(grep -E "^${BUILD_STAMP_COMMIT_KEY}=" "$STAMP_PATH" || true)"
		[ -n "$line" ] || fail "$STAMP_PATH has no ${BUILD_STAMP_COMMIT_KEY}= entry"
		require_full_commit "${line#*=}" "$STAMP_PATH"
		if [ "$MODE" = "verify" ]; then
			echo "[build-stamp] verified ${line} in ${STAMP_PATH}"
		fi
		version_line="$(grep -E "^${BUILD_STAMP_VERSION_KEY}=" "$STAMP_PATH" || true)"
		[ -z "$version_line" ] || require_release_version "${version_line#*=}" "$STAMP_PATH"
		if [ -n "${ERGOPTI_BUILD_VERSION:-}" ] && [ "${version_line#*=}" != "$ERGOPTI_BUILD_VERSION" ]; then
			fail "$STAMP_PATH carries '${version_line}', expected ${BUILD_STAMP_VERSION_KEY}=${ERGOPTI_BUILD_VERSION}"
		fi
		if [ "$MODE" = "read-version" ]; then
			printf '%s\n' "${version_line#*=}"
		else
			[ -z "$version_line" ] || echo "[build-stamp] verified ${version_line} in ${STAMP_PATH}"
		fi
		;;
	*)
		fail "unknown mode '$MODE' (expected write, write-checkout, verify, read-version or path)"
		;;
esac
