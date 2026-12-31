#!/usr/bin/env bash
# {tools}/build_macos_app.sh
#
# ==============================================================================
# MODULE: macOS .app builder
# DESCRIPTION:
# Assembles Ergopti.app — a self-contained macOS bundle that embeds a vendored
# Hammerspoon.app plus the driver payload declared in
# {tools.build}/macos/macos-bundle-manifest.json, fronted by a Swift launcher
# (compiled from {ergoptia.macos}/launcher) that hosts Sparkle and
# spawns the embedded Hammerspoon under a rebranded bundle id.
#
# OUTPUT:
#  build/macos/Ergoptia.app          — signed bundle ready to launch
#  build/macos/Ergoptia.app.zip      — historical ZIP release asset
#  build/macos/Ergoptia.app.tar.xz   — preferred archive consumer prerequisite
#  build/macos/appcast.xml-payload  — the <enclosure> snippet for the appcast,
#                                     emitted once the zip is signed below.
#
# REQUIREMENTS (runtime on the build host):
#  - macOS 13+ (build script runs on macos-latest GitHub runner)
#  - Xcode command-line tools (swift, codesign, iconutil, sips, plutil)
#  - curl, unzip, zip, git, node, go (the proxy sign-in relay; CI installs the
#    repository pin, a developer app needs none: see resolve_relay_go)
#
# RATIONALE:
#  - The script is idempotent: every run wipes build/macos so the output is a
#    deterministic function of inputs. No incremental-build trickery.
#  - All version-stamping (CFBundleVersion, BUNDLE_VERSION, Sparkle key) goes
#    through env vars so the same script drives local dev builds and CI
#    releases without branching.
#  - ERGOPTI_DEV_SOURCE=1 builds a developer app whose launcher runs the Lua of
#    this clone instead of its payload (see check_dev_source_configuration).
#    Such an app is never archived and a release build refuses the switch.
# ==============================================================================

set -euo pipefail
# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/../../lib/_generated/paths.env"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# This script's own folder, which holds the build helpers it starts.
BUILD_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"




# ===========================================
# ===========================================
# ======= 1/ Configurable inputs ============
# ===========================================
# ===========================================

# Hammerspoon version pinned at the source of truth here. Bump in lock-step
# with any breaking API change observed in the Lua tree.
HAMMERSPOON_VERSION="${HAMMERSPOON_VERSION:-1.1.1}"
# SHA-256 of the official Hammerspoon-$HAMMERSPOON_VERSION.zip release asset. A
# cached or downloaded zip with any other digest is refused, so a truncated or
# tampered cache is fetched again instead of trusted. Bump it with the version;
# {tools.test}/test-macos-hammerspoon-cache.cjs holds the CI and cold-bootstrap
# copies of this pin equal to it.
HAMMERSPOON_SHA256="${HAMMERSPOON_SHA256:-11bb1c90faf5427f37c7bd4fe7eab9774ae43e1d5cb020c5b3088dac32849efa}"

# Version stamped into the .app Info.plist. CI replaces it with the
# release-please-driven tag; local builds get a "dev" placeholder.
ERGOPTI_VERSION="${ERGOPTI_VERSION:-0.0.0-dev}"
ERGOPTI_BUILD="${ERGOPTI_BUILD:-1}"

# Sparkle update channel — picks appcast-<channel>.xml on the release host.
# The release workflow sets it to the channel the shared registry
# (common/updater/data/channels.json) gives the release tag; a local build
# defaults to main.
ERGOPTI_CHANNEL="${ERGOPTI_CHANNEL:-main}"

# Karabiner-Elements is not bundled: keyboard/engine/runtime/onboarding.lua downloads the
# DMG pinned in vendor/karabiner-elements/manifest.json, verifies its SHA-256
# and installs it on first use. The 49 MB installer this build used to vendor
# under Resources/Tools/ was never opened by any runtime path.

# Every language the driver ships, as the launcher's CFBundleLocalizations.
# Without them AppKit resolves the bundle to its development region and the
# frameworks it hosts (Sparkle's remaining windows) stay English.
LAUNCHER_LOCALIZATIONS="$(python3 "$REPO_ROOT/${P_TOOLS_BUILD}/macos/launcher_localizations.py")"

# Ollama is not bundled either: the first selection of the Ollama backend
# offers to install the app's own pinned runtime into Application Support
# (ai/engine/ensure-ollama-native-deps.sh). The 79.6 MB binary this build
# used to copy under Resources/Tools/ weighed 29.4 MB of the zip.

# Developer source mode: 1 records this clone's root in the launcher Info.plist
# (key ERGOPTI_DEV_SOURCE_PLIST_KEY), so the launcher points the embedded
# Hammerspoon at {ergoptia.macos} of the clone, Reload picks up edits,
# and Sparkle and the driver's update checks stay off. Unset or 0 builds the
# ordinary packaged app.
ERGOPTI_DEV_SOURCE="${ERGOPTI_DEV_SOURCE:-0}"

# Sparkle EdDSA public key (base64). Empty string means "Sparkle will refuse
# to install updates"; CI must inject the real value from a secret.
SPARKLE_PUBLIC_KEY="${SPARKLE_PUBLIC_KEY:-}"

# Stable code-signing identity: a base64 .p12 and its password, both produced
# once by {tools.build}/macos/release/create_macos_signing_identity.sh. Set both to sign every
# nested code object with that certificate; set neither to sign ad hoc. An ad
# hoc signature is a new code identity on every build, so macOS forgets the
# Accessibility, Screen Recording, Automation and Login Items grants at each
# update; a stable certificate keeps them.
MACOS_SIGNING_CERTIFICATE_BASE64="${MACOS_SIGNING_CERTIFICATE_BASE64:-}"
MACOS_SIGNING_CERTIFICATE_PASSWORD="${MACOS_SIGNING_CERTIFICATE_PASSWORD:-}"

# Local builds must follow the same repository as the runtime updater. Explicit
# environment overrides still support builds published from another repository.
UPDATER_REPOSITORY="$(node - "$REPO_ROOT/${P_UPDATER}/data/defaults.json" <<'NODE'
const { github } = require(process.argv[2]);
if (!github || ![github.owner, github.repo].every((value) =>
	typeof value === 'string' && /^[A-Za-z0-9._-]+$/.test(value))) {
	throw new Error('The canonical update repository is invalid.');
}
process.stdout.write(`${github.owner}/${github.repo}`);
NODE
)"
GH_OWNER="${GH_OWNER:-${UPDATER_REPOSITORY%/*}}"
GH_REPO="${GH_REPO:-${UPDATER_REPOSITORY#*/}}"

# What Finder's Get Info and Quick Look show beside the version: the LICENSE
# copyright ending at the year of the commit built, and the App Store category.
# {tools.lib}/product/app-metadata.cjs is their one owner, shared with the Windows and
# Linux packages.
APP_COPYRIGHT="$(node "$REPO_ROOT/${P_TOOLS_LIB}/product/app-metadata.cjs" field copyright)"
APP_CATEGORY="$(node "$REPO_ROOT/${P_TOOLS_LIB}/product/app-metadata.cjs" field macos-category)"
# The oldest macOS this build runs on, as its release notes and appcast state it.
MINIMUM_MACOS="$(node "$REPO_ROOT/${P_TOOLS_BUILD}/release/release-minimum-system.cjs" macos)"

# The outer app prohibits duplicate instances. Give the embedded GUI runtime a
# dedicated Ergopti-owned identity while keeping it isolated from stock HS.
# The names, bundle ids and hosts are declared once in common/core/text/data/identifiers.json.
# shellcheck source=/dev/null
. "$REPO_ROOT/${P_ERGOPTIA_SHARED}/core/text/_generated/identifiers.sh"
# One owner of the file digest: shasum escapes the digest of a name holding a
# backslash, which sha256_file_digest strips (the checkout path is the user's).
. "$REPO_ROOT/${P_ERGOPTIA_MACOS}/ai/engine/network-retry.sh"
BUNDLE_ID="$ERGOPTI_BUNDLE_ID_LAUNCHER"
HAMMERSPOON_BUNDLE_ID="$ERGOPTI_BUNDLE_ID_HAMMERSPOON"

BUILD_DIR="$REPO_ROOT/build/macos"
# Outside BUILD_DIR, which every run wipes, and git-ignored with /build/.
HAMMERSPOON_CACHE_DIR="$REPO_ROOT/build/cache/hammerspoon"
APP_PATH="$BUILD_DIR/$ERGOPTI_APP_BUNDLE"
ZIP_PATH="$BUILD_DIR/$ERGOPTI_APP_BUNDLE.zip"
LAUNCHER_DIR="$REPO_ROOT/${P_ERGOPTIA_MACOS}/launcher"
# The signed Lua module the owned runtime's capture loads from the bundle, below
# the bundled driver root, at the path layouts/adapters/installed_physical_source.lua
# derives (MODULE_RELATIVE).
INSTALLED_SOURCE_MODULE="adapters/native/installed_physical_source.so"

# Architectures of the host executable. They must match the universal slices of
# the embedded Hammerspoon, Sparkle and LuaSocket binaries: a host-only
# `swift build` on the Apple-silicon release runner produced an arm64-only
# launcher that Intel Macs refused to open before any log could be written.
LAUNCHER_ARCHS=(arm64 x86_64)
LAUNCHER_ARCH_FLAGS=()
for arch in "${LAUNCHER_ARCHS[@]}"; do
	LAUNCHER_ARCH_FLAGS+=(--arch "$arch")
done

# A multi-architecture `swift build` needs Xcode's XCBuild, so a Mac with the
# Command Line Tools alone fails with "xcbuild executable ... doesn't exist".
# ERGOPTI_LAUNCHER_ARCHS=native builds the host slice only, for a local app;
# universal (the default) keeps both slices, and a release refuses native.
ERGOPTI_LAUNCHER_ARCHS="${ERGOPTI_LAUNCHER_ARCHS:-universal}"




# ============================================
# ============================================
# ======= 2/ Helper functions ================
# ============================================
# ============================================

log()  { printf '[macos-build] %s\n' "$*" >&2; }
fail() { printf '[macos-build] ERROR: %s\n' "$*" >&2; exit 1; }

require_cmd() {
	command -v "$1" >/dev/null 2>&1 || fail "missing required command: $1"
}

# The Go that compiles the proxy sign-in relay. A release takes the pin CI puts
# on PATH and requires it. A developer app runs on a Mac nobody installs Go on,
# so it asks {tools}/dev/run-app/macos_dev_go.py for the pinned private copy. The relay
# only serves a proxy that demands NTLM or Negotiate and the driver already
# reports its absence (not_installed), so a developer app without a reachable
# download says so and is built without it.
RELAY_GO=""
RELAY_SKIPPED=0
resolve_relay_go() {
	if [ "$ERGOPTI_DEV_SOURCE" != 1 ]; then
		require_cmd go
		return
	fi
	if RELAY_GO="$(python3 "$REPO_ROOT/${P_TOOLS}/dev/run-app/macos_dev_go.py")"; then
		log "Proxy sign-in relay compiler: $RELAY_GO"
		return
	fi
	RELAY_GO=""
	RELAY_SKIPPED=1
	log "WARNING: no Go toolchain (reason above): this developer app has no proxy sign-in relay, so a proxy that demands NTLM or Negotiate will refuse model downloads. The next build tries again."
}

# Strip Sparkle's self-update from a bundle the launcher's updater does not
# drive: the embedded Hammerspoon and the Git-checkout helper. Sparkle reads
# SUAllowsAutomaticUpdates from Info.plist only, while a feed can still come
# back through the bundle's preferences domain, so the switch is pinned here
# too. The feed and the check interval only have to be absent, so a bundle
# that never declared one is already disarmed for that key. Every key is read
# back from a plist that lints, in a format that reads any value type: a
# switch that kept its value, or a feed that survived its removal, fails the
# build instead of shipping a bundle that can update itself.
disarm_bundle_sparkle() {
	local plist="$1"
	local key
	plutil -lint "$plist" >/dev/null || fail "$plist is not a readable property list."
	for key in SUFeedURL SUScheduledCheckInterval; do
		if plutil -extract "$key" xml1 -o - "$plist" >/dev/null 2>&1; then
			plutil -remove "$key" "$plist" || fail "$plist refused the removal of Sparkle's $key."
		fi
	done
	for key in SUEnableAutomaticChecks SUAllowsAutomaticUpdates; do
		plutil -replace "$key" -bool false "$plist"
		[ "$(plutil -extract "$key" raw -o - "$plist")" = "false" ] \
			|| fail "$plist kept Sparkle's $key enabled."
	done
	for key in SUFeedURL SUScheduledCheckInterval; do
		! plutil -extract "$key" xml1 -o - "$plist" >/dev/null 2>&1 \
			|| fail "$plist still declares $key."
	done
}

# Names the application in every text the embedded engine shows: its
# Info.plist and each localized InfoPlist.strings (which overrides the
# Info.plist names in its language) get the application's CFBundleName and
# CFBundleDisplayName, and « Hammerspoon » in their permission prompts'
# usage descriptions becomes the application name
# (macos-engine-names.cjs, beside this script, lists the edits).
name_embedded_engine() {
	local hs_app="$1"
	local file edits key value
	local files=("$hs_app/Contents/Info.plist")
	while IFS= read -r -d '' file; do
		files+=("$file")
	done < <(find "$hs_app/Contents/Resources" -name InfoPlist.strings -print0)
	for file in "${files[@]}"; do
		edits="$(plutil -convert json -o - "$file" \
			| node "$REPO_ROOT/${P_TOOLS_BUILD}/macos/macos-engine-names.cjs" "$ERGOPTI_APP_NAME")" \
			|| fail "The engine names in $file could not be listed."
		# plutil cannot write the OpenStep text a .strings file may hold; the
		# bundle reads an XML property list in its place.
		if [ -n "$edits" ] && [ "${file##*/}" = InfoPlist.strings ]; then
			plutil -convert xml1 "$file" || fail "$file could not be converted to XML."
		fi
		while IFS=$'\t' read -r key value; do
			[ -n "$key" ] || continue
			plutil -replace "$key" -string "$value" "$file" \
				|| fail "$file refused the application name in $key."
			[ "$(plutil -extract "$key" raw -o - "$file")" = "$value" ] \
				|| fail "$file did not keep the application name in $key."
		done <<< "$edits"
		log "Named the application in the embedded engine's $(basename "$file")"
	done
}

# Empties the engine's own API documentation, 7.9 MB that only the « help() » of
# its Lua console prints and hammerspoon.org publishes. The files stay, as the
# empty list of modules the engine's hs.doc registers when it loads.
empty_engine_api_documentation() {
	local resources="$1/Contents/Resources"
	local file
	for file in docs.json lua.json; do
		[ -f "$resources/$file" ] || fail "The embedded engine has no $file: its documentation moved."
		printf '[]\n' > "$resources/$file" || fail "The embedded engine's $file could not be emptied."
	done
}

# Reject an unknown developer switch value and a developer build that would
# ship: a release or a published archive must only ever carry the payload Lua.
check_dev_source_configuration() {
	case "$ERGOPTI_DEV_SOURCE" in
		0) ;;
		1)
			[ "${ERGOPTI_RELEASE:-false}" != true ] \
				|| fail "ERGOPTI_DEV_SOURCE=1 is refused for a release build (ERGOPTI_RELEASE=true)."
			[ -f "$REPO_ROOT/${P_ERGOPTIA_MACOS}/init.lua" ] \
				|| fail "Developer source mode needs the clone driver $REPO_ROOT/${P_ERGOPTIA_MACOS}/init.lua"
			;;
		*) fail "ERGOPTI_DEV_SOURCE must be 0 or 1, not '$ERGOPTI_DEV_SOURCE'." ;;
	esac
}

# Records the clone root in a developer build's launcher Info.plist, read back
# exactly. It runs before codesign, so the key is covered by the signature.
record_dev_source_root() {
	local plist="$APP_PATH/Contents/Info.plist"
	plutil -insert "$ERGOPTI_DEV_SOURCE_PLIST_KEY" -string "$REPO_ROOT" "$plist" \
		|| fail "$plist refused the developer source key."
	[ "$(plutil -extract "$ERGOPTI_DEV_SOURCE_PLIST_KEY" raw -o - "$plist")" = "$REPO_ROOT" ] \
		|| fail "$plist did not keep the developer source root $REPO_ROOT."
	log "Developer source mode: the launcher runs the Lua of $REPO_ROOT"
}

# Narrows the launcher to the host slice for a local build on request.
select_launcher_archs() {
	case "$ERGOPTI_LAUNCHER_ARCHS" in
		universal) ;;
		native)
			[ "${ERGOPTI_RELEASE:-false}" != true ] \
				|| fail "ERGOPTI_LAUNCHER_ARCHS=native is refused for a release build (ERGOPTI_RELEASE=true): a release ships arm64 and x86_64."
			local host
			host="$(uname -m)"
			case "$host" in
				arm64 | x86_64) ;;
				*) fail "Unsupported host architecture '$host' for a native launcher build." ;;
			esac
			LAUNCHER_ARCHS=("$host")
			LAUNCHER_ARCH_FLAGS=(--arch "$host")
			log "Single-architecture launcher ($host only): this local app runs on $host Macs and is never released."
			;;
		*) fail "ERGOPTI_LAUNCHER_ARCHS must be universal or native, not '$ERGOPTI_LAUNCHER_ARCHS'." ;;
	esac
}

clean_build_dir() {
	log "Wiping $BUILD_DIR"
	rm -rf "$BUILD_DIR"
	mkdir -p "$BUILD_DIR"
}




# =================================================
# =================================================
# ======= 3/ Vendored Hammerspoon download ========
# =================================================
# =================================================

# Reports whether a zip is the pinned official release asset.
hammerspoon_zip_matches() {
	local actual
	actual="$(sha256_file_digest "$1")" || return 1
	[ "$actual" = "$HAMMERSPOON_SHA256" ]
}

# Download and extract the pinned Hammerspoon release. We rely on the GitHub
# Releases asset rather than building from source: the release zip is signed
# by the Hammerspoon maintainers, includes all native dylibs, and pins us to
# a reproducible binary regardless of host SDK drift. The verified zip is kept
# in HAMMERSPOON_CACHE_DIR, so a rebuild downloads nothing.
download_hammerspoon() {
	local cache_dir="$HAMMERSPOON_CACHE_DIR"
	local zip="$cache_dir/Hammerspoon-$HAMMERSPOON_VERSION.zip"
	local url="https://$ERGOPTI_HOST_GITHUB/Hammerspoon/hammerspoon/releases/download/$HAMMERSPOON_VERSION/Hammerspoon-$HAMMERSPOON_VERSION.zip"
	mkdir -p "$cache_dir"
	if [ -f "$zip" ] && hammerspoon_zip_matches "$zip"; then
		log "Using cached Hammerspoon $HAMMERSPOON_VERSION: $zip"
	else
		if [ -e "$zip" ]; then
			log "Cached $zip does not match the pinned SHA-256; downloading it again."
			rm -f "$zip" || fail "The refused cached Hammerspoon zip could not be removed: $zip"
		fi
		log "Downloading Hammerspoon $HAMMERSPOON_VERSION from $url"
		# A partial file is never published under the cached name.
		local partial
		partial="$(mktemp "$cache_dir/.Hammerspoon-$HAMMERSPOON_VERSION.XXXXXX")" \
			|| fail "No temporary file for the Hammerspoon download in $cache_dir."
		if ! curl --proto '=https' --proto-redir '=https' -sSfL "$url" -o "$partial"; then
			rm -f "$partial"
			fail "Hammerspoon download failed."
		fi
		if ! hammerspoon_zip_matches "$partial"; then
			rm -f "$partial"
			fail "The downloaded Hammerspoon $HAMMERSPOON_VERSION does not match the pinned SHA-256 $HAMMERSPOON_SHA256."
		fi
		mv -f "$partial" "$zip" || fail "The verified Hammerspoon zip could not be cached at $zip."
	fi
	log "Extracting Hammerspoon into $BUILD_DIR"
	unzip -q "$zip" -d "$BUILD_DIR"
	[ -d "$BUILD_DIR/Hammerspoon.app" ] || fail "Hammerspoon.app not found after extraction."
}




# =====================================================
# =====================================================
# ======= 4/ Swift launcher compilation ==============
# =====================================================
# =====================================================

# Build the launcher with the official Swift toolchain. We compile in release
# mode for size + speed; the binary then gets relocated into Contents/MacOS.
# Every architecture in LAUNCHER_ARCHS is required and verified: a missing slice
# makes macOS reject the whole app on that CPU before the launcher can log.
build_launcher() {
	if [ "${ERGOPTI_AUTOMATION_QUERY_CI_PUBLISH:-0}" = "1" ]; then
		python3 "$REPO_ROOT/${P_TOOLS_BUILD}/remap-runtime/publisher/automation_query_ci_publisher.py" compile \
			--root "$REPO_ROOT" --directory "$BUILD_DIR/automation-query-ci"
		return
	fi
	log "Building Swift launcher (release, ${LAUNCHER_ARCHS[*]})"
	(
		cd "$LAUNCHER_DIR" &&
			swift build -c release "${LAUNCHER_ARCH_FLAGS[@]}" --product ErgoptiPlus >&2
	) || fail "Swift launcher compilation failed."
	# Callers capture this function's stdout in a command substitution, where
	# Bash disables errexit. Explicit refusals prevent shipping a stale product.
	local built_bin
	built_bin="$(swift build -c release "${LAUNCHER_ARCH_FLAGS[@]}" --show-bin-path --package-path "$LAUNCHER_DIR")" \
		|| fail "Swift launcher binary path query failed."
	built_bin="$built_bin/ErgoptiPlus"
	[ -f "$built_bin" ] || fail "Swift build did not produce ErgoptiPlus binary."
	local built_archs
	built_archs=" $(lipo -archs "$built_bin") " || fail "lipo could not read launcher architectures."
	local arch
	for arch in "${LAUNCHER_ARCHS[@]}"; do
		[[ "$built_archs" == *" $arch "* ]] \
			|| fail "Launcher binary lacks the $arch slice (has:$built_archs)."
	done
	log "Launcher binary: $built_bin (archs:$built_archs)"
	echo "$built_bin"
}




# ====================================================
# ====================================================
# ======= 5/ App bundle assembly =====================
# ====================================================
# ====================================================

# Assemble the same native executable, guardian registration and linked framework
# for both the complete application and the Git-checkout helper distribution.
assemble_native_runtime() {
	local launcher_bin="$1"
	[ -f "$launcher_bin" ] || fail "Native launcher executable is missing."
	mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Frameworks" \
		"$APP_PATH/Contents/Library/LaunchAgents"
	# Copy the launcher binary into the standard host-executable location.
	cp "$launcher_bin" "$APP_PATH/Contents/MacOS/Ergoptia"
	chmod +x "$APP_PATH/Contents/MacOS/Ergoptia"
	# Keep readonly automation code separate from the outer resource-seal owner.
	cp "$launcher_bin" "$APP_PATH/Contents/MacOS/ErgoptiAutomationQuery"
	chmod +x "$APP_PATH/Contents/MacOS/ErgoptiAutomationQuery"
	# The read-only helper ships in both full bundles and the source-run runtime.
	local switcher_source="$REPO_ROOT/${P_ERGOPTIA_MACOS}/platform/script_native/SystemSwitcherState.swift"
	local switcher_build="$BUILD_DIR/system-switcher-state"
	mkdir -p "$switcher_build"
	local arch
	for arch in arm64 x86_64; do
		xcrun swiftc -O -target "$arch-apple-macosx$MINIMUM_MACOS" "$switcher_source" \
			-o "$switcher_build/$arch"
	done
	lipo -create "$switcher_build/arm64" "$switcher_build/x86_64" \
		-output "$APP_PATH/Contents/MacOS/SystemSwitcherState"
	# The local NTLM/Negotiate relay ({ergoptia.docs}/design/proxy-auth-relay.md): one
	# universal binary beside the launcher, where field_check_ports.lua and
	# network-retry.sh resolve it. Its cgo half opens GSS.framework with dlopen,
	# so each slice is compiled with the clang of its own architecture.
	if [ "${RELAY_SKIPPED:-0}" != 1 ]; then
		local relay_build="$BUILD_DIR/proxy-relay"
		mkdir -p "$relay_build"
		local relay_arch
		for relay_arch in arm64 amd64; do
			local clang_arch="$relay_arch"
			[ "$relay_arch" = amd64 ] && clang_arch=x86_64
			bash "$REPO_ROOT/${P_TOOLS_BUILD}/release/build-proxy-relay.sh" --goarch "$relay_arch" \
				--cc "xcrun clang -arch $clang_arch -mmacosx-version-min=12.0" --output "$relay_build/$relay_arch" \
				${RELAY_GO:+--go "$RELAY_GO"}
		done
		lipo -create "$relay_build/arm64" "$relay_build/amd64" \
			-output "$APP_PATH/Contents/MacOS/ergopti-proxy-relay"
	fi
	local remap_guardian_plist="$LAUNCHER_DIR/${ERGOPTI_SERVICE_LABEL_MACOS_REMAP_GUARDIAN}.plist"
	[ -f "$remap_guardian_plist" ] || fail "Remap guardian LaunchAgent plist missing."
	cp "$remap_guardian_plist" \
		"$APP_PATH/Contents/Library/LaunchAgents/${ERGOPTI_SERVICE_LABEL_MACOS_REMAP_GUARDIAN}.plist"
	plutil -lint \
		"$APP_PATH/Contents/Library/LaunchAgents/${ERGOPTI_SERVICE_LABEL_MACOS_REMAP_GUARDIAN}.plist" \
		>/dev/null || fail "Remap guardian LaunchAgent plist failed plutil -lint."

	# Copy Sparkle.framework into Contents/Frameworks/. The launcher links
	# against Sparkle via @rpath, and the SPM build leaves the framework in
	# .build/artifacts/<package>/Sparkle/Sparkle.framework rather than next
	# to the binary — without this step dyld fails with "Library not loaded:
	# @rpath/Sparkle.framework/Versions/B/Sparkle" at launch.
	# SPM can place the extracted Sparkle.framework in different locations
	# depending on the Sparkle package type (binary XCFramework vs source):
	#   - .build/artifacts/**  (binary target, SPM 5.6+)
	#   - .build/checkouts/**  (source build)
	#   - .build/release/     (copied next to product by some SPM versions)
	# We prefer the macOS slice from the XCFramework when present, then fall back
	# to any Sparkle.framework found anywhere under .build.
	local launcher_build_root="$LAUNCHER_DIR/.build"
	if [ "${ERGOPTI_AUTOMATION_QUERY_CI_PUBLISH:-0}" = "1" ]; then
		launcher_build_root="$BUILD_DIR/automation-query-ci/package/.build"
	fi
	# Inspect the existing build root once: an absent preferred artifact is
	# normal, whereas a failed traversal must remain a build error. Pipelines
	# ending in grep/head abort under pipefail before alternatives can run.
	local sparkle_candidates
	sparkle_candidates="$(find "$launcher_build_root" -name "Sparkle.framework" -type d)" \
		|| fail "Cannot inspect Sparkle.framework candidates under $launcher_build_root."
	local sparkle_fw="" sparkle_artifact="" candidate relative
	while IFS= read -r candidate; do
		[ -n "$candidate" ] || continue
		[ -n "$sparkle_fw" ] || sparkle_fw="$candidate"
		case "$candidate" in
			"$launcher_build_root"/artifacts/*)
				[ -n "$sparkle_artifact" ] || sparkle_artifact="$candidate"
				relative="${candidate#"$launcher_build_root"/artifacts/}"
				case "$relative" in
					*[Mm][Aa][Cc][Oo][Ss]*) sparkle_artifact="$candidate"; break ;;
				esac
				;;
		esac
	done <<< "$sparkle_candidates"
	if [ -n "$sparkle_artifact" ]; then sparkle_fw="$sparkle_artifact"; fi
	[ -n "$sparkle_fw" ] || fail "Sparkle.framework not found under $LAUNCHER_DIR/.build — run 'swift build' in $LAUNCHER_DIR first."
	log "Bundling Sparkle.framework (source: $sparkle_fw)"
	cp -R "$sparkle_fw" "$APP_PATH/Contents/Frameworks/Sparkle.framework"

}

# The layout manager installs the Ergopti layouts offline from the keyboard-layout
# registry shipped with the app (layouts/engine/registry/registry.lua), which it
# resolves at the repository path mirrored under Resources: the folder of
# common/layouts/data/defaults.json (the manifest's layouts.registry) below
# Resources, the parent of the static tree. A build without it would need the
# network to install the very layouts it ships, so it fails.
bundle_layout_registry() {
	local static_root="$1"
	# shellcheck source=../../lib/_generated/paths.env
	. "$REPO_ROOT/manifest/_generated/paths.env"
	local src_dir="$REPO_ROOT/$P_LAYOUTS_REGISTRY"
	[ -f "$src_dir/index.json" ] || fail "Keyboard-layout registry index missing: $src_dir/index.json"
	local dest_dir="$static_root/../$P_LAYOUTS_REGISTRY"
	log "Bundling the keyboard-layout registry"
	mkdir -p "${dest_dir%/*}"
	rm -rf "$dest_dir"
	cp -R "$src_dir" "$dest_dir"
	# A layout whose licence refuses commercial use is downloaded by the app, never shipped.
	local download_only layout
	download_only="$(python3 "$REPO_ROOT/${P_TOOLS_BUILD}/release/check_layout_extension_payload.py" --download-only "$src_dir")" \
		|| fail "The download-only layouts could not be read from $src_dir/index.json"
	for layout in $download_only; do
		rm -r "${dest_dir:?}/$layout" || fail "The download-only layout $layout is not in $dest_dir"
	done
	[ -f "$dest_dir/index.json" ] || fail "Keyboard-layout registry was not packaged at $dest_dir"
}

# The shipped Ergopti pack (its suffixes, magic-key replacement, rolls and
# reductions) lives in the registry as files its manifest binds; the driver
# refuses a pack with a bound file missing, so the app would boot without them.
# The check reads the bindings from the source manifests and requires every
# bound file in the packaged registry with its source bytes.
verify_layout_extension_payload() {
	local static_root="$1"
	log "Verifying the layout extension hotstring payload"
	# shellcheck source=../../lib/_generated/paths.env
	. "$REPO_ROOT/manifest/_generated/paths.env"
	python3 "$REPO_ROOT/${P_TOOLS_BUILD}/release/check_layout_extension_payload.py" \
		"$REPO_ROOT/$P_LAYOUTS_REGISTRY" "$static_root/../$P_LAYOUTS_REGISTRY" \
		|| fail "The packaged layout registry lacks a bound extension hotstring file"
}

# Assemble the Ergopti.app skeleton, copy the launcher + Hammerspoon and stage
# the driver payload under Resources/apps/. The embedded Hammerspoon's
# bundle id is rewritten so its preferences land under our id.
assemble_app() {
	local launcher_bin="$1"
	log "Assembling $APP_PATH"
	mkdir -p "$APP_PATH/Contents/MacOS"
	mkdir -p "$APP_PATH/Contents/Resources/config"
	mkdir -p "$APP_PATH/Contents/Frameworks"
	mkdir -p "$APP_PATH/Contents/Library/LaunchAgents"

	# Move the downloaded Hammerspoon into Frameworks/. We move (not copy) to
	# keep the build dir small and to avoid duplicating ~250 MB.
	mv "$BUILD_DIR/Hammerspoon.app" "$APP_PATH/Contents/Frameworks/$ERGOPTI_APP_ENGINE_BUNDLE"

	# Rewrite the embedded Hammerspoon's bundle id so its NSUserDefaults land
	# under the dedicated child identity used by the launcher's CFPreferences.
	# Without this rewrite a stock Hammerspoon install on the same machine
	# would share its preferences with our embedded instance and overwrite
	# the config-dir override on every launch.
	local hs_plist="$APP_PATH/Contents/Frameworks/$ERGOPTI_APP_ENGINE_BUNDLE/Contents/Info.plist"
	[ -f "$hs_plist" ] || fail "embedded Hammerspoon Info.plist missing."
	plutil -replace CFBundleIdentifier -string "$HAMMERSPOON_BUNDLE_ID" "$hs_plist"
	# The engine's folder and executable carry the names identifiers.json declares
	# (app.engine_bundle, app.engine_executable), which the launcher and the Lua
	# runtime read: Activity Monitor and the privacy lists name the process by them.
	local upstream_executable
	upstream_executable="$(plutil -extract CFBundleExecutable raw "$hs_plist")" \
		|| fail "embedded Hammerspoon Info.plist has no CFBundleExecutable."
	if [ "$upstream_executable" != "$ERGOPTI_APP_ENGINE_EXECUTABLE" ]; then
		local engine_macos="$APP_PATH/Contents/Frameworks/$ERGOPTI_APP_ENGINE_BUNDLE/Contents/MacOS"
		mv "$engine_macos/$upstream_executable" "$engine_macos/$ERGOPTI_APP_ENGINE_EXECUTABLE" \
			|| fail "The embedded engine executable could not be renamed to $ERGOPTI_APP_ENGINE_EXECUTABLE."
		plutil -replace CFBundleExecutable -string "$ERGOPTI_APP_ENGINE_EXECUTABLE" "$hs_plist"
	fi
	# The engine never has a Dock tile of its own: stated here rather than
	# inherited from the upstream plist, so a Hammerspoon release that drops the
	# key cannot bring a tile back (check_background_bundles proves it).
	plutil -replace LSUIElement -bool true "$hs_plist"
	# The embedded engine is what macOS names in Accessibility, Input
	# Monitoring and Notifications: it carries the application's own name, so
	# the user authorizes one app, never a « Hammerspoon » they did not install.
	plutil -replace CFBundleName -string "$ERGOPTI_APP_NAME" "$hs_plist"
	plutil -replace CFBundleDisplayName -string "$ERGOPTI_APP_NAME" "$hs_plist"
	# Its permission prompts and localized names say so too.
	name_embedded_engine "$APP_PATH/Contents/Frameworks/$ERGOPTI_APP_ENGINE_BUNDLE"
	empty_engine_api_documentation "$APP_PATH/Contents/Frameworks/$ERGOPTI_APP_ENGINE_BUNDLE"
	# It also shows under that name in Get Info: it states the application's
	# copyright and keeps Hammerspoon's own, which its MIT licence requires.
	local hs_copyright
	hs_copyright="$(plutil -extract NSHumanReadableCopyright raw "$hs_plist")" \
		|| fail "embedded Hammerspoon Info.plist has no NSHumanReadableCopyright."
	plutil -replace NSHumanReadableCopyright -string "$APP_COPYRIGHT Includes Hammerspoon: $hs_copyright" "$hs_plist"

	# Disarm the embedded Hammerspoon's own Sparkle so it never tries to
	# update itself behind our back. Updates are owned exclusively by the
	# launcher's Sparkle instance, which targets the app's release feed.
	disarm_bundle_sparkle "$hs_plist"

	assemble_native_runtime "$launcher_bin"

	# Mirror the dev tree under Contents/Resources/ at the SAME repo-relative
	# layout ({ergoptia}/...) so every Lua path resolves identically in
	# the bundle and in a dev checkout — hs.configdir-relative walks,
	# ``locale.lua``'s gsub("/{ergoptia.macos}$"), models_manager_mlx's
	# project_root + "/{ergoptia.macos}", etc. — with no code change.
	# The MJConfigDir we point Hammerspoon at is the embedded
	# ``{ergoptia.macos}`` subtree.
	local res="$APP_PATH/Contents/Resources"
	# shellcheck source=../../lib/_generated/paths.env
	. "$REPO_ROOT/manifest/_generated/paths.env"
	# The static root is the folder that holds the app folder, as in the clone.
	local static_root="$res/${P_ERGOPTIA%/*}"
	# The folder that holds the driver and the shared tree side by side.
	local app_root="$res/${P_ERGOPTIA_SHARED%/*}"
	mkdir -p "$static_root"

	# The driver, the shared tree and the images the runtime opens, from the one
	# payload manifest ({tools.build}/macos/macos-bundle-manifest.json): tracked files
	# only, minus the groups no runtime path reads (tests, documentation, debug
	# symbols, developer tooling, the launcher sources, website images).
	# {tools.test}/test-macos-bundle-payload.cjs proves every runtime reference
	# still resolves in this set.
	node "$REPO_ROOT/${P_TOOLS_BUILD}/macos/macos-bundle-payload.cjs" stage "$REPO_ROOT" "$static_root"
	# The droplets' compiled AppleScript comes from the source just staged, never
	# from the repository: a committed one kept a password on the command line
	# after its source was fixed. Before codesign seals the resources.
	local action
	for action in compile verify; do
		python3 "$REPO_ROOT/${P_TOOLS_BUILD}/macos/compile-macos-applescripts.py" "$action" "$app_root/macos" \
			|| fail "The bundled AppleScripts failed to $action."
	done
	# What the swap script of an installed version looks for in this one.
	bash "$REPO_ROOT/${P_TOOLS_BUILD}/macos/release/add-macos-published-update-probes.sh" "$res" "$app_root/macos" \
		|| fail "The probes of the published updaters could not be added."
	# The app's Lua carries no comment; every statement keeps its line number, so
	# a trace names the repository's lines. Before codesign seals the resources.
	node "$REPO_ROOT/${P_TOOLS_BUILD}/release/compact-lua-payload.cjs" "$app_root" \
		|| fail "The staged Lua sources could not be compacted."
	# Its pages and data carry none either, by the rule the three computers share.
	# Real parsers find the comments: the locked packages, when the clone has none.
	[ -d "$REPO_ROOT/node_modules" ] \
		|| npm ci --prefix "$REPO_ROOT" --ignore-scripts --no-audit --no-fund \
		|| fail "The packages that read the pages could not be installed."
	node "$REPO_ROOT/${P_TOOLS_BUILD}/release/compact-bundle-sources.cjs" macos --tree "$app_root/common" \
		|| fail "The staged pages could not be compacted."
	# Generated metadata has actual native archive identities; no catalogue is
	# committed or inferred from a version. A local build may omit this optional
	# runtime, but a supplied producer-input directory must qualify both hosts.
	if [ -n "${ERGOPTI_MANAGED_OLLAMA_INPUTS:-}" ]; then
		python3 "$REPO_ROOT/${P_TOOLS_BUILD}/macos/managed-ollama/stage-macos-managed-ollama-inputs.py" \
			--repository "$REPO_ROOT" --inputs "$ERGOPTI_MANAGED_OLLAMA_INPUTS" \
			--source "${ERGOPTI_OLLAMA_SOURCE:?native source inputs are required}" \
			--official-archive "${ERGOPTI_OLLAMA_OFFICIAL_ARCHIVE:?official archive is required}" \
			--go "${ERGOPTI_MANAGED_OLLAMA_GO:?absolute pinned Go is required}" \
			--release "${ERGOPTI_RELEASE:-false}" --release-tag "${ERGOPTI_RELEASE_TAG:-}" \
			--release-version "${ERGOPTI_RELEASE_VERSION:-}" --release-channel "$ERGOPTI_CHANNEL" \
			--reused-arm64-commit "${ERGOPTI_OLLAMA_REUSED_ARM64_COMMIT:-}" \
			--output "$app_root/common/ai/data/managed_ollama_release.json"
	fi
	# The bundle has no .git: the stamp is how the driver's diagnostics name the
	# commit this app was built from. Written before codesign seals the resources.
	bash "$REPO_ROOT/${P_TOOLS_BUILD}/release/write_build_stamp.sh" write "$app_root/common"

	bundle_layout_registry "$static_root"
	verify_layout_extension_payload "$static_root"
}



# The owned runtime, the default on macOS, starts its capture through the
# native module above; without it the capture is refused and the tap-holds
# stay off (v1.0.10 shipped without it, as only the runtime build compiled it).
# The compile reuses that build's own module roster, against the Lua headers
# bundle-macos-luasocket.sh verified, so it runs after it; codesign_app signs it.
build_installed_source_module() {
	log "Building the installed physical source module"
	python3 "$REPO_ROOT/${P_TOOLS_BUILD}/remap-runtime/publisher/build_installed_source_module.py" \
		--repository "$REPO_ROOT" --lua-build "$BUILD_DIR/luasocket-build" \
		--work "$BUILD_DIR/installed-source-module" \
		--output "$APP_PATH/Contents/Resources/${P_ERGOPTIA_MACOS}/$INSTALLED_SOURCE_MODULE" \
		|| fail "The installed physical source module could not be built."
}


# ===========================================
# ===========================================
# ======= 6/ Icon generation ================
# ===========================================
# ===========================================

# Convert the app icon master into a .icns icon set. iconutil only accepts
# a .iconset folder containing multiple sizes named per Apple's convention,
# so we synthesize them with sips on the fly.
#
# The master is logo_macos_app_icon.png ({tools.codegen}/app/codegen-macos-app-icon.cjs):
# the logo clipped to the 824 px rounded body of the 1024 px app icon grid. The
# full-bleed square logo it replaces made macOS 26 shrink the icon onto a white
# rounded plate in Finder and Quick Look (field report 2026-11-23).
build_icon() {
	log "Generating Ergoptia.icns from logo_macos_app_icon.png"
	# shellcheck source=../../lib/_generated/paths.env
	. "$REPO_ROOT/manifest/_generated/paths.env"
	local src="$REPO_ROOT/$P_SITE_IMG/logo/logo_macos_app_icon.png"
	[ -f "$src" ] || fail "icon source missing: $src"
	local iconset="$BUILD_DIR/Ergoptia.iconset"
	rm -rf "$iconset"
	mkdir -p "$iconset"
	# Apple wants @1x and @2x for each of 16, 32, 128, 256, 512 pixel sizes.
	for size in 16 32 128 256 512; do
		sips -z "$size" "$size"   "$src" --out "$iconset/icon_${size}x${size}.png"     >/dev/null
		double=$((size * 2))
		sips -z "$double" "$double" "$src" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
	done
	iconutil -c icns "$iconset" -o "$APP_PATH/Contents/Resources/Ergoptia.icns"

	# The embedded engine shows its own icon in its dialogs, notifications and
	# the privacy lists, and that was Hammerspoon's hammer (field report
	# 2026-11-23). It now carries ErgoptiPlus' icon: CFBundleIconName would
	# make macOS read Hammerspoon's asset catalogue first, so it goes.
	local hs_app="$APP_PATH/Contents/Frameworks/$ERGOPTI_APP_ENGINE_BUNDLE"
	local hs_plist="$hs_app/Contents/Info.plist"
	[ -f "$hs_plist" ] || fail "embedded Hammerspoon Info.plist missing."
	cp "$APP_PATH/Contents/Resources/Ergoptia.icns" "$hs_app/Contents/Resources/Ergoptia.icns"
	plutil -replace CFBundleIconFile -string "Ergoptia" "$hs_plist"
	if plutil -extract CFBundleIconName raw "$hs_plist" >/dev/null 2>&1; then
		plutil -remove CFBundleIconName "$hs_plist"
	fi
}




# =====================================================
# =====================================================
# ======= 7/ Info.plist generation ====================
# =====================================================
# =====================================================

# Build the launcher's Info.plist from scratch via plutil. Doing it here
# (rather than via a static template + sed) keeps every key visible in one
# place and avoids the template-with-secrets-in-it antipattern.
generate_info_plist() {
	local plist="$APP_PATH/Contents/Info.plist"
	log "Generating $plist"
	cat > "$plist" <<-PLIST
		<?xml version="1.0" encoding="UTF-8"?>
		<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
		<plist version="1.0">
		<dict>
			<key>CFBundleName</key>                   <string>Ergoptia</string>
			<key>CFBundleDisplayName</key>            <string>Ergoptia</string>
			<key>CFBundleExecutable</key>             <string>Ergoptia</string>
			<key>CFBundleIdentifier</key>             <string>$BUNDLE_ID</string>
			<key>CFBundlePackageType</key>            <string>APPL</string>
			<key>CFBundleShortVersionString</key>     <string>$ERGOPTI_VERSION</string>
			<key>CFBundleVersion</key>                <string>$ERGOPTI_BUILD</string>
			<key>CFBundleIconFile</key>               <string>Ergoptia</string>
			<key>CFBundleDevelopmentRegion</key>      <string>en</string>
			<key>CFBundleLocalizations</key>          <array>$LAUNCHER_LOCALIZATIONS</array>
			<key>LSMinimumSystemVersion</key>         <string>$MINIMUM_MACOS</string>
			<key>LSUIElement</key>                    <false/>
			<key>LSMultipleInstancesProhibited</key>  <true/>
			<key>NSHighResolutionCapable</key>        <true/>
			<key>NSSupportsAutomaticGraphicsSwitching</key> <true/>
			<key>NSPrincipalClass</key>               <string>NSApplication</string>
			<!-- The native PAC fetch is a URLSession in this bundle, and a company PAC is
			     often served over plain http. Without this key App Transport Security
			     refuses the request, the whole proxy lookup fails and every managed
			     download stops (issue #101). Downloads themselves stay https and pinned. -->
			<key>NSAppTransportSecurity</key>
			<dict>
				<key>NSAllowsArbitraryLoads</key>     <true/>
			</dict>
			<key>CFBundleURLTypes</key>
			<array>
				<dict>
					<key>CFBundleURLName</key>           <string>${BUNDLE_ID}.updater</string>
					<key>CFBundleURLSchemes</key>
					<array><string>ergoptiplus</string></array>
				</dict>
			</array>

			<!-- Sparkle wiring. SUFeedURL points at a channel-scoped appcast
			     on the mutable feed branch. SUPublicEDKey must match the
			     private key the CI signing step uses. Sparkle schedules no
			     check and never installs silently: the Lua driver owns the
			     cadence (updater/engine/auto_check.lua), and Sparkle checks,
			     downloads and installs only when the menu asks. -->
			<key>SUFeedURL</key>                      <string>https://raw.githubusercontent.com/$GH_OWNER/$GH_REPO/sparkle-appcasts/appcast-$ERGOPTI_CHANNEL.xml</string>
			<key>SUPublicEDKey</key>                  <string>$SPARKLE_PUBLIC_KEY</string>
			<key>SUEnableAutomaticChecks</key>        <false/>
			<key>SUAllowsAutomaticUpdates</key>       <false/>
		</dict>
		</plist>
	PLIST
	# Set through plutil, which escapes them, rather than spliced into the XML.
	plutil -replace NSHumanReadableCopyright -string "$APP_COPYRIGHT" "$plist"
	plutil -replace LSApplicationCategoryType -string "$APP_CATEGORY" "$plist"
	plutil -lint "$plist" >/dev/null || fail "Generated Info.plist failed plutil -lint."
}




# ===============================================
# ===============================================
# ======= 8/ Codesign + zip =====================
# ===============================================
# ===============================================

# "-" signs ad hoc. setup_signing_identity() replaces it with the SHA-1 of the
# imported certificate, which codesign reads as an exact identity and not as a
# name that could match another certificate of the search list.
SIGN_IDENTITY="-"
# Temporary keychain holding the imported identity; empty while signing ad hoc.
SIGNING_KEYCHAIN=""
SIGNING_WORK_DIR=""

# Reject half a signing configuration before the long build starts: one
# variable without the other is a secret that failed to reach this run, and
# signing ad hoc there would silently cost every user their permissions.
check_signing_configuration() {
	if [ -n "$MACOS_SIGNING_CERTIFICATE_BASE64" ] && [ -z "$MACOS_SIGNING_CERTIFICATE_PASSWORD" ]; then
		fail "MACOS_SIGNING_CERTIFICATE_BASE64 is set without MACOS_SIGNING_CERTIFICATE_PASSWORD; set both or neither."
	fi
	if [ -z "$MACOS_SIGNING_CERTIFICATE_BASE64" ] && [ -n "$MACOS_SIGNING_CERTIFICATE_PASSWORD" ]; then
		fail "MACOS_SIGNING_CERTIFICATE_PASSWORD is set without MACOS_SIGNING_CERTIFICATE_BASE64; set both or neither."
	fi
}

# Delete the temporary keychain, which also removes it from the search list.
# Runs from the EXIT trap: a keychain that survives would leave the private key
# on the build host, so a failed deletion fails the build.
cleanup_signing_identity() {
	[ -n "$SIGNING_KEYCHAIN" ] || return 0
	local keychain="$SIGNING_KEYCHAIN"
	SIGNING_KEYCHAIN=""
	if ! security delete-keychain "$keychain"; then
		printf '[macos-build] ERROR: could not delete the signing keychain %s\n' "$keychain" >&2
		rm -rf "$SIGNING_WORK_DIR"
		exit 1
	fi
	rm -rf "$SIGNING_WORK_DIR"
	log "Signing keychain deleted"
}

# Say, loudly, what an ad hoc build costs the people who install it.
warn_ad_hoc_signing() {
	log "WARNING: ================================================================"
	log "WARNING: No MACOS_SIGNING_CERTIFICATE_BASE64 / _PASSWORD: signing AD HOC."
	log "WARNING: An ad hoc signature is a new code identity on every build: macOS"
	log "WARNING: will NOT carry the Accessibility, Screen Recording, Automation and"
	log "WARNING: Login Items grants over to this build; users re-grant each one."
	log "WARNING: Create a stable identity once with"
	log "WARNING: ${P_TOOLS_BUILD}/macos/release/create_macos_signing_identity.sh and set both variables."
	log "WARNING: ================================================================"
}

# Import the .p12 into a temporary keychain that codesign may use without a
# prompt, and select its one code-signing identity by certificate SHA-1.
setup_signing_identity() {
	[ "$SIGN_IDENTITY" = "-" ] && [ -z "$SIGNING_KEYCHAIN" ] \
		|| fail "The signing identity is already initialized."
	check_signing_configuration
	if [ -z "$MACOS_SIGNING_CERTIFICATE_BASE64" ]; then
		warn_ad_hoc_signing
		return 0
	fi
	require_cmd security
	SIGNING_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ergopti-signing.XXXXXX")"
	SIGNING_KEYCHAIN="$SIGNING_WORK_DIR/ergopti-signing.keychain-db"
	trap cleanup_signing_identity EXIT
	log "Signing keychain created: $SIGNING_KEYCHAIN"

	local keychain_password
	keychain_password="$(od -An -tx1 -N24 /dev/urandom | tr -d ' \n')"
	[ "${#keychain_password}" -eq 48 ] || fail "Could not generate the signing keychain password."
	local p12="$SIGNING_WORK_DIR/identity.p12"
	(umask 077 && printf '%s' "$MACOS_SIGNING_CERTIFICATE_BASE64" | base64 --decode > "$p12") \
		|| fail "MACOS_SIGNING_CERTIFICATE_BASE64 is not valid base64."
	[ -s "$p12" ] || fail "MACOS_SIGNING_CERTIFICATE_BASE64 decoded to an empty file."

	security create-keychain -p "$keychain_password" "$SIGNING_KEYCHAIN" \
		|| fail "security create-keychain failed."
	# No automatic lock during the build: a locked keychain fails codesign
	# with errSecInternalComponent halfway through the bundle.
	security set-keychain-settings -lut 21600 "$SIGNING_KEYCHAIN" \
		|| fail "security set-keychain-settings failed."
	security unlock-keychain -p "$keychain_password" "$SIGNING_KEYCHAIN" \
		|| fail "security unlock-keychain failed."
	local search_list=("$SIGNING_KEYCHAIN") existing line
	existing="$(security list-keychains -d user)" || fail "security list-keychains failed."
	while IFS= read -r line; do
		line="${line#"${line%%[![:space:]]*}"}"
		line="${line#\"}"
		line="${line%\"}"
		[ -n "$line" ] && search_list+=("$line")
	done <<< "$existing"
	security list-keychains -d user -s "${search_list[@]}" \
		|| fail "security list-keychains could not add the signing keychain."
	security import "$p12" -k "$SIGNING_KEYCHAIN" -f pkcs12 \
		-P "$MACOS_SIGNING_CERTIFICATE_PASSWORD" -T /usr/bin/codesign >/dev/null \
		|| fail "security import rejected the certificate: check MACOS_SIGNING_CERTIFICATE_PASSWORD and that the .p12 came from create_macos_signing_identity.sh."
	rm -f "$p12"
	security set-key-partition-list -S apple-tool:,apple:,codesign: -s \
		-k "$keychain_password" "$SIGNING_KEYCHAIN" >/dev/null \
		|| fail "security set-key-partition-list failed."

	# Without -v: a self-signed certificate is not trusted, and -v lists only
	# trusted identities. codesign signs with it all the same.
	local identities hashes count
	identities="$(security find-identity -p codesigning "$SIGNING_KEYCHAIN")" \
		|| fail "security find-identity failed."
	hashes="$(printf '%s\n' "$identities" \
		| sed -nE 's/^[[:space:]]*[0-9]+\)[[:space:]]+([0-9A-Fa-f]{40})[[:space:]].*$/\1/p' \
		| sort -u)"
	count="$(printf '%s' "$hashes" | grep -c . || true)"
	[ "$count" -eq 1 ] \
		|| fail "Expected exactly one code-signing identity in the imported .p12, found $count."
	SIGN_IDENTITY="$hashes"
	log "Signing with the stable certificate SHA-1 $SIGN_IDENTITY"
}

# Every signature of the bundle goes through here, so no object can be left
# ad hoc once a certificate is imported. A self-signed certificate gets no
# secure timestamp: Apple's timestamp service only serves its own chains.
sign_code() {
	if [ "$SIGN_IDENTITY" = "-" ]; then
		codesign --force --sign - "$@"
	else
		codesign --force --sign "$SIGN_IDENTITY" --keychain "$SIGNING_KEYCHAIN" --timestamp=none "$@"
	fi
}

# Prove the seal, then print the designated requirement: it is what TCC and
# Login Items store, so the CI log shows whether the next build will match it.
verify_app_signature() {
	local bundle="$1"
	codesign --verify --strict --deep --verbose=2 "$bundle" || fail "codesign --verify failed for $bundle"
	local requirement
	requirement="$(codesign -d -r- "$bundle" 2>&1)" || fail "codesign could not read the requirement of $bundle"
	log "Designated requirement of $bundle:"
	while IFS= read -r line; do log "  $line"; done <<< "$requirement"
	if [ "$SIGN_IDENTITY" = "-" ]; then
		log "WARNING: ad hoc requirement (cdhash): the next build will not match it."
		return 0
	fi
	# A self-signed leaf is also its root, so codesign may name either.
	local anchored
	anchored="$(printf '%s\n' "$requirement" | grep -Eic "certificate (leaf|root) = H\"$SIGN_IDENTITY\"" || true)"
	[ "$anchored" -ge 1 ] \
		|| fail "The designated requirement of $bundle does not name the certificate $SIGN_IDENTITY."
}

# Seal the shared runtime without depending on an embedded Hammerspoon bundle.
codesign_native_runtime() {
	if [ "${ERGOPTI_AUTOMATION_QUERY_CI_PUBLISH:-0}" = "1" ]; then
		python3 "$REPO_ROOT/${P_TOOLS_BUILD}/remap-runtime/publisher/automation_query_ci_publisher.py" copied \
			--root "$REPO_ROOT" --directory "$BUILD_DIR/automation-query-ci" --app "$APP_PATH"
	fi
	local entitlements="$LAUNCHER_DIR/Ergoptia.entitlements"
	[ -f "$entitlements" ] || fail "Entitlements file missing: $entitlements"
	sign_code --deep "$APP_PATH/Contents/Frameworks/Sparkle.framework"
	local automation_query="$APP_PATH/Contents/MacOS/ErgoptiAutomationQuery"
	[ -f "$automation_query" ] || fail "Native automation query helper is missing."
	sign_code --identifier "$BUNDLE_ID.automation-query" --entitlements "$entitlements" "$automation_query"

	local switcher="$APP_PATH/Contents/MacOS/SystemSwitcherState"
	[ -f "$switcher" ] || fail "Native switcher state helper is missing."
	sign_code --identifier "$BUNDLE_ID.system-switcher-state" "$switcher"
	if [ "${RELAY_SKIPPED:-0}" != 1 ]; then
		local relay="$APP_PATH/Contents/MacOS/ergopti-proxy-relay"
		[ -f "$relay" ] || fail "Proxy sign-in relay is missing."
		sign_code --identifier "$BUNDLE_ID.proxy-relay" "$relay"
	fi
	mkdir -p "$APP_PATH/Contents/Resources"
	sha256_file_digest "$switcher" > "$APP_PATH/Contents/Resources/system-switcher-state.sha256"

	# Signing the bundle host also inspects its nested code; sign helpers first.
	# Retain the launcher's stable identifier and entitlements.
	sign_code \
		--identifier "$BUNDLE_ID" \
		--entitlements "$entitlements" \
		"$APP_PATH/Contents/MacOS/Ergoptia"

	if [ "${ERGOPTI_AUTOMATION_QUERY_CI_PUBLISH:-0}" = "1" ]; then
		python3 "$REPO_ROOT/${P_TOOLS_BUILD}/remap-runtime/publisher/automation_query_ci_publisher.py" seal \
			--root "$REPO_ROOT" --directory "$BUILD_DIR/automation-query-ci" --app "$APP_PATH"
	fi

	# Sign the outer bundle. --identifier here pins the bundle's own identity.
	sign_code \
		--identifier "$BUNDLE_ID" \
		"$APP_PATH"
	if [ "${ERGOPTI_AUTOMATION_QUERY_CI_PUBLISH:-0}" = "1" ]; then
		python3 "$REPO_ROOT/${P_TOOLS_BUILD}/remap-runtime/publisher/automation_query_ci_publisher.py" verify \
			--root "$REPO_ROOT" --directory "$BUILD_DIR/automation-query-ci" --app "$APP_PATH"
	fi
}

# Sign the app with an explicit --identifier anchored to the bundle ID. The
# identifier alone does not make TCC recognise the next build: an ad hoc
# designated requirement is the code hash (cdhash), which changes on every
# build. Only a stable certificate (setup_signing_identity) turns the
# requirement into identifier + certificate hash, which every later build
# signed with that certificate satisfies.
#
# The entitlements file is included so the launcher binary carries an explicit
# com.apple.security.automation.apple-events claim. Without it some macOS
# versions pop an extra automation-permission dialog on first use.
codesign_app() {
	if [ "$SIGN_IDENTITY" = "-" ]; then
		log "Codesigning $ERGOPTI_APP_BUNDLE (ad hoc, identifier: $BUNDLE_ID)"
	else
		log "Codesigning $ERGOPTI_APP_BUNDLE (certificate $SIGN_IDENTITY, identifier: $BUNDLE_ID)"
	fi
	# Sign nested code first so the host-level pass finds it already valid.
	# bundle-macos-luasocket.sh builds it into the bundled driver tree.
	local driver_root="$APP_PATH/Contents/Resources/${P_ERGOPTIA_MACOS}"
	local luasocket="$driver_root/socket/core.so"
	[ -f "$luasocket" ] || fail "Bundled LuaSocket extension missing: $luasocket"
	sign_code "$luasocket"
	# The launcher admits this module only under its own fixed identifier and the
	# app's certificate leaf (OwnedRuntimeInstallOwner.swift); ad hoc it loads but
	# refuses to start a capture, like every owned runtime part of such a build.
	local installed_source="$driver_root/$INSTALLED_SOURCE_MODULE"
	[ -f "$installed_source" ] || fail "Installed physical source module missing: $installed_source"
	sign_code --identifier "$ERGOPTI_SIGNING_ID_INSTALLED_PHYSICAL_SOURCE" "$installed_source"
	sign_code --deep "$APP_PATH/Contents/Frameworks/$ERGOPTI_APP_ENGINE_BUNDLE"

	codesign_native_runtime

}

# Package only the source-native helper here. Its existing ZIP stays separate
# from the full release archive owner; maximum deflate and symbolic links remain
# unchanged for checkout startup and helper installation.
zip_app() {
	log "Zipping $APP_PATH → $ZIP_PATH"
	(cd "$BUILD_DIR" && zip -qry -9 "$(basename "$ZIP_PATH")" "$(basename "$APP_PATH")")
	[ -f "$ZIP_PATH" ] || fail "Zip did not produce expected output."
}

# Refuses the build when a bundle inside the app other than the app itself
# could show a Dock tile: each helper must declare LSUIElement or
# LSBackgroundOnly (macos_background_bundles.py beside this script, field
# report 2026-12-20).
check_background_bundles() {
	python3 "$BUILD_SCRIPT_DIR/macos_background_bundles.py" check "$APP_PATH" --main "$APP_PATH" \
		|| fail "A helper bundle inside $APP_PATH could show a Dock tile."
}




# ==========================================
# ==========================================
# ======= 9/ Entrypoint ===================
# ==========================================
# ==========================================

# Produce the native runtime used by a Git checkout without acquiring any of
# the full application's bundled drivers, language runtimes or model engines.
build_native_helper() {
	for cmd in swift xcrun shasum awk lipo codesign plutil zip find go python3; do require_cmd "$cmd"; done
	check_signing_configuration
	BUILD_DIR="$REPO_ROOT/build/macos-native-helper"
	APP_PATH="$BUILD_DIR/$ERGOPTI_APP_BUNDLE"
	ZIP_PATH="$BUILD_DIR/$ERGOPTI_APP_BUNDLE.zip"
	[ ! -e "$BUILD_DIR" ] && [ ! -L "$BUILD_DIR" ] \
		|| fail "Native helper output already exists: $BUILD_DIR"
	mkdir -p "$BUILD_DIR"
	local launcher_bin
	launcher_bin="$(build_launcher)"
	assemble_native_runtime "$launcher_bin"
	generate_info_plist
	local plist="$APP_PATH/Contents/Info.plist"
	# The helper is invoked only for headless roles; the Git checkout owns updates.
	for key in CFBundleIconFile CFBundleURLTypes SUPublicEDKey; do
		plutil -remove "$key" "$plist"
	done
	plutil -replace LSUIElement -bool true "$plist"
	disarm_bundle_sparkle "$plist"
	plutil -lint "$plist"
	setup_signing_identity
	codesign_native_runtime
	verify_app_signature "$APP_PATH"
	check_background_bundles
	zip_app
	log "Native helper ready: $ZIP_PATH"
}

main() {
	if [[ $# -eq 1 && "$1" == "--native-helper-only" ]]; then
		build_native_helper
		return
	fi
	[[ $# -eq 0 ]] || fail "Expected no arguments or --native-helper-only."
	check_dev_source_configuration
	select_launcher_archs
	for cmd in curl unzip zip ditto tar swift xcrun awk lipo codesign iconutil sips plutil shasum git node python3 osacompile osadecompile; do
		require_cmd "$cmd"
	done
	resolve_relay_go
	check_signing_configuration

	clean_build_dir
	download_hammerspoon
	local launcher_bin
	launcher_bin="$(build_launcher)"
	launcher_bin="${launcher_bin%%$'\n'*}"
	log "launcher_bin resolved: '$launcher_bin'"
	[ -f "$launcher_bin" ] || fail "launcher_bin does not exist: $launcher_bin"
	assemble_app "$launcher_bin"
	bash "$REPO_ROOT/${P_TOOLS_BUILD}/macos/bundle-macos-luasocket.sh" "$APP_PATH" "$BUILD_DIR/luasocket-build" \
		"$APP_PATH/Contents/Frameworks/$ERGOPTI_APP_ENGINE_BUNDLE"
	build_installed_source_module
	build_icon
	generate_info_plist
	[ "$ERGOPTI_DEV_SOURCE" != 1 ] || record_dev_source_root
	setup_signing_identity
	codesign_app
	verify_app_signature "$APP_PATH"
	verify_app_signature "$APP_PATH/Contents/Frameworks/$ERGOPTI_APP_ENGINE_BUNDLE"
	check_background_bundles
	# The archive producer refuses a developer app; none is ever published.
	if [ "$ERGOPTI_DEV_SOURCE" = 1 ]; then
		log "Developer source app ready (no release archive): $APP_PATH"
		log "  Lua source : $REPO_ROOT/${P_ERGOPTIA_MACOS}"
		return
	fi
	# Nothing is archived without every build output the payload manifest
	# requires: v1.0.10 shipped without the owned runtime's capture module.
	node "$REPO_ROOT/${P_TOOLS_BUILD}/macos/macos-bundle-payload.cjs" require-externals "$REPO_ROOT" "$APP_PATH"
	node "$REPO_ROOT/${P_TOOLS_BUILD}/macos/release/macos-release-archives.cjs" "$APP_PATH" "$BUILD_DIR"

	log "Done."
	log "  bundle      : $APP_PATH"
	log "  archives    : shared release_install.macos_archives"
	log "  version    : $ERGOPTI_VERSION ($ERGOPTI_BUILD)"
	log "  channel    : $ERGOPTI_CHANNEL"
	log "  hammerspoon: $HAMMERSPOON_VERSION"
}

main "$@"
