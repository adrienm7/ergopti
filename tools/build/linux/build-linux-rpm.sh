#!/usr/bin/env bash
# tools/build/linux/build-linux-rpm.sh
#
# Assembles a .rpm package from the build/linux/ driver bundle.
# Requires Linux; actual .rpm creation also requires rpmbuild.
#
# The package carries the private runtime prefix the AppImage stages on the
# oldest supported LTS (tools/build/linux/stage-linux-private-runtime.sh): LuaJIT,
# luv, luafilesystem, luaposix, curl, sqlite3, openssl and zstd run from
# there, never from a host package (owned runtimes, PIN). Fedora's lua-luv was
# built for the generic Lua ABI, not LuaJIT's, so this also replaces the luv
# binding the package used to compile for itself. Nothing is downloaded or
# compiled at installation.
#
# Usage:
#   bash tools/build/linux/build-linux-rpm.sh              # full build + .rpm
#   bash tools/build/linux/build-linux-rpm.sh --skip-rpm   # structure only

set -euo pipefail

SKIP_RPM=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-rpm) SKIP_RPM=true; shift ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

if ! "$SKIP_RPM" && ! command -v rpmbuild >/dev/null 2>&1; then
  echo "[ERR] rpmbuild is required to build an .rpm; use --skip-rpm for staging only." >&2
  exit 69
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IFS= read -r -d '' PROJECT_ROOT < <(cd -- "$SCRIPT_DIR/../../.." && printf '%s\0' "$PWD")
# The external hosts are declared once in _shared/core/text/data/identifiers.json.
# shellcheck source=../../../apps/ergoptia/src/common/core/text/_generated/identifiers.sh
. "$PROJECT_ROOT/apps/ergoptia/src/common/core/text/_generated/identifiers.sh"
# A caller that runs several builds at once gives each its own output directory.
BUILD_DIR="${ERGOPTI_LINUX_BUILD_DIR:-$PROJECT_ROOT/build/linux}"
case "$BUILD_DIR" in
  /?*) ;;
  *) echo "[ERR] ERGOPTI_LINUX_BUILD_DIR must be an absolute path, got '$BUILD_DIR'" >&2; exit 1 ;;
esac
RPM_ROOT="$BUILD_DIR/rpm"
# The release-visible tree holds one runtime artifact; keep the complete native
# package set, including debug output, outside that publication boundary.
RPM_NATIVE_ROOT="$RPM_ROOT/native-rpms"
RPM_PUBLISHER="$RPM_ROOT/publish-linux-rpm.cjs"
PACKAGE_NAME="ergoptia"
# The name the package had up to 1.1.x, which this one supersedes.
FORMER_PACKAGE_NAME="ergopti"
ARCH="x86_64"
RELEASE="1"

echo "=== ergoptia .rpm packager ==="
echo ""

# ----------------------------------------------------------------------
# 1. Ensure the driver bundle exists
# ----------------------------------------------------------------------
if [ ! -d "$BUILD_DIR" ] || [ ! -f "$BUILD_DIR/linux/ergopti_hotstrings.lua" ]; then
  echo "[ERR] Driver bundle not found at $BUILD_DIR"
  echo "      Run 'bash tools/build/linux/build-linux-driver.sh' first."
  exit 1
fi

echo "[OK] Driver bundle found."

# ----------------------------------------------------------------------
# 2. Create .rpm directory structure
# ----------------------------------------------------------------------
rm -rf "$RPM_ROOT"
mkdir -p "$RPM_ROOT/BUILD"
mkdir -p "$RPM_ROOT/RPMS"
mkdir -p "$RPM_NATIVE_ROOT"
mkdir -p "$RPM_ROOT/SOURCES"
mkdir -p "$RPM_ROOT/SPECS"
mkdir -p "$RPM_ROOT/SRPMS"
# Preserve the canonical publisher with the prepared native build structure.
cp "$SCRIPT_DIR/${RPM_PUBLISHER##*/}" "$RPM_PUBLISHER"

# Target install tree
INSTALL_ROOT="$RPM_ROOT/BUILD/payload"
rm -rf "$INSTALL_ROOT"
mkdir -p "$INSTALL_ROOT/usr/lib/ergopti"
mkdir -p "$INSTALL_ROOT/usr/bin"
mkdir -p "$INSTALL_ROOT/usr/share/applications"
mkdir -p "$INSTALL_ROOT/usr/share/icons/hicolor/512x512/apps"
mkdir -p "$INSTALL_ROOT/etc/ergopti"
mkdir -p "$INSTALL_ROOT/usr/lib/systemd/user"

# ----------------------------------------------------------------------
# 3. Copy driver files
# ----------------------------------------------------------------------
echo "Copying driver files..."
# The whole driver tree — see build-linux-deb.sh for why the per-directory list
# this replaced was a bug: it dropped _generated and platform, and said nothing.
cp -r "$BUILD_DIR/linux/." "$INSTALL_ROOT/usr/lib/ergopti/"
rm -rf "$INSTALL_ROOT/usr/lib/ergopti/tests" "$INSTALL_ROOT/usr/lib/ergopti/__pycache__"

# The assembled bundle is the runtime closure. Copy it whole so newly shared
# roots such as tap_hold/ cannot disappear from only the system packages.
mkdir -p "$INSTALL_ROOT/usr/lib/ergopti/_shared"
cp -r "$BUILD_DIR/_shared/." "$INSTALL_ROOT/usr/lib/ergopti/_shared/"
# The stamp build-linux-driver.sh wrote is how the installed daemon names its
# commit; a package without it would report "unknown".
bash "$SCRIPT_DIR/../release/write_build_stamp.sh" verify "$INSTALL_ROOT/usr/lib/ergopti/_shared"
VERSION=$(node "$SCRIPT_DIR/linux-package-version.cjs" rpm "$INSTALL_ROOT/usr/lib/ergopti/_shared" "$PROJECT_ROOT/package.json")
mv "$INSTALL_ROOT" "$RPM_ROOT/BUILD/${PACKAGE_NAME}-$VERSION"
INSTALL_ROOT="$RPM_ROOT/BUILD/${PACKAGE_NAME}-$VERSION"
echo "Package: $PACKAGE_NAME $VERSION-$RELEASE ($ARCH)"
install -D -m 644 "$BUILD_DIR/linux/install/uinput/99-ergopti-uinput.rules" "$INSTALL_ROOT/etc/udev/rules.d/99-ergopti-uinput.rules"
install -D -m 644 "$BUILD_DIR/linux/install/uinput/ergopti-uinput.conf" "$INSTALL_ROOT/etc/modules-load.d/ergopti-uinput.conf"


# ----------------------------------------------------------------------
# 3b. Private runtime
# ----------------------------------------------------------------------
bash "$SCRIPT_DIR/stage-linux-private-runtime.sh" "$BUILD_DIR/AppDir" "$INSTALL_ROOT/usr/lib/ergopti/runtime" /usr/lib/ergopti
install -m 644 "$BUILD_DIR/AppDir/usr/lib/ergopti/network-runtime-env.sh" "$INSTALL_ROOT/usr/lib/ergopti/network-runtime-env.sh"

chmod -R 755 "$INSTALL_ROOT/usr/lib/ergopti"
echo "  $(find "$INSTALL_ROOT/usr/lib/ergopti" -type f | wc -l) files"

# ----------------------------------------------------------------------
# 4. Wrapper script
# ----------------------------------------------------------------------
cat > "$INSTALL_ROOT/usr/bin/ergoptia" << 'WRAPPER_EOF'
#!/bin/bash
# The package's private runtime decides LUA_PATH, LUA_CPATH and the programs
# the driver runs (network-runtime-env.sh, shared with the AppImage).
set -euo pipefail
DRIVER_ROOT="/usr/lib/ergopti"
source "$DRIVER_ROOT/network-runtime-env.sh" "$DRIVER_ROOT/runtime" "$DRIVER_ROOT"
exec bash "$DRIVER_ROOT/install/launch.sh" "$@"
WRAPPER_EOF
chmod 755 "$INSTALL_ROOT/usr/bin/ergoptia"

# ----------------------------------------------------------------------
# 5. Desktop entry
# ----------------------------------------------------------------------
# The entry and the spec's metadata come from tools/lib/product/app-metadata.cjs,
# shared with the other packages and the macOS and Windows builds.
APP_METADATA="$PROJECT_ROOT/tools/lib/product/app-metadata.cjs"
node "$APP_METADATA" desktop-entry --exec "ergoptia --tray" --icon ergoptia --autostart \
  > "$INSTALL_ROOT/usr/share/applications/ergoptia.desktop"
mkdir -p "$INSTALL_ROOT/etc/xdg/autostart"
sed 's|^Exec=.*|Exec=ergoptia --session-start --tray|' \
  "$INSTALL_ROOT/usr/share/applications/ergoptia.desktop" \
  > "$INSTALL_ROOT/etc/xdg/autostart/ergoptia.desktop"

# Application icon
# ----------------------------------------------------------------------
install -m 644 "$BUILD_DIR/_shared/tray/data/ergopti_tray.png" "$INSTALL_ROOT/usr/share/icons/hicolor/512x512/apps/ergoptia.png"

echo "  Application icon: ergoptia.png"

# ----------------------------------------------------------------------
# 6. Default config
# ----------------------------------------------------------------------
if [ -f "$BUILD_DIR/linux/_generated/config_template.toml" ]; then
  cp "$BUILD_DIR/linux/_generated/config_template.toml" \
     "$INSTALL_ROOT/etc/ergopti/config.toml"
else
  cat > "$INSTALL_ROOT/etc/ergopti/config.toml" << 'CONFIG_EOF'
[general]
language = "fr"
driver   = "linux"

[llm]
port = 11434
model = "codellama"

[hotstrings]
enabled = true
CONFIG_EOF
fi

# ----------------------------------------------------------------------
# 7. systemd user service
# ----------------------------------------------------------------------
sed 's|^ExecStart=.*|ExecStart=/usr/bin/ergoptia --service --tray|' \
  "$BUILD_DIR/linux/ergoptia.service" \
  > "$INSTALL_ROOT/usr/lib/systemd/user/ergoptia.service"
# The unit's name up to 1.2.x: a login that wants it still starts the daemon.
ln -s ergoptia.service "$INSTALL_ROOT/usr/lib/systemd/user/ergopti-hotstrings.service"

# ----------------------------------------------------------------------
# 8. SPEC file
# ----------------------------------------------------------------------
# The package carries the x86_64 native archive backend
# (bin/libergopti_archive_publication.so), like the amd64 .deb, so it is
# built for that architecture: rpmbuild refuses arch-dependent binaries in a
# noarch package. The release asset carries the same architecture in its
# name, Ergoptia-linux-$ARCH.rpm (ci-linux.yml renames the rpmbuild output).
#
# The payload is xz at its best level: rpm's own default varies with the build
# host and is larger, and every rpm since 4.6 reads xz.
cat > "$RPM_ROOT/SPECS/${PACKAGE_NAME}.spec" << SPEC_EOF
%global _binary_payload w9.xzdio
Name:           $PACKAGE_NAME
Version:        $VERSION
Release:        $RELEASE%{?dist}
Summary:        $(node "$APP_METADATA" field summary)
License:        $(node "$APP_METADATA" field license)
URL:            $(node "$APP_METADATA" field homepage)
Vendor:         $(node "$APP_METADATA" field publisher)
Packager:       $(node "$APP_METADATA" field maintainer)
Source0:        %{name}-%{version}.tar.gz

BuildArch:      $ARCH
# Up to 1.1.x the package was named ergopti: rpm -U, dnf and zypper erase it
# in the same transaction that installs this one.
Provides:       $FORMER_PACKAGE_NAME = %{version}-%{release}
Obsoletes:      $FORMER_PACKAGE_NAME < %{version}-%{release}

# BEGIN GENERATED LINUX NATIVE REQUIREMENTS
Requires:       xclip
Requires:       wl-clipboard
Requires:       libnotify
Requires:       (libxkbcommon0 or libxkbcommon)
Requires:       (libxkbcommon-tools or libxkbcommon-utils)
Requires:       at-spi2-core
Requires:       /usr/bin/pkexec
Requires:       kmod
Requires:       (udev or systemd-udev)
Requires:       (libayatana-appindicator3-1 or libayatana-appindicator-gtk3)
Requires:       (shadow or shadow-utils)
Requires:       util-linux
Requires:       xdg-utils
Requires:       /usr/bin/secret-tool
Requires:       glib-networking
Requires:       gsettings-desktop-schemas
Requires:       (typelib-1_0-WebKit2-4_1 or webkit2gtk4.1)
Requires:       ca-certificates
Requires:       (libxkbcommon-x11-0 or libxkbcommon-x11)
Requires:       (libX11-6 or libX11)
Requires:       (libX11-xcb1 or libX11-xcb)
# END GENERATED LINUX NATIVE REQUIREMENTS
Recommends:     yad
Recommends:     xdotool
Recommends:     wmctrl
# The private runtime's libraries serve its own programs only: they must not
# answer another package's dependency, and its programs' needs are met inside it.
%global __provides_exclude_from ^/usr/lib/ergopti/runtime/.*\$
%global __requires_exclude_from ^/usr/lib/ergopti/runtime/.*\$

%description
Ergoptia is a cross-platform keyboard optimizer that provides an intelligent
hotstring engine, keystroke metrics, and AI-assisted text expansion. It runs
as a user daemon on Linux via systemd.

$(node "$APP_METADATA" field linux-stage)

%prep
%setup -q

%install
# Expand the canonical environment at execution time: macro-expanded path bytes
# inserted into shell source could split a prefix and remove an unrelated tree.
: "\${RPM_BUILD_ROOT:?RPM build root unavailable}"
rm -rf -- "\$RPM_BUILD_ROOT"
mkdir -p -- "\$RPM_BUILD_ROOT"
# RPM owns the extracted source cwd; _builddir itself changes on newer RPM.
cp -r -- . "\$RPM_BUILD_ROOT/"

%files
/usr/lib/ergopti/
/usr/bin/ergoptia
/usr/share/applications/ergoptia.desktop
/usr/share/icons/hicolor/512x512/apps/ergoptia.png
/usr/lib/systemd/user/ergoptia.service
/usr/lib/systemd/user/ergopti-hotstrings.service
/etc/xdg/autostart/ergoptia.desktop
%config(noreplace) /etc/ergopti/config.toml
%config(noreplace) /etc/udev/rules.d/99-ergopti-uinput.rules
%config(noreplace) /etc/modules-load.d/ergopti-uinput.conf

%post
bash /usr/lib/ergopti/install/setup_permissions.sh --active-sessions

%preun
if [ "\$1" -eq 0 ]; then
  bash /usr/lib/ergopti/install/stop_sessions.sh
fi

%changelog
* $(date +"%a %b %d %Y") $(node "$APP_METADATA" field maintainer) - $VERSION-$RELEASE
- Initial RPM packaging for Fedora/RHEL.
SPEC_EOF

echo "  SPEC: $RPM_ROOT/SPECS/${PACKAGE_NAME}.spec"

# Source0 is the package handoff. RPM may relocate its build directory, so it
# must extract its own complete source tree rather than reach into our staging.
tar -czf "$RPM_ROOT/SOURCES/${PACKAGE_NAME}-${VERSION}.tar.gz" \
  -C "$RPM_ROOT/BUILD" "${PACKAGE_NAME}-${VERSION}"

# ----------------------------------------------------------------------
# 9. Build the .rpm (Linux only)
# ----------------------------------------------------------------------
NATIVE_COMMAND=(rpmbuild --define "_topdir $RPM_ROOT" --define "_rpmdir $RPM_NATIVE_ROOT" -bb "$RPM_ROOT/SPECS/${PACKAGE_NAME}.spec")
PUBLISH_COMMAND=(node "$RPM_PUBLISHER" "$RPM_NATIVE_ROOT" "$RPM_ROOT/RPMS" "$PACKAGE_NAME" "$VERSION" "$ARCH")
print_packaging_command() {
  printf '  '
  printf '%q ' "${NATIVE_COMMAND[@]}"
  printf '&& '
  printf '%q ' "${PUBLISH_COMMAND[@]}"
  printf '\n'
}

if [ "$SKIP_RPM" = true ]; then
  echo ""
  echo "=== Structure complete (--skip-rpm) ==="
  echo "RPM root: $RPM_ROOT"
  echo "To package on Fedora/RHEL:"
  print_packaging_command
  exit 0
fi

echo ""
echo "Building .rpm package..."
"${NATIVE_COMMAND[@]}"

RPM_FILE=$("${PUBLISH_COMMAND[@]}")
echo ""
echo "=== .rpm built successfully ==="
echo "Package: $RPM_FILE"
echo ""
echo "Install with: sudo dnf install $RPM_FILE"
