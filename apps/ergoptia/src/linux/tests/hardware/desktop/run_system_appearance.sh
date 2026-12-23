#!/usr/bin/env bash
# tests/hardware/desktop/run_system_appearance.sh
#
# A dark desktop for run_system_appearance.lua: an X server, a private session
# bus with a stand-in settings portal (settings_portal.py) and a throwaway HOME.
#
# Needs Xvfb, dbus-run-session, python3-gi, luajit with luv and lgi, and
# WebKit2GTK 4.1's introspection data (gir1.2-webkit2-4.1).
# Exit 0 = every check held; 1 = a failure; 2 = no environment.

set -u
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")" || exit 2
cd "$(dirname "$0")/../../.." || exit 2
for tool in Xvfb dbus-run-session python3 luajit; do
	command -v "${tool}" >/dev/null 2>&1 || { echo "ENVIRONMENT: ${tool} is missing" >&2; exit 2; }
done
# lua-lgi installs for the distro's Lua, not for LuaJIT.
export LUA_PATH='./?.lua;./?/init.lua;../_shared/?.lua;../_shared/?/init.lua;/usr/share/lua/5.1/?.lua;/usr/share/lua/5.1/?/init.lua;;'
export LUA_CPATH='/usr/lib/x86_64-linux-gnu/lua/5.1/?.so;;'
if [ "${1:-}" = "--inside" ]; then
	python3 tests/hardware/desktop/settings_portal.py --ready-file "${HOME}/portal.ready" --values 1,2 &
	PORTAL=$!
	for _ in $(seq 40); do [ -f "${HOME}/portal.ready" ] && break; sleep 0.25; done
	[ -f "${HOME}/portal.ready" ] || { echo "ENVIRONMENT: the settings portal did not start" >&2; exit 2; }
	luajit tests/hardware/desktop/run_system_appearance.lua "${PORTAL}"
	STATUS=$?
	kill "${PORTAL}" 2>/dev/null
	exit "${STATUS}"
fi
WORK="$(mktemp -d)"
DISPLAY_NUMBER=":$((70 + RANDOM % 9))"
Xvfb "${DISPLAY_NUMBER}" -nolisten tcp >/dev/null 2>&1 &
XVFB=$!
trap 'kill "${XVFB}" 2>/dev/null; rm -rf "${WORK}"' EXIT
for _ in $(seq 40); do [ -S "/tmp/.X11-unix/X${DISPLAY_NUMBER#:}" ] && break; sleep 0.25; done
mkdir -p "${WORK}/run" && chmod 700 "${WORK}/run"
DISPLAY="${DISPLAY_NUMBER}" HOME="${WORK}" XDG_DATA_HOME="${WORK}/.local/share" \
	XDG_CONFIG_HOME="${WORK}/.config" XDG_RUNTIME_DIR="${WORK}/run" \
	dbus-run-session -- bash "$SELF" --inside
