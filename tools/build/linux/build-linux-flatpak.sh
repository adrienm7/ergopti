#!/usr/bin/env bash
# tools/build/linux/build-linux-flatpak.sh
#
# Assembles a Flatpak of the Ergoptia Linux driver from the build/linux/ driver
# bundle. It generates, under build/linux/flatpak/:
#   - fr.ergopti.Ergoptia.yml                 the flatpak-builder manifest
#   - payload/lib/ergopti/                    the driver tree, with the shared
#                                             tree staged as its _shared child
#   - payload/bin/ergoptia                     the LUA_PATH wrapper
#   - payload/share/applications/*.desktop    the desktop entry
#   - payload/share/icons/.../*.png           the canonical desktop logo
#   - payload/share/metainfo/*.metainfo.xml   the AppStream metadata
# and, when flatpak-builder and flatpak are both installed, the single-file
# bundle build/linux/ergoptia-<version>.flatpak (via `flatpak build-bundle`).
#
# LUAJIT IS BUILT, NOT BORROWED. org.freedesktop.Platform does not ship LuaJIT,
# and the daemon is a LuaJIT program, so the manifest carries a luajit module
# that compiles it from upstream into /app. The manifest asserts /app/bin/luajit
# exists at the end of the build rather than discovering it is missing at the
# user's first launch.
#
# ---------------------------------------------------------------------------
# WHY THIS FLATPAK ASKS FOR --device=all, AND WHAT IT STILL CANNOT DO
# ---------------------------------------------------------------------------
# The daemon is an input driver. It READS /dev/input/event* to see keystrokes
# and WRITES /dev/uinput to inject the replacements. The Flatpak sandbox denies
# both by default and there is no narrower permission that grants them:
# --device=input exposes /dev/input only, and /dev/uinput is not under that
# tree, so injection — half the driver — would still fail. --device=all is the
# only permission that covers both, and it is broad: it exposes every device
# node in /dev, not the two this daemon needs. That is the honest cost of
# shipping an input daemon as a Flatpak, and it is stated here rather than
# buried in a manifest line.
#
# A FLATPAK INSTALL IS NOT SELF-SUFFICIENT. --device=all lifts the SANDBOX
# restriction; it cannot lift the HOST one. /dev/input/event* is root:input and
# unreadable by a normal user, and /dev/uinput does not exist at all until the
# uinput module is loaded. The sandbox cannot grant access to a device node the
# user could not open on the host either. So a Flatpak install ALSO needs the
# udev rule, the /etc/modules-load.d entry and the "input" + "uinput" group
# membership that {ergoptia.linux}/install.sh sets up:
#
#     bash install.sh --setup-perms      # on the HOST, once, then log out
#
# A user who installs only the Flatpak and skips that step gets a daemon that
# starts, logs one line and captures nothing. This is the single most likely
# support question about this package.
#
# FURTHER SANDBOX LIMITS, STATED RATHER THAN HIDDEN:
#   - Helper binaries the driver shells out to (xclip, wl-clipboard, xdotool,
#     wmctrl, yad) are host programs and are not in the runtime. Features that
#     depend on them degrade until each is added as a module here. Deliberately
#     NOT worked around with --talk-name=org.freedesktop.Flatpak: spawning on
#     the host is a sandbox escape, not a packaging fix.
#   - Same for shared libraries loaded through FFI at runtime: the tray dlopens
#     libayatana-appindicator, which the freedesktop runtime does not carry, so
#     the icon and menu stay absent until that library is added as a module too.
#   - Flatpak points XDG_CONFIG_HOME and XDG_DATA_HOME at ~/.var/app/<app-id>/,
#     and settings/engine/paths.lua honours both. The Flatpak therefore keeps its
#     own config and data there and does NOT read an existing ~/.config/<app folder>
#     left by a .deb, .rpm or install.sh install.
#   - Autostart is not the desktop entry's job here: a Flatpak autostarts via
#     the Background portal or a user-created ~/.config/autostart entry.
#
# Usage:
#   bash <this file>
#     (stage the manifest and payload, then build the .flatpak bundle)
#
#   bash <this file> --skip-flatpak
#     (stage and validate the structure only — needs no flatpak toolchain)

set -euo pipefail

SKIP_FLATPAK=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-flatpak) SKIP_FLATPAK=true; shift ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

# flatpak-builder 1.4 extracts a zip source (the SQLite amalgamation) with
# bsdunzip from libarchive, which its package does not depend on: without it
# the build fails at that module after compiling every earlier one.
if ! "$SKIP_FLATPAK"; then
  for producer in flatpak-builder flatpak bsdunzip; do
    if ! command -v "$producer" >/dev/null 2>&1; then
      echo "[ERR] $producer is required to build a Flatpak; use --skip-flatpak for staging only." >&2
      exit 69
    fi
  done
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
IFS= read -r -d '' PROJECT_ROOT < <(CDPATH= cd -Pe -- "${SCRIPT_DIR}/../../.." && printf '%s\0' "$PWD")
# shellcheck source=../../lib/_generated/paths.env
. "$PROJECT_ROOT/manifest/_generated/paths.env"
SHARED_RELATIVE="$P_ERGOPTIA_SHARED"
# The external hosts are declared once in _shared/core/text/data/identifiers.json.
# shellcheck source=/dev/null
. "$PROJECT_ROOT/${P_ERGOPTIA_SHARED}/core/text/_generated/identifiers.sh"
# A caller that runs several builds at once gives each its own output directory.
BUILD_DIR="${ERGOPTI_LINUX_BUILD_DIR:-$PROJECT_ROOT/build/linux}"
case "$BUILD_DIR" in
  /?*) ;;
  *) echo "[ERR] ERGOPTI_LINUX_BUILD_DIR must be an absolute path, got '$BUILD_DIR'" >&2; exit 1 ;;
esac
FLATPAK_DIR="$BUILD_DIR/flatpak"
PAYLOAD_DIR="$FLATPAK_DIR/payload"
REPO_DIR="$FLATPAK_DIR/repo"
BUILDER_DIR="$FLATPAK_DIR/build"
# flatpak-builder keeps each built module in its state directory under the
# module's own checksum, so a rebuild compiles only the modules whose inputs
# changed (the Ergopti payload) instead of LuaJIT and every network module. It
# sits beside the build directory: the driver build and step 2 below both wipe
# their own trees, and CI caches this one between runs.
FLATPAK_STATE_DIR="${BUILD_DIR%/}-flatpak-builder"
PACKAGE_NAME="ergoptia"
# The bundle branch. Flatpak needs one to address the ref in the local repo, and
# `stable` is what the manifest declares as its default-branch.
BRANCH="stable"

echo "=== ergoptia Flatpak packager ==="
echo ""

# ----------------------------------------------------------------------
# 1. Ensure the driver bundle exists
# ----------------------------------------------------------------------
if [ ! -d "$BUILD_DIR" ] || [ ! -f "$BUILD_DIR/linux/ergopti_hotstrings.lua" ]; then
  echo "[ERR] Driver bundle not found at $BUILD_DIR"
  echo "      Run 'bash ${P_TOOLS_BUILD}/linux/build-linux-driver.sh' first."
  exit 1
fi

echo "[OK] Driver bundle found: $(find "$BUILD_DIR/linux" -type f | wc -l) files"

# ----------------------------------------------------------------------
# 2. Create the flatpak staging tree
# ----------------------------------------------------------------------
rm -rf "$FLATPAK_DIR"
mkdir -p "$PAYLOAD_DIR/lib/ergopti"
mkdir -p "$PAYLOAD_DIR/bin"
mkdir -p "$PAYLOAD_DIR/share/applications"
mkdir -p "$PAYLOAD_DIR/share/icons/hicolor/512x512/apps"
mkdir -p "$PAYLOAD_DIR/share/metainfo"

# ----------------------------------------------------------------------
# 3. The flatpak-builder manifest
# ----------------------------------------------------------------------
# The manifest is the single source of truth for the app id: the shell reads it
# back below instead of declaring its own copy, so the two cannot drift.
MANIFEST_FILE="$FLATPAK_DIR/fr.ergopti.Ergoptia.yml"

cat > "$MANIFEST_FILE" << 'MANIFEST_EOF'
# Generated by build-linux-flatpak.sh — do not edit by hand.
app-id: fr.ergopti.Ergoptia
default-branch: stable

# Pinned deliberately: the runtime version decides which glib, GTK and libc the
# daemon and its D-Bus tooling see, and a floating version turns an unrelated
# runtime release into an app bug report.
runtime: org.freedesktop.Platform
runtime-version: '24.08'
sdk: org.freedesktop.Sdk
# The proxy sign-in relay ({ergoptia.docs}/design/proxy-auth-relay.md) is Go: it is built
# with the SDK's own toolchain, like every other ELF in /app.
sdk-extensions:
  - org.freedesktop.Sdk.Extension.golang

command: ergoptia

finish-args:
  # THE BROAD ONE, AND THE REASON IT IS NOT NEGOTIABLE.
  # The daemon reads /dev/input/event* (evdev) and writes /dev/uinput to inject
  # keystrokes. --device=input covers /dev/input only; /dev/uinput sits outside
  # that tree, so with anything narrower the daemon can observe and never type.
  # --device=all is the only permission that grants both, and it exposes all of
  # /dev — a real cost, accepted here because an input daemon cannot work
  # without raw device access. See the header of the generating script.
  - --device=all
  # Display server: Wayland when there is one, X11 otherwise. --share=ipc is
  # what makes the X11 fallback usable rather than merely present.
  - --socket=wayland
  - --socket=fallback-x11
  - --share=ipc
  # The session bus carries both halves of the user-facing surface: the tray
  # owns a StatusNotifierItem name on it and hands its menu to the panel's
  # StatusNotifierWatcher, and notifications go to org.freedesktop.Notifications.
  # This is full session-bus access, which is broader than a pair of name
  # policies would be; libayatana-appindicator picks a fresh
  # org.kde.StatusNotifierItem-<pid>-<n> name per instance, so an --own-name
  # filter would have to be a wildcard anyway.
  - --socket=session-bus
  # The LLM features talk to a local Ollama on 127.0.0.1. A sandbox without
  # --share=network gets its own network namespace, where the host's loopback
  # is not the app's loopback and every request fails to connect.
  - --share=network

cleanup:
  - /include
  - /lib/pkgconfig
  - /share/man
  - '*.a'
  - '*.la'

modules:
  # org.freedesktop.Platform does not ship LuaJIT, and the daemon is a LuaJIT
  # program — so it is built here rather than assumed, from the v2.1 commit
  # pinned in linux_native_runtime.json (owned runtimes: LuaJIT is PIN).
  - name: luajit
    buildsystem: simple
    build-commands:
      - make amalg PREFIX=/app
      - make install PREFIX=/app
      # `make install` installs luajit-<version> and symlinks `luajit` to it.
      # The wrapper execs the unversioned name, so assert it here: a missing
      # symlink must fail the build, not the user's first launch.
      - test -x /app/bin/luajit
    sources:
      - type: git
MANIFEST_EOF
# The pinned source is read from the runtime catalogue, the one place the other
# owned modules are pinned too.
node - "$PROJECT_ROOT/$SHARED_RELATIVE/core/network/data/linux_native_runtime.json" >> "$MANIFEST_FILE" << 'LUAJIT_SOURCE_EOF'
const source = require(process.argv[2]).network_runtime.portable.flatpak_sources.luajit;
process.stdout.write(`        url: ${source.url}\n        commit: ${source.commit}\n\n`);
LUAJIT_SOURCE_EOF
# Additional native modules come from the canonical runtime generator, using
# exact upstream commits/distribution hashes. Do not maintain a second recipe.
node - "$PROJECT_ROOT" "$P_TOOLS_CODEGEN/network/codegen-linux-native-runtime.cjs" >> "$MANIFEST_FILE" << 'NETWORK_MODULES_EOF'
const fs = require('node:fs');
const path = require('node:path');
const root = process.argv[2];
const generator = require(path.join(root, process.argv[3]));
const data = JSON.parse(fs.readFileSync(path.join(root, generator.SOURCE), 'utf8'));
process.stdout.write(generator.flatpakModules(data));
NETWORK_MODULES_EOF
cat >> "$MANIFEST_FILE" << 'MANIFEST_EOF'
  # The driver payload, staged by the generating script. `type: dir` copies the
  # CONTENTS of payload/ into the build directory, so these paths are relative
  # to that: lib/, bin/, share/.
  - name: ergopti
    buildsystem: simple
    build-commands:
      - install -d /app/lib/ergopti
      # The shared tree is staged as a CHILD of the driver root (/app/lib/ergopti/_shared),
      # matching what build-linux-deb.sh installs under /usr/lib/ergopti.
      # The compiler and libc are the declared SDK's target, not the build host.
      - mkdir -p native-output
      - bash native_build/build/native/build-linux-native-output.sh --source-directory "$PWD/lib/ergopti/updater/native" --output-directory "$PWD/native-output"
      - cp -r lib/ergopti/. /app/lib/ergopti/
      - install -Dm755 native-output/libergopti_archive_publication.so /app/lib/ergopti/bin/libergopti_archive_publication.so
      # The relay from its Go sources, staged beside the payload and never installed, offline (standard library only),
      # with the SDK's compiler for its cgo GSS-API half.
      - bash -c 'set -euo pipefail; source /usr/lib/sdk/golang/enable.sh; export GOCACHE="$PWD/.gocache" GOPATH="$PWD/.gopath"; bash native_build/build/release/build-proxy-relay.sh --source-directory "$PWD/native-sources/native_http" --output "$PWD/native-output/ergopti-proxy-relay"'
      - install -Dm755 native-output/ergopti-proxy-relay /app/lib/ergopti/bin/ergopti-proxy-relay
      - install -Dm755 bin/ergoptia /app/bin/ergoptia
      - install -Dm644 lib/ergopti/network-runtime-env.sh /app/lib/ergopti/network-runtime-env.sh
      - install -Dm644 share/applications/fr.ergopti.Ergoptia.desktop /app/share/applications/fr.ergopti.Ergoptia.desktop
      - install -Dm644 share/icons/hicolor/512x512/apps/fr.ergopti.Ergoptia.png /app/share/icons/hicolor/512x512/apps/fr.ergopti.Ergoptia.png
      - install -Dm644 share/metainfo/fr.ergopti.Ergoptia.metainfo.xml /app/share/metainfo/fr.ergopti.Ergoptia.metainfo.xml
      # The entry point the wrapper execs must actually be in the image; a
      # payload that staged an empty tree would otherwise produce a bundle that
      # installs cleanly and dies on launch.
      - test -f /app/lib/ergopti/ergopti_hotstrings.lua
      # Admit the actual /app ABI/backend/schema with the launch environment.
      # No request or desktop setting is changed by this read-only probe.
      - bash -c 'set -euo pipefail; source /app/lib/ergopti/network-runtime-env.sh /app /app/lib/ergopti; export XDG_DATA_DIRS=/app/share XDG_DATA_HOME=/app/share; exec /app/bin/luajit /app/lib/ergopti/core/network/adapters/runtime_probe.lua /app/lib/ergopti/_shared'
      - test -x /app/bin/curl
    sources:
      - type: dir
        path: payload
MANIFEST_EOF

# Read the id back out of the generated manifest — see above: one source, and a
# typo in it must stop the build here rather than produce a bundle whose desktop
# file and icon are exported under a name nothing references.
APP_ID=$(sed -n 's/^app-id: *//p' "$MANIFEST_FILE" | head -1)
if [ -z "$APP_ID" ]; then
  echo "[ERR] Generated manifest declares no app-id: $MANIFEST_FILE"
  exit 1
fi
echo "  Manifest: $MANIFEST_FILE ($APP_ID)"

# ----------------------------------------------------------------------
# 4. Stage the driver payload
# ----------------------------------------------------------------------
# No '2>/dev/null || true' anywhere below. A staging copy that swallows its own
# failure is how a packager ships an empty package and still exits 0.
echo "Staging driver payload..."
cp -r "$BUILD_DIR/linux/." "$PAYLOAD_DIR/lib/ergopti/"
# This SDK module receives sources and the canonical compiler owner only.
# A host-built ELF must not enter /app before the SDK-built artifact replaces it.
rm -f -- "$PAYLOAD_DIR/lib/ergopti/bin/libergopti_archive_publication.so" "$PAYLOAD_DIR/lib/ergopti/bin/ergopti-proxy-relay"
mkdir -p "$PAYLOAD_DIR/native_build/build/native" "$PAYLOAD_DIR/native_build/build/release"
install -m 755 "$SCRIPT_DIR/build-linux-native-output.sh" "$PAYLOAD_DIR/native_build/build/native/build-linux-native-output.sh"
install -m 755 "$SCRIPT_DIR/../release/build-proxy-relay.sh" "$PAYLOAD_DIR/native_build/build/release/build-proxy-relay.sh"
# Both source the generated folder names from here; without them the SDK build stops.
mkdir -p "$PAYLOAD_DIR/native_build/lib/_generated"
install -m 644 "$PROJECT_ROOT/${P_TOOLS_LIB}/_generated/paths.env" "$PAYLOAD_DIR/native_build/lib/_generated/paths.env"
# The bundle carries no native source (linux-bundle-manifest.json): the SDK
# compiles this tracked copy, which stays outside lib/ergopti and out of /app.
mkdir -p "$PAYLOAD_DIR/native-sources"
ERGOPTI_COPY_DESTINATION_ROOT="$PAYLOAD_DIR" node "$SCRIPT_DIR/../mounts/copy-tracked-tree.cjs" "$PROJECT_ROOT" \
  "$PROJECT_ROOT/$SHARED_RELATIVE/core/network/native/go/native_http" "$PAYLOAD_DIR/native-sources/native_http"

# The whole shared tree, not just _shared: the keycode tables, hotstring
# packs, locales and the defaults the resolver fails fast on live in
# _shared/data and _shared/modules.
mkdir -p "$PAYLOAD_DIR/lib/ergopti/_shared"
cp -r "$BUILD_DIR/_shared/." "$PAYLOAD_DIR/lib/ergopti/_shared/"
# The stamp build-linux-driver.sh wrote is how the sandboxed daemon names its
# commit; a bundle without it would report "unknown".
bash "$SCRIPT_DIR/../release/write_build_stamp.sh" verify "$PAYLOAD_DIR/lib/ergopti/_shared"
VERSION=$(node "$SCRIPT_DIR/linux-package-version.cjs" flatpak "$PAYLOAD_DIR/lib/ergopti/_shared" "$PROJECT_ROOT/package.json")
FLATPAK_FILE="$BUILD_DIR/${PACKAGE_NAME}-${VERSION}.flatpak"
echo "Package: $PACKAGE_NAME $VERSION (branch $BRANCH)"
install -m644 "$SCRIPT_DIR/templates/linux-portable-runtime-env.sh" "$PAYLOAD_DIR/lib/ergopti/network-runtime-env.sh"

echo "  $(find "$PAYLOAD_DIR/lib/ergopti" -type f | wc -l) files staged for /app/lib/ergopti/"

# ----------------------------------------------------------------------
# 5. Launcher wrapper
# ----------------------------------------------------------------------
cat > "$PAYLOAD_DIR/bin/ergoptia" << 'WRAPPER_EOF'
#!/bin/bash
# ergoptia launcher — delegates to the LuaJIT driver inside the Flatpak.
# LUA_PATH is what makes require("core.logger.engine.shim") resolve; without it the daemon
# dies on its first require, before it can log anything useful.
set -euo pipefail
DRIVER_ROOT="/app/lib/ergopti"
SHARED_LUA="$DRIVER_ROOT/_shared"
export LUA_PATH="$DRIVER_ROOT/?.lua;$DRIVER_ROOT/?/init.lua;$SHARED_LUA/?.lua;$SHARED_LUA/?/init.lua;;"
source "$DRIVER_ROOT/network-runtime-env.sh" /app "$DRIVER_ROOT"
exec /app/bin/luajit /app/lib/ergopti/ergopti_hotstrings.lua "$@"
WRAPPER_EOF
chmod 755 "$PAYLOAD_DIR/bin/ergoptia"
echo "  Wrapper: /app/bin/ergoptia"

# ----------------------------------------------------------------------
# 6. Desktop entry
# ----------------------------------------------------------------------
# Flatpak only exports files named after the app id, hence the prefixed name.
DESKTOP_FILE="$PAYLOAD_DIR/share/applications/${APP_ID}.desktop"

# --tray for the same reason the packaged systemd units carry it: opts.tray
# defaults to false and the whole menu block is gated on it, so a launcher
# without it yields a daemon with no icon and no menu.
# The entry and the metainfo below come from {tools.lib}/product/app-metadata.cjs, shared
# with the other packages and the macOS and Windows builds.
APP_METADATA="$PROJECT_ROOT/${P_TOOLS_LIB}/product/app-metadata.cjs"
node "$APP_METADATA" desktop-entry --exec "ergoptia --tray" --icon fr.ergopti.Ergoptia \
  > "$DESKTOP_FILE"
echo "  Desktop entry: $(basename "$DESKTOP_FILE")"

# ----------------------------------------------------------------------
# 7. Canonical desktop icon
# ----------------------------------------------------------------------
# Desktop and tray branding must come from the same asset; publishing a separate
# handwritten placeholder hid the actual logo from the desktop/software centre.
ICON_FILE="$PAYLOAD_DIR/share/icons/hicolor/512x512/apps/${APP_ID}.png"
install -m 644 "$BUILD_DIR/_shared/tray/data/ergopti_tray.png" "$ICON_FILE"
echo "  Application icon: $(basename "$ICON_FILE")"

# ----------------------------------------------------------------------
# 8. AppStream metadata
# ----------------------------------------------------------------------
# Carries no <releases> block on purpose: a generated date would make this file
# a function of WHEN the packager ran rather than of what it read.
METAINFO_FILE="$PAYLOAD_DIR/share/metainfo/${APP_ID}.metainfo.xml"

# The Flatpak's own condition is stated beside the shared description.
node "$APP_METADATA" metainfo --id "$APP_ID" --desktop-id "${APP_ID}.desktop" \
  --note "This package requires full device access to work, because it reads /dev/input and writes /dev/uinput. It also needs the host udev rule and the input and uinput group membership that the project installer sets up with \"install.sh --setup-perms\": without them the daemon starts but captures nothing." \
  > "$METAINFO_FILE"
echo "  AppStream: $(basename "$METAINFO_FILE")"

# ----------------------------------------------------------------------
# 9. The generated files must all name the same app
# ----------------------------------------------------------------------
# Three files spell the id in three syntaxes (YAML key, .desktop Icon=,
# AppStream <id>). A desktop file pointing at another id exports an icon nothing
# uses and a launcher the software centre cannot match to the app — a failure
# that is invisible until someone installs the bundle.
for generated in "$DESKTOP_FILE" "$METAINFO_FILE"; do
  if ! grep -q "$APP_ID" "$generated"; then
    echo "[ERR] $generated does not name $APP_ID — generated files disagree with the manifest."
    exit 1
  fi
done

# ----------------------------------------------------------------------
# 10. Build the bundle (needs the flatpak toolchain)
# ----------------------------------------------------------------------
echo ""
echo "Structure: $(find "$FLATPAK_DIR" -type f | wc -l) files under $FLATPAK_DIR"

print_manual_commands() {
  echo "To build on a Linux host with flatpak-builder:"
  echo "  flatpak install -y flathub org.freedesktop.Platform//24.08 org.freedesktop.Sdk//24.08"
  echo "  flatpak-builder --force-clean --disable-rofiles-fuse --state-dir=$FLATPAK_STATE_DIR --repo=$REPO_DIR $BUILDER_DIR $MANIFEST_FILE"
  echo "  flatpak build-bundle $REPO_DIR $FLATPAK_FILE $APP_ID $BRANCH"
}

print_host_permission_warning() {
  echo ""
  echo "[!] --device=all lifts the SANDBOX restriction, not the HOST one."
  echo "    The user must still run 'bash install.sh --setup-perms' on the host"
  echo "    (udev rule + input/uinput groups) or the daemon captures nothing."
}

if [ "$SKIP_FLATPAK" = true ]; then
  echo ""
  echo "=== Structure complete (--skip-flatpak) ==="
  print_manual_commands
  print_host_permission_warning
  exit 0
fi

echo ""
echo "Building the Flatpak..."
# --disable-rofiles-fuse: CI containers and many sandboxes have no FUSE, and
# without this flag flatpak-builder aborts before it compiles anything.

# One dropped connection must not cost the packages. Only what a network does is
# asked again: a wrong checksum, or a failure nobody named here, stops at once.
NETWORK_FAILURE='Send failure|Recv failure|Connection (reset|refused|timed out)|Could not resolve|Failed to connect|Operation (timed out|too slow)|transfer closed|Empty reply|SSL_ERROR_SYSCALL|returned error: (429|5[0-9][0-9])|early EOF|RPC failed|unable to connect|hung up unexpectedly'
download_sources() {
  local pause log
  log="$(mktemp)"
  for pause in 15 60 180 none; do
    if flatpak-builder --download-only --force-clean --state-dir="$FLATPAK_STATE_DIR" \
      "$BUILDER_DIR" "$MANIFEST_FILE" 2>&1 | tee "$log"; then
      rm -f -- "$log"
      return 0
    fi
    if grep -qi 'checksum' "$log" || ! grep -qE "$NETWORK_FAILURE" "$log"; then
      echo "[ERR] The Flatpak sources were refused; asking again would not change it." >&2
      break
    fi
    [ "$pause" != none ] || { echo "[ERR] The network kept failing: no Flatpak sources." >&2; break; }
    echo "[!] The network dropped a Flatpak source; asking again in $pause s." >&2
    sleep "$pause"
  done
  rm -f -- "$log"
  return 1
}
download_sources
# Every source is here now, so the build asks the network for nothing.
flatpak-builder --force-clean --disable-rofiles-fuse --disable-download \
  --state-dir="$FLATPAK_STATE_DIR" \
  --repo="$REPO_DIR" "$BUILDER_DIR" "$MANIFEST_FILE"

# Preserve an existing bundle until the producer has completed a fresh one.
FLATPAK_STAGE="$(mktemp -d "$BUILD_DIR/.ergopti-flatpak.XXXXXX")"
FLATPAK_STAGE_FILE="$FLATPAK_STAGE/bundle.flatpak"
cleanup_flatpak_stage() {
  status=$?
  trap - EXIT
  rm -f -- "$FLATPAK_STAGE_FILE" || status=1
  rmdir -- "$FLATPAK_STAGE" || status=1
  exit "$status"
}
trap cleanup_flatpak_stage EXIT
flatpak build-bundle "$REPO_DIR" "$FLATPAK_STAGE_FILE" "$APP_ID" "$BRANCH"

if [ ! -f "$FLATPAK_STAGE_FILE" ] || [ -L "$FLATPAK_STAGE_FILE" ] || [ ! -s "$FLATPAK_STAGE_FILE" ]; then
  echo "[ERR] flatpak build-bundle did not produce a nonempty direct bundle file." >&2
  exit 1
fi
mv -T -- "$FLATPAK_STAGE_FILE" "$FLATPAK_FILE"

bundle_size=$(du -h "$FLATPAK_FILE" | cut -f1)
echo ""
echo "=== Flatpak built successfully ==="
echo "Bundle: $FLATPAK_FILE ($bundle_size)"
echo ""
echo "Install with: flatpak install --user $FLATPAK_FILE"
echo "Run with:     flatpak run $APP_ID"
print_host_permission_warning
