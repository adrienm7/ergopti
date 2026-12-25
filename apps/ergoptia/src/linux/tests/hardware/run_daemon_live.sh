#!/usr/bin/env bash
# apps/ergoptia/src/linux/tests/hardware/run_daemon_live.sh
#
# A desktop for run_daemon_live.lua: an X server, a session bus, the
# accessibility bus, a window manager, a focused GTK text field (the fail-closed
# privacy gate lets nothing expand without one), menu/sni_host.py standing in for
# the panel, and core/fake_llm_server.py standing in for a hosted AI API. Then the
# real daemon, a real trigger, a real prediction, and the tray it shows.
#
# Needs root (uinput and the grab), Xvfb, dbus-launch, at-spi2-core, openbox,
# xkbcomp, xclip, python3-gi with Gtk 3, lua-lgi. Run from anywhere.
# Exit 0 = expansion and tray both verified; 1 = a failure; 2 = no environment.

set -u
cd "$(dirname "$0")/../.." || exit 2
export LUA_PATH='./?.lua;./?/init.lua;../_shared/?.lua;../_shared/?/init.lua;;'
# lua-lgi installs for the distro's Lua, not for LuaJIT. Without it the daemon
# has no tooltip renderer, retires every prediction offer it cannot draw, and
# the AI phase sees its accepting digit typed instead.
export LUA_PATH="${LUA_PATH};/usr/share/lua/5.1/?.lua;/usr/share/lua/5.1/?/init.lua"
export LUA_CPATH="/usr/lib/x86_64-linux-gnu/lua/5.1/?.so;;"
# Run as root under sudo, the runner user's XDG_RUNTIME_DIR is inherited, and a
# dconf client there creates its dconf folder owned by root: every later
# gsettings of that user is then refused (desktop-webview, 2026-11-25). Root
# keeps its session files in a runtime folder of its own.
if [ "$(id -u)" = 0 ]; then
	XDG_RUNTIME_DIR="$(mktemp -d)" || exit 2
	export XDG_RUNTIME_DIR
fi
BUS_LAUNCHER=""
for candidate in /usr/libexec/at-spi-bus-launcher /usr/lib/at-spi2-core/at-spi-bus-launcher; do
	[ -x "${candidate}" ] && BUS_LAUNCHER="${candidate}" && break
done
for tool in Xvfb dbus-launch openbox python3 luajit xkbcomp xclip gdbus; do
	command -v "${tool}" >/dev/null 2>&1 || { echo "ENVIRONMENT: ${tool} is missing" >&2; exit 2; }
done
[ -n "${BUS_LAUNCHER}" ] || { echo "ENVIRONMENT: at-spi-bus-launcher is missing" >&2; exit 2; }
luajit -e 'require("lgi")' >/dev/null 2>&1 || { echo "ENVIRONMENT: lgi is unreachable from LuaJIT (lua-lgi)" >&2; exit 2; }
python3 tests/hardware/core/test_atspi_fixture_lifetime.py || exit 1
python3 tests/hardware/ai/test_llm_selection_focus_state.py || exit 1
# Keep the new race regressions on the native lane, beyond recorder-based units.
for probe in core/run_window_focus_identity.py ai/run_llm_prediction_acceptance.py ai/run_llm_selection_focus.py hotstrings/run_user_hotstring_destination.py core/run_secure_focus_watch.py; do
	python3 "tests/hardware/${probe}" || exit 1
done

Xvfb :58 -screen 0 1024x768x24 >/dev/null 2>&1 &
PIDS="$!"
export DISPLAY=:58
eval "$(dbus-launch --sh-syntax)"
PIDS="${PIDS} ${DBUS_SESSION_BUS_PID}"
# The daemon moves the fixture's plaintext API key to the secret service in
# the background. A locked keyring once held the boot before its output
# keyboard opened: secret-tool store waited on a prompt nobody here can
# dismiss (5bf79358). The daemon below runs with a secret-tool that blocks the
# same way (decided by the maintainer on 2026-11-11: that must never delay
# input readiness); run_daemon_live.lua checks the daemon is ready meanwhile.
SECRET_TOOL_SHIM="$(mktemp -d)"
export ERGOPTI_LIVE_SECRET_TOOL_MARKER="${SECRET_TOOL_SHIM}/blocked"
printf '#!/bin/sh\n: > "%s"\nexec sleep 600\n' "${ERGOPTI_LIVE_SECRET_TOOL_MARKER}" > "${SECRET_TOOL_SHIM}/secret-tool"
# Without a default keyring the daemon stores nothing unasked, and this bus has none:
# its keyring says it is unlocked, and the store then blocks.
cat > "${SECRET_TOOL_SHIM}/gdbus" <<GDBUS
#!/bin/sh
case "\$*" in
*/org/freedesktop/secrets/aliases/default*) echo '(<false>,)' ;;
*) exec "$(command -v gdbus)" "\$@" ;;
esac
GDBUS
chmod 700 "${SECRET_TOOL_SHIM}/secret-tool" "${SECRET_TOOL_SHIM}/gdbus"
"${BUS_LAUNCHER}" --launch-immediately >/dev/null 2>&1 &
PIDS="${PIDS} $!"
sleep 1
openbox >/dev/null 2>&1 &
PIDS="${PIDS} $!"
sleep 1
# Native virtual-keyboard custody runs before the timed tray/daemon host. Its
# two explicit sources and output use real production FFI ports, then retire.
luajit tests/hardware/run_modifier_custody.lua
CUSTODY=$?
# The input-owner prerequisite must cross real evdev/uinput descriptors too.
# The existing subreaper retains its exact 40-second deadline and owned cleanup;
# unavailable devices, missing bootstrap admission and any native failure refuse.
if [ "${CUSTODY}" = "0" ]; then
	python3 tests/hardware/core/run_native_subreaper.py luajit tests/hardware/core/run_input_owner_real.lua
	CUSTODY=$?
fi
# Saved simultaneous configuration crosses the original Manager and publisher.
# Its distinct kernel supplement retains the existing subreaper deadline.
if [ "${CUSTODY}" = "0" ]; then
	if [ "${GITHUB_ACTIONS:-}" = true ]; then
		mode=full
		if [ -z "${RUNNER_TEMP:-}" ]; then CUSTODY=2; fi
		receipt="${RUNNER_TEMP:-}/stable-linux-simultaneous-native.json"
		if [ "$CUSTODY" = "0" ]; then
			node ../../../../tools/ci/release/dev-release-qualification.cjs --scope linux-simultaneous-native --receipt "$receipt" || CUSTODY=$?
		fi
		if [ "$CUSTODY" = "0" ]; then
			mode="$(node ../../../../tools/ci/release/dev-release-qualification.cjs --scope linux-simultaneous-native --validate-scope-receipt "$receipt")" || CUSTODY=$?
		fi
	else
		mode=full
	fi
	if [ "$CUSTODY" != "0" ]; then
		: # The existing owned-host failure enclosure below performs cleanup.
	elif [ "$mode" = deferred ]; then
		echo '[DEFERRED] linux-simultaneous-native: qualified=false; saved-configuration supplement not executed.'
	elif [ "$mode" = full ]; then
		python3 tests/hardware/core/run_native_subreaper.py luajit tests/hardware/run_simultaneous_configuration_real.lua
		CUSTODY=$?
	else
		CUSTODY=2
	fi
fi
if [ "${CUSTODY}" != "0" ]; then
	# shellcheck disable=SC2086
	kill ${PIDS} 2>/dev/null
	exit "${CUSTODY}"
fi

# A Cerebras-style API on loopback for the AI phase, answering with ASCII-escaped
# JSON as Python servers do.
LLM_READY="$(mktemp -u)"

# The matcher must observe exactly what two real source keyboards emit.
if ! luajit tests/hardware/run_hook_text_custody.lua; then
	# shellcheck disable=SC2086
	kill ${PIDS} 2>/dev/null
	exit 1
fi

# NumLock must survive genuine source changes with fresh native LED feedback.
for mode in add remove; do
	if ! python3 tests/hardware/core/run_native_subreaper.py luajit tests/hardware/run_numlock_hotplug.lua "$mode"; then
		# shellcheck disable=SC2086
		kill ${PIDS} 2>/dev/null
		exit 1
	fi
done

# The kernel prerequisites need XKB but no focused editor. Starting the bounded
# editor before them let its 30-second lifetime expire before daemon admission.
# This host's lifetime covers the tray host's 60-second budget and startup.
python3 tests/hardware/core/atspi_fixture_app.py editor --lifetime-seconds 120 >/dev/null 2>&1 &
EDITOR_PID=$!
PIDS="${PIDS} ${EDITOR_PID}"
sleep 2

export ERGOPTI_LIVE_LLM_PORT=18431
export ERGOPTI_LIVE_LLM_LOG="$(mktemp)"
export ERGOPTI_LIVE_LLM_REPLY=" que tout le monde va bien"
# What a model answers the rewrite prompt, which Super+Space runs in the probe.
export ERGOPTI_LIVE_LLM_REWRITE_REPLY="REWRITE: Ok pour jeudi"
python3 tests/hardware/core/fake_llm_server.py --port "${ERGOPTI_LIVE_LLM_PORT}" --log "${ERGOPTI_LIVE_LLM_LOG}" \
	--reply "${ERGOPTI_LIVE_LLM_REPLY}" --rewrite-reply "${ERGOPTI_LIVE_LLM_REWRITE_REPLY}" \
	--ready-file "${LLM_READY}" &
PIDS="${PIDS} $!"
for _ in $(seq 1 40); do [ -f "${LLM_READY}" ] && break; sleep 0.25; done
[ -f "${LLM_READY}" ] || { echo "ENVIRONMENT: the fake LLM API never started" >&2; exit 2; }

READY="$(mktemp -u)"
REPORT="$(mktemp)"
# The host stays the session's watcher until the daemon has exited, as a panel
# does: the daemon checks 15 s after its icon that something hosts it (TRAY-03),
# and a host gone by then makes it open a « no tray » window over the editor.
python3 tests/hardware/menu/sni_host.py --ready-file "${READY}" --timeout 60 --settle 3 --hold \
	--expect-icon-file --min-labels 5 --forbid-raw-keys --expect-label "Tap-Holds" > "${REPORT}" &
HOST=$!
for _ in $(seq 1 40); do [ -f "${READY}" ] && break; sleep 0.25; done
[ -f "${READY}" ] || { echo "ENVIRONMENT: the StatusNotifier host never started" >&2; exit 2; }

echo "=== the whole daemon, live ==="
if ! kill -0 "${EDITOR_PID}" 2>/dev/null; then
	echo "ENVIRONMENT: the focused editor exited before daemon admission" >&2
	# shellcheck disable=SC2086
	kill ${PIDS} "${HOST}" 2>/dev/null
	exit 2
fi
ERGOPTI_FIXTURE_COMMANDS="${SECRET_TOOL_SHIM}" luajit tests/hardware/run_daemon_live.lua
TYPED=$?
kill -TERM "${HOST}" 2>/dev/null
wait "${HOST}"
TRAY=$?
echo "--- the tray the daemon showed ---"
cat "${REPORT}"
# shellcheck disable=SC2086
kill ${PIDS} 2>/dev/null
[ "${TYPED}" = "2" ] && exit 2
if [ "${TRAY}" != "0" ]; then echo "FAIL the tray did not register as expected"; fi
[ "${TYPED}" = "0" ] && [ "${TRAY}" = "0" ]
