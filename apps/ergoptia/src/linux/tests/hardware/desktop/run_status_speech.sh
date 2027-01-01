#!/usr/bin/env bash
# tests/hardware/desktop/run_status_speech.sh
#
# A desktop for run_status_speech.lua: an X server, a private session bus and a
# throwaway HOME.
#
# Needs Xvfb, dbus-run-session, luajit with luv and lgi, and WebKit2GTK 4.1's
# introspection data (gir1.2-webkit2-4.1), with ATK 2.50 or later.
# Exit 0 = every check held; 1 = a failure; 2 = no environment.

set -u
cd "$(dirname "$0")/../../.." || exit 2
for tool in Xvfb dbus-run-session luajit; do
	command -v "${tool}" >/dev/null 2>&1 || { echo "ENVIRONMENT: ${tool} is missing" >&2; exit 2; }
done
# lua-lgi installs for the distro's Lua, not for LuaJIT.
export LUA_PATH='./?.lua;./?/init.lua;../common/?.lua;../common/?/init.lua;/usr/share/lua/5.1/?.lua;/usr/share/lua/5.1/?/init.lua;;'
export LUA_CPATH='/usr/lib/x86_64-linux-gnu/lua/5.1/?.so;;'
WORK="$(mktemp -d)"
DISPLAY_NUMBER=":$((60 + RANDOM % 9))"
Xvfb "${DISPLAY_NUMBER}" -nolisten tcp >/dev/null 2>&1 &
XVFB=$!
trap 'kill "${XVFB}" 2>/dev/null; rm -rf "${WORK}"' EXIT
for _ in $(seq 40); do [ -S "/tmp/.X11-unix/X${DISPLAY_NUMBER#:}" ] && break; sleep 0.25; done
mkdir -p "${WORK}/run" && chmod 700 "${WORK}/run"
DISPLAY="${DISPLAY_NUMBER}" HOME="${WORK}" XDG_DATA_HOME="${WORK}/.local/share" \
	XDG_CONFIG_HOME="${WORK}/.config" XDG_RUNTIME_DIR="${WORK}/run" \
	dbus-run-session -- luajit tests/hardware/desktop/run_status_speech.lua
