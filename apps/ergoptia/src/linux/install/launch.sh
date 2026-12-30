#!/usr/bin/env bash
# apps/ergoptia/src/linux/install/launch.sh
#
# Graphical package entry point. Authenticate missing input permissions before
# the daemon grabs a keyboard, so the user can type into the system prompt.

set -euo pipefail
# The sentences this script prints, in the user's language (install/messages.sh).
source "$(dirname -- "${BASH_SOURCE[0]}")/messages.sh"
DRIVER_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
# Puts the program of a `missing-program NAME` line in BASH_REMATCH[1]. In Turkish,
# [a-z] leaves the letter i out.
names_missing_program() {
	local LC_ALL=C
	[[ "$1" =~ ^missing-program\ ([A-Za-z0-9._+-]+)$ ]]
}
unset ERGOPTI_LITERAL_DIRECT ERGOPTI_LITERAL_DAEMON
case "$DRIVER_ROOT${ERGOPTI_RUNTIME_PREFIX:-}" in
	*[\;\?]*)
		export ERGOPTI_LITERAL_DRIVER_ROOT="$DRIVER_ROOT"
		# shellcheck source=../core/fs/engine/common_folder.sh
		. "$DRIVER_ROOT/core/fs/engine/common_folder.sh"
		if [ -f "$DRIVER_ROOT/../$ERGOPTI_COMMON_CHECKOUT/core/i18n/data/locales/en.json" ]; then
			export ERGOPTI_LITERAL_SHARED_ROOT="$DRIVER_ROOT/../$ERGOPTI_COMMON_CHECKOUT"
		elif [ -f "$DRIVER_ROOT/../$ERGOPTI_COMMON_PACKAGE/core/i18n/data/locales/en.json" ]; then
			export ERGOPTI_LITERAL_SHARED_ROOT="$DRIVER_ROOT/../$ERGOPTI_COMMON_PACKAGE"
		else
			export ERGOPTI_LITERAL_SHARED_ROOT="$DRIVER_ROOT/$ERGOPTI_COMMON_PACKAGE"
		fi ;;
	*) unset ERGOPTI_LITERAL_DRIVER_ROOT ERGOPTI_LITERAL_SHARED_ROOT ERGOPTI_LITERAL_NATIVE_MODULES ;;
esac
GROUPS_REFRESHED=false
if [ "${1:-}" = --groups-refreshed ]; then GROUPS_REFRESHED=true; shift; fi
SESSION_START=false
SERVICE_MODE=false
# The login autostart alone (--session-start) leaves a running instance alone;
# any other launch restarts it, as Windows' #SingleInstance Force does (MLC-003).
AUTOSTART=false
if [ "${1:-}" = --service ]; then SERVICE_MODE=true; shift; fi
if [ "${1:-}" = --session-start ]; then
	AUTOSTART=true
	shift
	# The native autostart entry already carries --tray. Avoid duplicating it
	# while keeping every supplied daemon argument in its original order.
	has_tray=false
	for value in "$@"; do if [ "$value" = --tray ]; then has_tray=true; fi; done
	if ! "$has_tray"; then set -- --tray "$@"; fi
fi
for arg in "$@"; do if [ "$arg" = --tray ]; then SESSION_START=true; fi; done

# Match the daemon's argument-wide help scan before acquiring session state.
# Help neither starts a user service nor needs input permissions or a lock.
DAEMON_LAUNCH=true
for arg in "$@"; do
	if [ "$arg" = --help ] || [ "$arg" = -h ]; then DAEMON_LAUNCH=false; fi
done

# Only the desktop's bare tray request can be represented by the unit. Any
# additional daemon arguments must reach the daemon itself in their original order.
# The AppImage (ERGOPTI_PORTABLE_LAUNCH, set by its AppRun) installs no unit:
# its desktop launch runs the daemon from here.
PORTABLE_LAUNCH=false
if [ "${ERGOPTI_PORTABLE_LAUNCH:-}" = 1 ]; then PORTABLE_LAUNCH=true; fi
# An App Cloner clone of this application keeps its own folders, which the unit
# does not have: it runs from here too, and never restarts the original's unit.
APP_CLONE="${ERGOPTI_APP_CLONE:-}"
# A bare --tray, the only request below, is a daemon launch and a session start.
if ! "$SERVICE_MODE" && ! "$PORTABLE_LAUNCH" && [ -z "$APP_CLONE" ] \
	&& [ "$#" -eq 1 ] && [ "$1" = --tray ] && command -v systemctl >/dev/null 2>&1 \
	&& systemctl --user show-environment >/dev/null 2>&1; then
	# A standalone installation that public_names.sh has not renamed yet has its
	# unit under the name of 1.2.x.
	UNIT_NAME=ergoptia.service
	if [[ "$DRIVER_ROOT" = */lib/ergopti/linux ]] && [ ! -f "${DRIVER_ROOT%/lib/ergopti/linux}/bin/ergoptia" ]; then
		UNIT_NAME=ergopti-hotstrings.service
	fi
	# The packaged unit remains the sole startup owner when systemd is present.
	# XDG only starts the daemon directly on non-systemd desktops.
	systemctl --user daemon-reload
	# The unit runs in the user manager's environment, not this session's.
	# GNOME and Plasma publish their display there; i3, Openbox and sway
	# without a session manager may not, which started a daemon with no
	# display at all. A manager that outlived an earlier Wayland login also
	# keeps its WAYLAND_DISPLAY, which the daemon's display probe would trust
	# in this X11 session. Publish what this graphical session has and retire
	# the Wayland socket it lacks; a launch with no display changes nothing.
	if [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
		session_variables=()
		for variable in DISPLAY WAYLAND_DISPLAY XAUTHORITY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE; do
			if [ -n "${!variable:-}" ]; then session_variables+=("$variable"); fi
		done
		systemctl --user import-environment "${session_variables[@]}"
		if [ -z "${WAYLAND_DISPLAY:-}" ]; then systemctl --user unset-environment WAYLAND_DISPLAY; fi
	fi
	# A relaunch from the application menu restarts a running unit; systemd stops
	# it with SIGTERM, the daemon's controlled exit (MLC-003).
	if ! "$AUTOSTART" && systemctl --user is-active --quiet "$UNIT_NAME"; then
		ergopti_msg launch.restarting >&2
		systemctl --user restart "$UNIT_NAME"
		exit 0
	fi
	systemctl --user start "$UNIT_NAME"
	exit 0
fi

for arg in "$@"; do
	if "$DAEMON_LAUNCH" && [ "$arg" = --tray ]; then
		uid="$(id -u)"
		groups=" $(id -nG "$uid") "
		if [[ "$groups" != *' input '* || "$groups" != *' uinput '* ]]; then
			if ! command -v pkexec >/dev/null 2>&1; then
				export ERGOPTI_MISSING_PROGRAM=pkexec
				printf '%s\n' 'missing-program pkexec' >&2
				break
			fi
			status=0
			setup_root="$DRIVER_ROOT"
			if "$PORTABLE_LAUNCH"; then
				# root cannot read a user's FUSE mount, which is where the AppImage's
				# files are: pkexec gets a private copy of the privileged part.
				setup_root="$(mktemp -d "${TMPDIR:-/tmp}/ergopti-permissions.XXXXXX")"
				mkdir -p "$setup_root/install/uinput" "$setup_root/_generated"
				cp -- "$DRIVER_ROOT/install/setup_permissions.sh" "$DRIVER_ROOT/install/messages.sh" \
					"$setup_root/install/"
				cp -- "$DRIVER_ROOT/install/uinput/99-ergopti-uinput.rules" "$DRIVER_ROOT/install/uinput/ergopti-uinput.conf" \
					"$setup_root/install/uinput/"
				cp -R -- "$DRIVER_ROOT/_generated/shell_messages" "$setup_root/_generated/"
				chmod -R a+rX "$setup_root"
			fi
			diagnostic="$(pkexec /bin/bash "$setup_root/install/setup_permissions.sh" --user "$uid" 2>&1 >/dev/null)" || status=$?
			if "$PORTABLE_LAUNCH"; then rm -rf -- "$setup_root"; fi
			if [ -n "$diagnostic" ]; then printf '%s\n' "$diagnostic" >&2; fi
			if [ "$status" -ne 0 ]; then
				# EX_UNAVAILABLE plus a `missing-program NAME` line: no window exists
				# yet, so the daemon (platform/input/access.lua) tells the user, in
				# their language, which program to install.
				last_line="${diagnostic##*$'\n'}"
				if [ "$status" -eq 69 ] && names_missing_program "$last_line"; then
					export ERGOPTI_MISSING_PROGRAM="${BASH_REMATCH[1]}"
					break
				fi
				ergopti_msg launch.authorization_failed >&2
				# A desktop launch of the AppImage has no terminal: the daemon's
				# tray then names the problem and the way to fix it, where an
				# exit here left nothing on screen.
				if "$PORTABLE_LAUNCH"; then break; fi
				exit 78
			fi
		fi
		groups=" $(id -nG) "
		if [[ "$groups" != *' input '* || "$groups" != *' uinput '* ]]; then
			if "$GROUPS_REFRESHED"; then
				ergopti_msg launch.groups_unavailable >&2
				exit 78
			fi
			# sg acquires only its named group. Nest both missing groups, then
			# verify the resulting credentials before taking the instance lock.
			# POSIX quoting is required: sg uses the account's command shell.
			quote() { printf "'%s'" "${1//\'/\'\\\'\'}"; }
			command="exec /bin/bash $(quote "$DRIVER_ROOT/install/launch.sh") --groups-refreshed"
			if "$SERVICE_MODE"; then command+=' --service'; fi
			for value in "$@"; do command+=" $(quote "$value")"; done
			for group in input uinput; do
				if [[ "$groups" != *" $group "* ]]; then
					command="exec sg $group -c $(quote "$command")"
				fi
			done
			exec /bin/bash -c "$command"
		fi
		break
	fi
done

# Prints the App Cloner clone a process belongs to, from its environment: an
# empty line for the original application.
#
# The kernel hands an environment out in several reads, and cuts it short when
# the process ends or runs another program meanwhile. A cut text lacks the
# clone's name, so a clone would pass for the original: only two readings in a
# row that agree are believed.
# @param $1 The process's environment file (/proc/<pid>/environ).
# @return 0 with the name printed, 1 when the process has no environment (left).
ergopti_holder_clone() {
	local entry clone text="" previous
	while :; do
		previous="$text"
		text=""
		clone=""
		while IFS= read -r -d '' entry; do
			text+="$entry"$'\n'
			case "$entry" in ERGOPTI_APP_CLONE=*) clone="${entry#*=}" ;; esac
		done 2>/dev/null <"$1" || true
		if [ "$text" = "$previous" ]; then break; fi
	done
	if [ -z "$text" ]; then return 1; fi
	printf '%s\n' "$clone"
}

# Whether a holder of the instance lock belongs to another copy: the original
# for a clone, or another clone.
#
# The short programs a daemon runs hold its lock too, and two readings of one
# that is ending can be cut at the same place and agree. Another copy is still
# there a moment later, such a program is not.
# @param $1 The process's environment file (/proc/<pid>/environ).
# @return 0 when it is another copy, 1 when it is this one or has left.
ergopti_holder_is_another_copy() {
	local clone attempt
	for attempt in 1 2 3; do
		if [ "$attempt" -gt 1 ]; then /bin/sleep 0.1; fi
		clone="$(ergopti_holder_clone "$1")" || return 1
		if [ "$clone" = "$APP_CLONE" ]; then return 1; fi
	done
	return 0
}

# Asks the processes holding the instance lock (descriptor 9 here) for their
# controlled exit and waits for the lock, within the daemon's own quit deadline
# plus a margin (_generated/launch_timings.sh).
#
# An App Cloner clone (ERGOPTI_APP_CLONE, exported by its launcher) is another
# application: it never closes the original, the original never closes it, and
# two clones leave each other alone. One keyboard still has one owner, so the
# launch is refused.
# @param $1 The instance lock's path.
# @return 0 once this launch holds the lock, 1 when it did not get it, 3 when a
#   clone, or the original of this clone, holds it.
ergopti_restart_lock_holders() {
	local lock_path="$1" fd pid holders=()
	for fd in /proc/[0-9]*/fd/*; do
		# A test of the shell itself: a program started per open file took ten
		# seconds on a session that holds ten thousand of them.
		[ "$fd" -ef "$lock_path" ] || continue
		pid="${fd#/proc/}"
		pid="${pid%%/*}"
		if [ "$pid" != "$$" ] && [ "$pid" != "${BASHPID:-$$}" ]; then holders+=("$pid"); fi
	done
	if [ "${#holders[@]}" -eq 0 ]; then return 1; fi
	for pid in "${holders[@]}"; do
		# A holder that left meanwhile, such as a program the daemon ran, is
		# nobody's application, not the original.
		if ergopti_holder_is_another_copy "/proc/$pid/environ"; then return 3; fi
	done
	ergopti_msg launch.restarting >&2
	kill -TERM "${holders[@]}" 2>/dev/null || true
	# shellcheck source=../_generated/launch_timings.sh
	source "$DRIVER_ROOT/_generated/launch_timings.sh"
	local wait_ms=$((ERGOPTI_USER_QUIT_DEADLINE_MS + ERGOPTI_QUIT_HANDSHAKE_MARGIN_MS))
	# BusyBox flock has no -w: a blocking flock under timeout bounds the wait on
	# util-linux and BusyBox alike.
	timeout "$((wait_ms / 1000))" flock 9
}

# Says why this launch stops. A launch from the application menu has no terminal
# to read stderr in, so the desktop is told too; a missing or refused notifier
# leaves the line on stderr, which the session records.
# @param $1 The localized sentence.
ergopti_refuse_launch() {
	printf '%s\n' "$1" >&2
	if [ ! -t 2 ]; then
		/usr/bin/timeout 5 /usr/bin/notify-send --app-name=Ergoptia --icon=ergoptia -- Ergoptia "$1" \
			9>&- >/dev/null 2>&1 || true
	fi
}

# Every daemon launch, including a terminal launch, takes the instance lock.
if "$DAEMON_LAUNCH"; then
	lock_base="${XDG_RUNTIME_DIR:-}"
	if [ -z "$lock_base" ]; then
		if [[ "${HOME:-}" != /* ]]; then
			ergopti_msg launch.session_lock_invalid >&2
			exit 78
		fi
		lock_base="$HOME/.cache"
	fi
	if [[ "$lock_base" != /* ]]; then
		ergopti_msg launch.session_lock_invalid >&2
		exit 78
	fi
	# The application's XDG folder (app_dirs; this launcher cannot read the
	# generated Lua table before the lock is held).
	lock_root="$lock_base/ergoptia"
	install -d -m 700 "$lock_root"
	# Read/write open never waits for a peer on a foreign FIFO. Inspect the
	# resulting descriptor, not the path, before accepting flock ownership.
	exec 9<>"$lock_root/ergopti.lock"
	if [ ! -f /proc/self/fd/9 ]; then
		# Emit pre-boot developer evidence without loading locale/config owners
		# before the singleton exists. This is a source/code/path record.
		lock_refusal="[session_lock] code=not_regular path=$lock_root/ergopti.lock"
		printf '%s\n' "$lock_refusal" >&2
		exit 78
	fi
	# BusyBox and util-linux share -n and report contention with status 1.
	# BusyBox also uses 1 for native errors, which print a diagnostic. Preserve
	# those errors instead of silently reporting an already-running instance.
	# The lock remains on our open file description when this child exits.
	if lock_diagnostic="$(flock -n 9 2>&1)"; then
		if [ -n "$lock_diagnostic" ]; then printf '%s\n' "$lock_diagnostic" >&2; fi
		:
	else
		status=$?
		if [ "$status" -eq 1 ] && [ -z "$lock_diagnostic" ]; then
			# The login autostart racing the unit is expected and leaves the
			# running daemon alone.
			if "$AUTOSTART"; then
				ergopti_msg launch.already_running "$lock_root/ergopti.lock" >&2
				exit 0
			fi
			# A direct launch restarts the running daemon, as Windows'
			# #SingleInstance Force does (MLC-003, decided by the maintainer on
			# 2026-11-11): the lock holders are asked for their controlled exit
			# (SIGTERM), and the launch takes the lock once they released it.
			# A tray launch that cannot restart the holder keeps its session
			# start contract (status 0); a direct launch reports EX_TEMPFAIL.
			restart_status=0
			ergopti_restart_lock_holders "$lock_root/ergopti.lock" || restart_status=$?
			if [ "$restart_status" -ne 0 ]; then
				if [ "$restart_status" -eq 3 ]; then
					ergopti_refuse_launch "$(ergopti_msg launch.clone_running)"
				else
					ergopti_refuse_launch "$(ergopti_msg launch.already_running "$lock_root/ergopti.lock")"
				fi
				if "$SESSION_START"; then exit 0; fi
				exit 75
			fi
		else
			if [ -n "$lock_diagnostic" ]; then printf '%s\n' "$lock_diagnostic" >&2; fi
			exit "$status"
		fi
	fi
	# LuaJIT restricts inheritance before loading modules that launch children.
	export ERGOPTI_SESSION_LOCK_FD=9
	# Every install kind starts here, so the GNOME Shell extension and KWin
	# script are installed (first run) or refreshed (update) for this user.
	# Never fatal: without them per-application rules are only inactive.
	bash "$DRIVER_ROOT/install/compositor_focus.sh" install "$DRIVER_ROOT" 9>&- || true
	# A package upgraded from ergopti (1.1.x) carries the user's start-at-login
	# choice to the renamed entry. A refusal leaves the former entry in place
	# and is reported by the script; the daemon starts either way.
	if [ "$DRIVER_ROOT" = /usr/lib/ergopti ]; then
		bash "$DRIVER_ROOT/install/start_at_login.sh" migrate 9>&- || true
	fi
	# A standalone installation takes the application's name at a later start
	# than an update's first one: the update watcher may still put the previous
	# version back, which knows only the former names.
	if [[ "$DRIVER_ROOT" = */lib/ergopti/linux ]] && [ -z "${ERGOPTI_UPDATER_BOOT_READY:-}" ]; then
		( source "$DRIVER_ROOT/install/config_home.sh" \
			&& ergopti_resolve_config_home names_config \
			&& exec "$BASH" "$DRIVER_ROOT/install/startup/public_names.sh" rename "${DRIVER_ROOT%/lib/ergopti/linux}" "$names_config" ) 9>&- || true
	fi
fi

# A package's private runtime (network-runtime-env.sh, sourced by its wrapper)
# names the one LuaJIT it runs; install.sh's source install has none.
if [ -n "${ERGOPTI_RUNTIME_PREFIX:-}" ]; then
	exec "$ERGOPTI_RUNTIME_PREFIX/bin/luajit" "$DRIVER_ROOT/ergopti_hotstrings.lua" "$@"
fi
exec luajit "$DRIVER_ROOT/ergopti_hotstrings.lua" "$@"
