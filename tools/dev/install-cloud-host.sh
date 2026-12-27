#!/usr/bin/env bash
# tools/dev/install-cloud-host.sh

# ==============================================================================
# MODULE: Cloud host installer
# DESCRIPTION:
# Installs on an Ubuntu cloud container everything the local gates need, so that
# verify-change runs them instead of deferring or misreading them: the pinned
# Node, Lua 5.4 as `lua`, LuaJIT, PowerShell, Ruff, Go, makensis, secret-tool,
# and Wine with the pinned AutoHotkey for the Windows driver's suite.
#
# FEATURES & RATIONALE:
# 1. Every version comes from its existing owner (.node-version, format.cjs, the
#    release toolchain contract, the go.mod files) or from cloud-host-pins.json;
#    every direct download is checked against a sha256 before it is used.
# 2. Idempotent: a part already in place is reported and skipped, so the script
#    can be run again after a container is recycled.
# 3. The gates refuse root, so the script creates a normal user that owns the
#    checkout. The user must not be called « dev »: the drivers redact the
#    account name from their logs, which would erase every « dev » channel name.
#
# USAGE:
#   sudo bash install-cloud-host.sh [--user <name>]   # the whole host
#   bash install-cloud-host.sh --wine-runtime         # AutoHotkey only
#
# --wine-runtime needs no root: it stores the pinned AutoHotkey archive and one
# initialised Wine prefix in the running user's cache (wine-host.cjs).
# ==============================================================================

set -euo pipefail

DEV_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TOOLS_ROOT="$(dirname "$DEV_DIR")"
ROOT="$(dirname "$TOOLS_ROOT")"
SELF="$(basename "${BASH_SOURCE[0]}")"
PINS="$DEV_DIR/cloud-host-pins.json"
WINE_HOST="$TOOLS_ROOT/test/lib/wine-host.cjs"
TOOLS_DIR=/opt/ergopti-host
BIN_DIR=/usr/local/bin
USER_ENV="$TOOLS_DIR/gate-user.env"
GATE_USER=runner

die() {
	echo "$SELF: $*" >&2
	exit 2
}

say() {
	echo "[cloud-host] $*"
}

# Reads one dotted path of a JSON file ("runtime.sha256", "debs.0.url").
json_value() {
	python3 -I - "$1" "$2" <<'PY'
import json
import sys

value = json.load(open(sys.argv[1], encoding="utf-8"))
for key in sys.argv[2].split("."):
    value = value[int(key)] if isinstance(value, list) else value[key]
print(value)
PY
}

# fetch <url> <sha256> <file>: a file whose digest differs is never kept.
fetch() {
	curl -fsSL --retry 4 --retry-delay 2 -o "$3" "$1"
	if ! echo "$2  $3" | sha256sum --check --status; then
		rm -f "$3"
		die "the sha256 of $1 is not the pinned one"
	fi
}

install_packages() {
	local packages=(
		# fonts-wine holds Marlett, the marks of a menu, which every Windows has.
		wine wine64 fonts-wine xvfb unzip
		lua5.4 luajit lua-luv lua-filesystem lua-posix lua-lgi
		libsecret-tools sqlite3 libxml2-utils p7zip-full iproute2 python3-venv
		# The native X11 and network gates of the Linux driver, as ci-linux.yml installs them.
		libxkbcommon-x11-0 libxkbcommon-tools libx11-xcb1 libxtst6 xkb-data x11-xkb-utils
		openbox xdotool wmctrl x11-utils x11-xserver-utils xfonts-base
		glib-networking gsettings-desktop-schemas dconf-gsettings-backend dbus
		# The sandboxed run of install.sh looks for the host's xdg-open.
		xdg-utils
		# What the native runtime and portable network gates pack, as ci-linux.yml installs it.
		zstd binutils patchelf pkg-config curl sqlite3 openssl
		libglib2.0-dev libgirepository1.0-dev gir1.2-glib-2.0 gir1.2-girepository-2.0 gir1.2-freedesktop
		libayatana-appindicator3-1
		# What builds and signs the Android keyboard, which test:android tries without a phone.
		aapt apksigner dalvik-exchange zipalign
	)
	say "installing the Ubuntu packages"
	apt-get update -qq
	DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${packages[@]}" >/dev/null
	ln -sf /usr/bin/lua5.4 "$BIN_DIR/lua"
}

install_node() {
	local version archive digest
	version="$(tr -d 'v[:space:]' <"$ROOT/.node-version")"
	archive="node-v$version-linux-x64.tar.xz"
	if [ ! -x "$TOOLS_DIR/node-v$version-linux-x64/bin/node" ]; then
		say "installing Node $version"
		digest="$(curl -fsSL --retry 4 "https://nodejs.org/dist/v$version/SHASUMS256.txt" | awk -v name="$archive" '$2 == name { print $1 }')"
		[ -n "$digest" ] || die "nodejs.org publishes no digest for $archive"
		fetch "https://nodejs.org/dist/v$version/$archive" "$digest" "$WORK/$archive"
		tar -xJf "$WORK/$archive" -C "$TOOLS_DIR"
	fi
	for tool in node npm npx; do
		ln -sf "$TOOLS_DIR/node-v$version-linux-x64/bin/$tool" "$BIN_DIR/$tool"
	done
}

install_powershell() {
	local version
	version="$(json_value "$PINS" powershell.version)"
	if [ ! -x "$TOOLS_DIR/pwsh-$version/pwsh" ]; then
		say "installing PowerShell $version"
		fetch "$(json_value "$PINS" powershell.url)" "$(json_value "$PINS" powershell.sha256)" "$WORK/pwsh.tar.gz"
		mkdir -p "$TOOLS_DIR/pwsh-$version"
		tar -xzf "$WORK/pwsh.tar.gz" -C "$TOOLS_DIR/pwsh-$version"
		chmod 0755 "$TOOLS_DIR/pwsh-$version/pwsh"
	fi
	ln -sf "$TOOLS_DIR/pwsh-$version/pwsh" "$BIN_DIR/pwsh"
}

install_ruff() {
	local version
	version="$("$BIN_DIR/node" "$TOOLS_ROOT/lint/format.cjs" --ruff-version)"
	if [ ! -x "$TOOLS_DIR/ruff-$version/bin/ruff" ]; then
		say "installing Ruff $version"
		python3 -m venv "$TOOLS_DIR/ruff-$version"
		"$TOOLS_DIR/ruff-$version/bin/pip" install --quiet --disable-pip-version-check "ruff==$version"
	fi
	ln -sf "$TOOLS_DIR/ruff-$version/bin/ruff" "$BIN_DIR/ruff"
}

# The JS gates regenerate the makensis stub and compare its bytes, so the
# version matters: Ubuntu 24.04's own 3.09 writes another stub than CI's.
install_nsis() {
	local index version package file
	for index in 0 1; do
		package="$(json_value "$PINS" "debs.$index.package")"
		version="$(json_value "$PINS" "debs.$index.version")"
		if [ "$(dpkg-query -W -f '${Version}' "$package" 2>/dev/null || true)" = "$version" ]; then
			continue
		fi
		say "installing $package $version"
		file="$WORK/$package.deb"
		fetch "$(json_value "$PINS" "debs.$index.url")" "$(json_value "$PINS" "debs.$index.sha256")" "$file"
		dpkg -i "$file" >/dev/null
	done
}

install_go() {
	local version
	if command -v go >/dev/null; then
		ln -sf "$(readlink -f "$(command -v go)")" "$BIN_DIR/go"
		return
	fi
	version="$(json_value "$PINS" go.version)"
	say "installing Go $version"
	fetch "$(json_value "$PINS" go.url)" "$(json_value "$PINS" go.sha256)" "$WORK/go.tar.gz"
	mkdir -p "$TOOLS_DIR/go-$version"
	tar -xzf "$WORK/go.tar.gz" -C "$TOOLS_DIR/go-$version" --strip-components=1
	ln -sf "$TOOLS_DIR/go-$version/bin/go" "$BIN_DIR/go"
}

create_user() {
	if ! id "$GATE_USER" >/dev/null 2>&1; then
		say "creating the user $GATE_USER"
		useradd --create-home --shell /bin/bash "$GATE_USER"
	fi
	chown -R "$GATE_USER:$GATE_USER" "$ROOT"
	install -d -m 0700 -o "$GATE_USER" -g "$GATE_USER" "/run/user/$(id -u "$GATE_USER")"
}

# The environment of this script, then of each program above it, the nearest first.
callers_environment() {
	local pid=$$
	while [ "$pid" -gt 0 ]; do
		cat "/proc/$pid/environ" 2>/dev/null || true
		pid="$(awk '$1 == "PPid:" { print $2 }' "/proc/$pid/status" 2>/dev/null)"
		pid="${pid:-0}"
	done
}

# A cloud container points curl, npm, pip and Git at a certificate bundle in
# root's private home, which the gate user cannot read: each of them then fails
# its first HTTPS request. Such a bundle is copied to a readable place, and the
# variables naming it are written, with the copy, to the file the user sources.
# sudo empties the environment, so those of the programs that called it are read too.
share_certificates() {
	local LC_ALL=C name value copy written=" "
	: >"$USER_ENV"
	while IFS='=' read -r -d '' name value; do
		[[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ && "$written" != *" $name "* ]] || continue
		[ -f "$value" ] && ! runuser -u "$GATE_USER" -- test -r "$value" || continue
		grep -q -- '-----BEGIN CERTIFICATE-----' "$value" || continue
		# Certificates are public; a file that also holds a key is not shared.
		! grep -q -- 'PRIVATE KEY-----' "$value" || continue
		copy="$TOOLS_DIR/$(basename "$value")"
		install -m 0644 "$value" "$copy"
		printf 'export %s=%q\n' "$name" "$copy" >>"$USER_ENV"
		written+="$name "
	done < <(callers_environment)
	chmod 0644 "$USER_ENV"
}

while [ "$#" -gt 0 ]; do
	case "$1" in
		--user)
			[ "$#" -ge 2 ] || die "--user requires a name"
			GATE_USER="$2"
			shift 2
			;;
		--wine-runtime)
			exec node "$WINE_HOST" --install
			;;
		*) die "unknown option '$1'" ;;
	esac
done

[ "$(id -u)" = 0 ] || die "run it as root (sudo); only --wine-runtime needs no root"
case "$GATE_USER" in
	root) die "the gates refuse root: choose another --user" ;;
	dev) die "a user named dev would redact every « dev » in the driver logs: choose another --user" ;;
esac
[ "$(dpkg --print-architecture)" = amd64 ] || die "the pinned AutoHotkey, Node and PowerShell are x64 builds"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$TOOLS_DIR"
install_packages
install_node
install_powershell
install_ruff
install_nsis
install_go
create_user
share_certificates
say "preparing Wine for $GATE_USER"
USER_HOME="$(getent passwd "$GATE_USER" | cut -d: -f6)"
runuser -u "$GATE_USER" -- env HOME="$USER_HOME" bash -c '. "$1" && exec "$2" "$3" --install' \
	bash "$USER_ENV" "$BIN_DIR/node" "$WINE_HOST"

cat <<EOF
[cloud-host] ready. Work as $GATE_USER from now on:
  su $GATE_USER -c '. $USER_ENV; export XDG_RUNTIME_DIR=/run/user/$(id -u "$GATE_USER") USER=$GATE_USER LOGNAME=$GATE_USER HOME=$USER_HOME PATH=$BIN_DIR:\$PATH; cd $ROOT; bash'
Then: npm ci, npm run doctor.
EOF
