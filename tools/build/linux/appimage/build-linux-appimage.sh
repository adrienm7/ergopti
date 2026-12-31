#!/usr/bin/env bash
# tools/build/linux/appimage/build-linux-appimage.sh
#
# Assembles an AppImage of the Ergoptia Linux driver from the build/linux/
# bundle produced by build-linux-driver.sh. Sibling of build-linux-deb.sh and
# build-linux-rpm.sh: same bundle in, a different installable artifact out.
#
# It produces exactly two things:
#   1. build/linux/AppDir/                            — the staged AppDir:
#        AppDir/AppRun                                  entry point
#        AppDir/ergoptia.desktop                        desktop entry
#        AppDir/ergoptia.png                            application icon
#        AppDir/usr/bin/ergoptia                        launcher, forwards to AppRun
#        AppDir/usr/bin/luajit                          required bundled runtime
#        AppDir/usr/lib/ergopti/                        driver tree, flat
#        AppDir/usr/lib/ergopti/libc-preflight.sh       glibc check AppRun runs first
#        AppDir/usr/lib/ergopti/_shared/                shared tree, as a child
#   2. build/linux/Ergoptia-x86_64.AppImage and its .zsync — only when appimagetool is
#      on PATH. Without it the AppDir is left staged and the manual packaging
#      command is printed. Actual native staging requires Linux x86_64.
#
# LuaJIT, luv, curl, lgi and their linked ELF closure are bundled from trusted
# build-host packages and pinned sources, with libayatana-appindicator and its
# non-GTK libraries as a fallback tray (usr/lib/tray, used only when the
# recipient has none). The recipient supplies glibc, GLib, GTK, its GIO modules
# and schemas, the C++ runtime and certificate trust: nothing that loads into its GLib is bundled
# (never_bundled in linux_appimage_recipient_libraries.json). The build host must be the
# oldest supported Ubuntu LTS (ubuntu-22.04, glibc 2.35): built on a newer one,
# the bundled luajit needed GLIBC_2.38 and the image died on Ubuntu 22.04 before
# showing its tray. check-elf-glibc-ceiling.cjs refuses such a build below, and
# AppRun refuses an older glibc or a musl system in words before any of it runs.
# Missing components refuse packaging. Native admission does not prove
# physical input, PAC or desktop settings.
#
# The shared tree is staged as a CHILD of the driver root
# (usr/lib/ergopti/_shared), matching build-linux-deb.sh and build-linux-rpm.sh.
# Three packagers agreeing on one layout is worth more than each being clever.
#
# Usage:
#   bash <this file>
#     (stage the AppDir, then package it with appimagetool)
#
#   bash <this file> --skip-appimage
#     (stage and validate the AppDir only — never invokes appimagetool)

set -euo pipefail
# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/../../../lib/_generated/paths.env"

# Parsed up front and strictly: a mistyped flag that is silently ignored turns a
# "validated" build into a build that validated nothing. The sibling packagers
# read their skip flag positionally and late, so `--skip-de` reaches dpkg-deb.
SKIP_APPIMAGE=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-appimage) SKIP_APPIMAGE=true; shift ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

if ! "$SKIP_APPIMAGE" && ! command -v appimagetool >/dev/null 2>&1; then
  echo "[ERR] appimagetool is required to build an AppImage; use --skip-appimage for staging only." >&2
  exit 69
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IFS= read -r -d '' PROJECT_ROOT < <(cd -- "$SCRIPT_DIR/../../../.." && printf '%s\0' "$PWD")
# A caller that runs several builds at once gives each its own output directory.
BUILD_DIR="${ERGOPTI_LINUX_BUILD_DIR:-$PROJECT_ROOT/build/linux}"
case "$BUILD_DIR" in
  /?*) ;;
  *) echo "[ERR] ERGOPTI_LINUX_BUILD_DIR must be an absolute path, got '$BUILD_DIR'" >&2; exit 1 ;;
esac
APPDIR="$BUILD_DIR/AppDir"
APPDIR_LIB="$APPDIR/usr/lib/ergopti"
PACKAGE_NAME="ergoptia"
ARCH="x86_64"
# Built under the name the release publishes: the .zsync names the file it was made
# from, and AppImageUpdate fetches that exact asset.
APPIMAGE_CHECK="$SCRIPT_DIR/check-appimage-update.cjs"
APPIMAGE_ASSET="$(node "$APPIMAGE_CHECK" --print-appimage-asset)"
UPDATE_INFORMATION="$(node "$APPIMAGE_CHECK" --print-update-information)"
APPIMAGE_FILE="$BUILD_DIR/$APPIMAGE_ASSET"

echo "=== ergoptia AppImage packager ==="
echo ""

# ----------------------------------------------------------------------
# 1. Ensure the driver bundle exists
# ----------------------------------------------------------------------
if [ ! -d "$BUILD_DIR" ] || [ ! -f "$BUILD_DIR/linux/ergopti_hotstrings.lua" ]; then
  echo "[ERR] Driver bundle not found at $BUILD_DIR"
  echo "      Run 'bash ${P_TOOLS_BUILD}/linux/build-linux-driver.sh' first."
  exit 1
fi

# Counted over the two bundle trees, not over build/linux as a whole: the AppDir
# is staged inside build/linux and is not yet removed at this point, so a whole
# directory count doubles on the second run and reports a bundle that grew.
echo "[OK] Driver bundle found: $(find "$BUILD_DIR/linux" "$BUILD_DIR/_shared" -type f | wc -l) files"

# ----------------------------------------------------------------------
# 2. Create the AppDir skeleton
# ----------------------------------------------------------------------
rm -rf "$APPDIR"
mkdir -p "$APPDIR_LIB"
mkdir -p "$APPDIR_LIB/_shared"
mkdir -p "$APPDIR/usr/bin"

# ----------------------------------------------------------------------
# 3. Stage the driver payload
# ----------------------------------------------------------------------
echo "Copying driver files..."

# Whole-tree copies, with no error suppression. Enumerating subdirectories the
# way the .deb packager does needs a `|| true` on every line to survive the
# trees the builder excludes (vendor/), and that suffix is exactly what let the
# PKGBUILD ship a package with no driver in it. It also silently omits
# platform/, which carries the remap and tap-hold engine. One copy, allowed to fail.
cp -r "$BUILD_DIR/linux/." "$APPDIR_LIB/"
cp -r "$BUILD_DIR/_shared/." "$APPDIR_LIB/_shared/"
# The stamp build-linux-driver.sh wrote is how the mounted daemon names its
# commit; an image without it would report "unknown".
bash "$SCRIPT_DIR/../../release/write_build_stamp.sh" verify "$APPDIR_LIB/_shared"
VERSION=$(node "$SCRIPT_DIR/../linux-package-version.cjs" appimage "$APPDIR_LIB/_shared" "$PROJECT_ROOT/package.json")
export VERSION
echo "Package: $PACKAGE_NAME $VERSION ($ARCH)"

# Proof the payload actually landed, rather than the assumption that it did.
# An AppImage that packages cleanly around a missing driver is the worst
# possible outcome: it installs, it launches, and it fails on the target.
REQUIRED_PAYLOAD=(
  "ergopti_hotstrings.lua"
  "hotstrings/engine/engine.lua"
  "core/fs/engine/paths.lua"
  "tray/adapters/menu.lua"
  "core/ui/ui/webkit_host.lua"
  "install/launch.sh"
  "install/setup_permissions.sh"
  "install/uinput/99-ergopti-uinput.rules"
  "install/uinput/ergopti-uinput.conf"
  "_generated/shell_messages/en.msg"
  "_shared/hotstrings/engine/matcher/init.lua"
  "_shared/hotstrings/engine/matcher/cascade.lua"
  "_shared/layouts/engine/composer/keylayout.lua"
  "_shared/core/text/engine/json.lua"
  "_shared/layouts/data/keycodes/evdev.json"
  "_shared/core/i18n/data/locales/fr.json"
  "_shared/core/timing/data/constants.toml"
  "_shared/ai/data/defaults.json"
)

MISSING=0
for payload in "${REQUIRED_PAYLOAD[@]}"; do
  if [ ! -f "$APPDIR_LIB/$payload" ]; then
    echo "  MISSING: usr/lib/ergopti/$payload"
    MISSING=$((MISSING + 1))
  fi
done

if [ "$MISSING" -gt 0 ]; then
  echo "[ERR] $MISSING required payload file(s) absent from the staged AppDir."
  echo "      Rebuild the bundle with 'bash ${P_TOOLS_BUILD}/linux/build-linux-driver.sh'."
  exit 1
fi

file_count=$(find "$APPDIR_LIB" -type f | wc -l)
echo "  $file_count files copied to usr/lib/ergopti/"
echo "  Payload check: all ${#REQUIRED_PAYLOAD[@]} required file(s) present"

# ----------------------------------------------------------------------
# 4. Stage and admit the actual native network runtime
# ----------------------------------------------------------------------
# Missing build-host prerequisites are a packaging failure; copying an
# executable alone is not ELF closure.
python3 "$SCRIPT_DIR/../network-runtime/stage-linux-network-runtime.py" \
  --appdir "$APPDIR" \
  --catalogue "$PROJECT_ROOT/${P_ERGOPTIA_SHARED}/core/network/data/linux_native_runtime.json" \
  --template "$SCRIPT_DIR/../templates/linux-portable-runtime-env.sh"

# A core dump of the bundled luajit names only its GNU build-id: the stager
# recorded it with its package, and the log keeps it beside the run.
node -e 'const r=require(process.argv[1]); for (const f of r.files) if (f.path==="bin/luajit") console.log(`  luajit build-id ${f.build_id} (${f.package} ${f.version})`)' \
  "$APPDIR/usr/share/ergopti/native-build-ids.json"

# Every ELF file the image carries, the driver's own native backend included,
# must load on the oldest supported LTS. A newer build host fails here rather
# than on the user's machine.
node "$SCRIPT_DIR/../check-elf-glibc-ceiling.cjs" "$APPDIR"

# And every library an ELF file needs is in the image or on the documented
# recipient list (_shared/updater/data/linux_appimage_recipient_libraries.json): the C
# library and its loader are the recipient's by design, the baseline being the
# oldest supported glibc above; anything else the build host linked by accident
# fails here rather than on a machine that lacks it.
node "$SCRIPT_DIR/../check-elf-needed-closure.cjs" "$APPDIR"

# ----------------------------------------------------------------------
# 5. AppRun — the single entry point
# ----------------------------------------------------------------------
# The C library preflight AppRun sources first, rendered from the glibc
# ceiling and the shared locale catalogue.
node "$SCRIPT_DIR/render-appimage-libc-preflight.cjs" "$APPDIR_LIB/libc-preflight.sh"

cat > "$APPDIR/AppRun" << 'APPRUN_EOF'
#!/bin/sh
# AppRun — entry point of the Ergopti AppImage.
# Resolves the driver root, LUA_PATH and the LuaJIT binary, then execs the
# driver. This is the ONLY place those three are decided; usr/bin/ergoptia
# forwards here rather than deriving its own.
set -eu

# An AppImage is mounted at a fresh temporary path on every run, so nothing
# inside it may be resolved from an absolute /usr prefix the way the .deb
# wrapper can. HERE is that mount point.
SELF="$(readlink -f "$0")"
HERE="${SELF%/*}"

# Every bundled program needs the recipient's glibc. A musl system (Alpine)
# cannot run them and has no bash either, and an older glibc fails in the
# loader: the preflight refuses both in the user's language, in plain sh.
. "$HERE/usr/lib/ergopti/libc-preflight.sh"
if [ -z "${BASH_VERSION:-}" ]; then
  exec bash "$0" "$@"
fi
set -o pipefail

DRIVER_ROOT="$HERE/usr/lib/ergopti"
SHARED_LUA="$DRIVER_ROOT/_shared"
source "$DRIVER_ROOT/network-runtime-env.sh" "$HERE/usr" "$DRIVER_ROOT"
LUAJIT_BIN="$HERE/usr/bin/luajit"

# No arguments means a desktop launch, and the driver gates its whole tray and
# menu block on --tray. Without it the user gets a running daemon with no icon
# and no menu, and no way to tell it started at all.
if [ "$#" -eq 0 ]; then set -- --tray; fi

# A tray launch goes through the packages' launcher, which sets up the input
# groups, the uinput rule and module with one pkexec prompt and takes the
# instance lock. AppRun used to run the daemon directly, so the AppImage never
# reached the keyboard on a system without those (field report, Arch Linux,
# KDE Plasma 6, 2026-11-25). The launcher installs no unit for this image.
for ERGOPTI_ARGUMENT in "$@"; do
  if [ "$ERGOPTI_ARGUMENT" = --tray ]; then
    export ERGOPTI_PORTABLE_LAUNCH=1
    exec bash "$DRIVER_ROOT/install/launch.sh" "$@"
  fi
done

exec "$LUAJIT_BIN" "$DRIVER_ROOT/ergopti_hotstrings.lua" "$@"
APPRUN_EOF
chmod 755 "$APPDIR/AppRun"
echo "  Entry point: AppRun"

# ----------------------------------------------------------------------
# 6. Launcher script
# ----------------------------------------------------------------------
cat > "$APPDIR/usr/bin/ergoptia" << 'WRAPPER_EOF'
#!/bin/bash
# ergoptia launcher — forwards to AppRun.
# Two entry points that each built their own LUA_PATH would drift apart, and the
# one nobody launches by hand is the one that would ship broken.
set -euo pipefail
SELF="$(readlink -f "$0")"
BIN_DIR="${SELF%/*}"
exec "${BIN_DIR%/usr/bin}/AppRun" "$@"
WRAPPER_EOF
chmod 755 "$APPDIR/usr/bin/ergoptia"
echo "  Launcher: usr/bin/ergoptia"

# ----------------------------------------------------------------------
# 7. Desktop entry
# ----------------------------------------------------------------------
# appimagetool refuses an AppDir without a top-level .desktop file, and matches
# its Icon key against the icon file sitting beside it.
# The entry comes from {tools.lib}/product/app-metadata.cjs, shared with the other
# packages and the macOS and Windows builds.
node "$PROJECT_ROOT/${P_TOOLS_LIB}/product/app-metadata.cjs" desktop-entry --exec ergoptia --icon ergoptia --autostart \
  > "$APPDIR/ergoptia.desktop"
echo "  Desktop entry: ergoptia.desktop"

# ----------------------------------------------------------------------
# 8. Application icon
# ----------------------------------------------------------------------
install -m 644 "$BUILD_DIR/_shared/tray/data/ergopti_tray.png" "$APPDIR/ergoptia.png"

echo "  Application icon: ergoptia.png"

# ----------------------------------------------------------------------
# 9. Build the AppImage (Linux only)
# ----------------------------------------------------------------------
if [ "$SKIP_APPIMAGE" = true ]; then
  echo ""
  echo "=== AppDir complete (--skip-appimage) ==="
  echo "AppDir: $APPDIR"
  echo "Files: $(find "$APPDIR" -type f | wc -l)"
  echo "To package: ARCH=$ARCH appimagetool $APPDIR $APPIMAGE_FILE"
  exit 0
fi

echo ""
echo "Building AppImage..."
# -u embeds the update information; appimagetool then writes the .zsync into its
# working directory, so it runs in the build directory with a relative output.
APPIMAGE_STAGE="$(mktemp -d "$BUILD_DIR/.ergopti-appimage.XXXXXX")"
cleanup_appimage_stage() {
  status=$?
  trap - EXIT
  rm -f -- "$APPIMAGE_STAGE/$APPIMAGE_ASSET" "$APPIMAGE_STAGE/$APPIMAGE_ASSET.zsync" || status=1
  rmdir -- "$APPIMAGE_STAGE" || status=1
  exit "$status"
}
trap cleanup_appimage_stage EXIT
# zstd is the one codec the static runtime mounts besides zlib. 512 KiB blocks at
# the highest level save 1.3 MB, and the driver's modules read through the mount
# as fast as with the default 128 KiB; 1 MiB blocks made that twice as slow.
SQUASHFS_OPTIONS=()
for option in -b 512K -Xcompression-level 22; do
  SQUASHFS_OPTIONS+=(--mksquashfs-opt "$option")
done
(cd "$APPIMAGE_STAGE" && ARCH="$ARCH" appimagetool -u "$UPDATE_INFORMATION" "$APPDIR" "$APPIMAGE_ASSET" "${SQUASHFS_OPTIONS[@]}")

# Validate fresh outputs before replacing either previously published artifact.
if [ ! -s "$APPIMAGE_STAGE/$APPIMAGE_ASSET" ] || [ -L "$APPIMAGE_STAGE/$APPIMAGE_ASSET" ] \
  || [ ! -s "$APPIMAGE_STAGE/$APPIMAGE_ASSET.zsync" ] || [ -L "$APPIMAGE_STAGE/$APPIMAGE_ASSET.zsync" ]; then
  echo "[ERR] appimagetool did not produce a direct image and $APPIMAGE_ASSET.zsync." >&2
  exit 1
fi
node "$APPIMAGE_CHECK" "$APPIMAGE_STAGE/$APPIMAGE_ASSET" "$APPIMAGE_STAGE/$APPIMAGE_ASSET.zsync"
mv -T -- "$APPIMAGE_STAGE/$APPIMAGE_ASSET" "$APPIMAGE_FILE"
mv -T -- "$APPIMAGE_STAGE/$APPIMAGE_ASSET.zsync" "$APPIMAGE_FILE.zsync"

if [ -f "$APPIMAGE_FILE" ]; then
  appimage_size=$(du -h "$APPIMAGE_FILE" | cut -f1)
  echo ""
  echo "=== AppImage built successfully ==="
  echo "Package: $APPIMAGE_FILE ($appimage_size)"
  echo ""
  echo "Run with: chmod +x $APPIMAGE_FILE && $APPIMAGE_FILE"
else
  echo "[ERR] appimagetool did not produce an AppImage file."
  exit 1
fi
