#!/usr/bin/env bash
# tools/dev/collect-macos-field-report.sh

# ==============================================================================
# MODULE: macOS field report collector
# DESCRIPTION:
# One command for a session on a real Mac: it gathers the evidence the
# coordinator reads (system and toolchain facts, the field run of the
# developer app, the input-source probe, today's ErgoptiPlus logs, their
# digest and their analysis) and stores it under docs/field-reports/. With
# --push only (the maintainer's run) it first updates the field branch from
# its base (dev unless it was derived from another branch), then commits and
# pushes the branch. The logs are
# gitignored, so they are added with `git add -f`; the logger already masks
# secrets, the home folder, e-mail addresses and personal names, and the
# summary lists every file it adds. The step outputs are raw command output, so
# the whole folder goes through tools/dev/field-report-redact.py before the
# commit, which is refused when a trace of the user or the Mac remains.
#
# The field run: the collector opens the developer app of this clone when it
# is not running (tools/dev/run-macos-dev-app.sh, which builds it first when
# no developer app exists), asks it through the clone folder it declares to run
# every Debug field check, the diagnostics collection and the Ollama and MLX
# download flows (diagnostics/engine/field_run/field_run.lua; contract in
# apps/ergoptia/src/macos/diagnostics/data/field_run.json), waits for its done marker
# until the request's own deadline plus a grace, and copies its results.
#
# The analysis: tools/dev/field-log-analyse.py, the analyser the three
# collectors share, reads the scrubbed day logs and writes analysis.md and
# analysis.json at the top of the report (errors grouped by template, every
# measured duration against the budget its code declares, lifecycle events,
# check verdicts, what to fix first) and prints its summary.
#
# USAGE (base.txt in the report names the branch and the commit it ran on):
#   bash tools/dev/collect-macos-field-report.sh         collect and save the
#     report locally: git is left alone (no update, no commit, no push), and
#     the terminal says where the folder is, to attach to an issue
#   bash tools/dev/collect-macos-field-report.sh --push  the maintainer's run:
#     from any branch outside a field/ branch it switches to
#     field/mac-<today>-<branch>, derived from that branch and created when
#     missing, updates it from its base, collects, commits and pushes
#   bash tools/dev/collect-macos-field-report.sh --installed  the complete run,
#     Karabiner included, on the signed dev prerelease instead of the developer
#     app: installs or updates it from GitHub, verified
#     (tools/dev/install-macos-dev-prerelease.sh), reopens it with this clone as
#     its field-run root, and runs every step in it, the owned runtime's first
#     install included (field_owned_install: the macOS administrator prompt and
#     the driver approval are the only human steps, and the terminal says so)
#
# The guided steps: the steps field_run.json declares with kind "guided" need
# one gesture of the person at the Mac (Wi-Fi off and on, a window moved,
# Ctrl+Caps Lock pressed, a menu row looked at). The app publishes the gesture
# in its prompt file; this terminal prints it once, rings, and, when it is a
# terminal, takes y (it worked), n (it did not) or s (skip) followed by Enter
# and writes the answer file. An observed step needs no answer: the app sees
# the gesture in its own state or log. No gesture within the step's bound is
# needs_person, never a pass.
#
# The TODO summary: tools/dev/field-todo-summary.py maps every point of
# TODO-tests-macos.md « To confirm on the Mac » to its verdict in todo_summary.md and
# todo_summary.json (apps/ergoptia/src/macos/diagnostics/data/field_todo_coverage.json).
#
# The machine facts (tools/dev/macos-field-diagnostics.sh): every Ergopti
# launcher, embedded Hammerspoon and owned runtime helper at the start, before
# the run, every FIELD_SAMPLER_SECONDS during it and at the end (a second
# driver is said at once in the terminal and first in the analysis), the other
# remappers and text expanders with Karabiner-Elements in detail, the TCC
# permissions when readable, Secure Event Input, the keyboards, the machine,
# the idle CPU per driver process with a `sample` of Hammerspoon over budget,
# the unified log of the run window, the launchd jobs and the app folders.
# tools/dev/field-report-facts.py turns their fact lines into 0_main/env.json
# and the step timings into 0_main/timeline.txt; the analysis reads both.
#
# The progress (tools/dev/field-report-steps.sh): every step prints
# "step k/N" with the previous report's duration, a heartbeat every 15 s while
# it runs (with the hint when it waits for the person), then its verdict and
# duration; a new step is stopped at its bound.
#
# Not raised: the driver's log level. The field run protocol has no request
# for it and the collector never writes the user's configuration; the analysis
# says when the logs hold no DEBUG line, so the next run sets Debug > Log level.
#
# By default the field run tests the branch itself: the developer app of this
# clone, which any tester builds, with no release and no certificate. The
# owned Karabiner runtime installs only under the stable certificate the CI
# signs with, so the steps field_run.json marks signed_app are left out there
# and run only with --installed (apps/ergoptia/docs/tooling/owned-karabiner-runtime.md).
#
# Each step records its exit status in steps.txt; a failed step never hides
# the others, and the summary names it. Ctrl-C or a TERM never loses the
# evidence: the collector still copies the results and logs that exist, then
# saves them (with --push, commits and pushes them), marked interrupted.
# ==============================================================================

set -uo pipefail

# Command substitution removes trailing LF bytes, even when they belong to a
# directory name. Capture a sentinel and remove only that final byte afterward.
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && printf '%s.' "${PWD}")"
REPO_ROOT="${REPO_ROOT%.}"
# The collector keeps going after a failed step, but never without the shared
# identifiers: a missing file stops it here.
set -e
# shellcheck source=../../apps/ergoptia/src/_shared/core/text/data/identifiers.sh
. "$REPO_ROOT/apps/ergoptia/src/_shared/core/text/data/identifiers.sh"
# shellcheck source=macos-field-shell-checks.sh
. "$REPO_ROOT/tools/dev/macos-field-shell-checks.sh"
# shellcheck source=field-report-git.sh
. "$REPO_ROOT/tools/dev/field-report-git.sh"
# shellcheck source=field-report-steps.sh
. "$REPO_ROOT/tools/dev/field-report-steps.sh"
# shellcheck source=macos-field-diagnostics.sh
. "$REPO_ROOT/tools/dev/macos-field-diagnostics.sh"
# A pending Xcode license blocks every /usr/bin shim (python3, swift, clang):
# it is accepted first, before any of them runs (field report 2026-11-15).
bash "$REPO_ROOT/tools/dev/macos-accept-xcode-license.sh" \
	|| { printf '[field-report] ERROR: the Xcode license blocks python3 and swift (reason above).\n' >&2; exit 1; }
set +e
# The folders and file names come from their shared declarations, never from
# a copy here (tools/dev/field-report-paths.py).
field_paths="$(python3 "${REPO_ROOT}/tools/dev/field-report-paths.py" "${REPO_ROOT}/apps/ergoptia/src/_shared")" \
	|| { printf '[field-report] ERROR: cannot resolve the driver folders.\n' >&2; exit 1; }
eval "${field_paths}"
# The application folder name, the last name of the default logs folder; the
# support root carries the same name. Exported for the steps' child shells.
APP_FOLDER="$(basename "${LOG_DEFAULT_DIR}")"
export APP_FOLDER
# shellcheck source=../lib/_generated/paths.env
. "${REPO_ROOT}/tools/lib/_generated/paths.env"
BUNDLED_HOTSTRINGS="${P_ERGOPTIA_HOTSTRINGS_CATALOGUE}"
FIELD_RUN_SPEC="apps/ergoptia/src/macos/diagnostics/data/field_run.json"
# How long the collector keeps waiting for done after the request's own
# deadline (the declared default, which covers every step at its bound): the
# app needs a moment to settle the last step, run the guard and write done.
FIELD_RUN_GRACE_SECONDS=120
# How many times a run a reload interrupted is requested again.
FIELD_RUN_RELOAD_RETRIES=2
# How long the developer app may take to publish its readiness, and then to
# accept the request it was sent. Right after a reboot the 12:02 run of
# 2026-10-28 saw the ready app hold its main thread 138 s (keystats ledger
# replay) before it took the request, past the former 60 s. The field run
# contract test shortens the budgets and the poll through the *_OVERRIDE
# variables, so a case that waits on purpose does not wait minutes. A new
# install asks for Accessibility first and the app's boot waits for it up to
# M.DEADLINE_SECONDS of onboarding/engine/accessibility_wait.lua (600 s): the readiness
# budget covers that wait and two minutes of boot.
FIELD_RUN_ACCESSIBILITY_WAIT_SECONDS="$(sed -n 's/^M\.DEADLINE_SECONDS = \([0-9][0-9]*\)$/\1/p' \
	"${REPO_ROOT}/apps/ergoptia/src/macos/onboarding/engine/accessibility_wait.lua")"
[ -n "${FIELD_RUN_ACCESSIBILITY_WAIT_SECONDS}" ] \
	|| { printf '[field-report] ERROR: onboarding/engine/accessibility_wait.lua declares no DEADLINE_SECONDS.\n' >&2; exit 1; }
FIELD_RUN_READY_SECONDS="${FIELD_RUN_READY_SECONDS_OVERRIDE:-$((FIELD_RUN_ACCESSIBILITY_WAIT_SECONDS + 120))}"
FIELD_RUN_ACCEPT_SECONDS="${FIELD_RUN_ACCEPT_SECONDS_OVERRIDE:-300}"
FIELD_RUN_POLL_SECONDS="${FIELD_RUN_POLL_SECONDS_OVERRIDE:-5}"

fail() { printf '[field-report] ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '[field-report] %s\n' "$*"; }

# Local by default; only the maintainer can push (field-report-git.sh, item 8).
push=false
installed=false
for argument in "$@"; do
	case "${argument}" in
		--push) push=true ;;
		--installed) installed=true ;;
		*) fail "Expected no argument, --push or --installed." ;;
	esac
done

[ "$(uname -s)" = "Darwin" ] || fail "This collector runs on macOS only."
cd "${REPO_ROOT}" || fail "Cannot enter the repository root."
git rev-parse --git-dir >/dev/null 2>&1 || fail "Not inside the Ergopti clone."

# From dev, main or any other branch (or a detached commit) the report goes to
# a field branch derived from it (tools/dev/field-report-git.sh), so a
# maintainer only has to run this script.
field_report_enter_branch mac

# ===========================================
# ======= 1/ Update from the base ===========
# ===========================================

field_report_update_from_base "${REPO_ROOT}/tools/dev/collect-macos-field-report.sh" "$@"
field_report_open_folder mac
# Every step prints its progress and heartbeat and is timed (field-report-steps.sh).
field_steps_begin "${REPO_ROOT}/tools/dev/collect-macos-field-report.sh" mac
# The crash report summaries keep the reports written from here on.
run_started_epoch="$(date +%s)"
# Set by the INT/TERM trap; the remaining evidence is still collected.
interrupted=false
finalized=false

# Runs one named step, captures its output into a file and records its status;
# it prints its progress, its heartbeat and its duration (field_step_run).
step() {
	local name="$1"; shift
	field_step_run "${name}" 0 "$@"
	return 0
}

# A step stopped at its bound. $1: name, $2: bound in seconds, then the command.
bstep() {
	local name="$1" bound="$2"; shift 2
	field_step_run "${name}" "${bound}" "$@"
	return 0
}

# A step that runs for minutes says what it does first; its heartbeat prints
# the elapsed time and the last line of its output (the input-source probe
# stayed silent for minutes and a tester could not tell it from a hang, field
# report 2026-11-15). $1: label printed, $2: step name, then the command.
loud_step() {
	local label="$1" name="$2"; shift 2
	log "${label}..."
	FIELD_STEP_BUDGET=600 field_step_run "${name}" 0 "$@"
	return 0
}

# Reads one value of the field run declaration.
spec_value() {
	plutil -extract "$1" raw -o - "${REPO_ROOT}/${FIELD_RUN_SPEC}"
}

# The field run's paths, resolved in the main shell: the interrupt trap copies
# the partial results from them, and run_field_run runs in a pipeline subshell.
request_id="mac-${stamp}"
run_folder=""
results_dir=""
if folder="$(spec_value folder)" && results_name="$(spec_value files.results)"; then
	run_folder="${REPO_ROOT}/${folder}"
	results_dir="${run_folder}/${results_name}/${request_id}"
fi

# Copies the results the app wrote so far, once; a later copy never replaces it.
copy_field_run_results() {
	[ -n "${results_dir}" ] && [ -d "${results_dir}" ] || return 1
	[ -e "${out}/field_run" ] && return 0
	cp -R "${results_dir}" "${out}/field_run"
}

# Copies one log into the report without the user's typed text.
scrub_log() {
	local source="$1" name
	name="$(basename "${source}")"
	if python3 "${REPO_ROOT}/tools/dev/field-log-scrub.py" "${source}" "${out}/${name}" \
		"${REPO_ROOT}/${BUNDLED_HOTSTRINGS}"; then
		printf '%-28s copied (scrubbed)\n' "${name}" >> "${steps}"
	else
		# Never fall back to the raw log: it would publish the typed text.
		rm -f "${out}/${name}"
		printf '%-28s scrub failed, not copied\n' "${name}" >> "${steps}"
	fi
}

# Copies the logs and saves them (commits and pushes with --push), once: from
# the normal end and from the INT/TERM trap, so an interrupted run still leaves
# its evidence.
finalize() {
	"${finalized}" && return 0
	finalized=true
	# No heartbeat, watchdog or sampler may outlive the collection.
	field_steps_stop_background
	# The clone's own field_run.json comes back before git touches the tree.
	restore_field_run_spec
	local start_day today d f subject
	# Resolved again: the app's first boot can write LogsDirPath during the run,
	# and the folders read at start then pointed at yesterday's logs (field
	# report 2026-11-05). Which one is said without the path, which names the home.
	field_paths="$(python3 "${REPO_ROOT}/tools/dev/field-report-paths.py" "${REPO_ROOT}/apps/ergoptia/src/_shared")" \
		&& eval "${field_paths}"
	if [ "${LOG_DIR}" = "${LOG_DEFAULT_DIR}" ]; then
		printf '%-28s default folder\n' "log_folder" >> "${steps}"
	else
		printf '%-28s LogsDirPath\n' "log_folder" >> "${steps}"
	fi
	local days=() day_logs=()
	# A run that crosses midnight spans two day logs: keep both, oldest first.
	start_day="${stamp%%_*}"
	today="$(date +%Y-%m-%d)"
	days=("${start_day}")
	[ "${today}" = "${start_day}" ] || days+=("${today}")
	if [ -d "${LOG_DIR}" ]; then
		# The branch is pushed to a public repository and the logs carry typed
		# text (hotstring expansions, AI prompts): only scrubbed copies leave
		# the Mac, and the digests below read those copies.
		for d in "${days[@]}"; do
			for f in "${LOG_DIR}/${LOG_UNIFIED_PREFIX}${d}${LOG_EXTENSION}" "${LOG_DIR}/${LOG_ERRORS_PREFIX}${d}${LOG_EXTENSION}"; do
				[ -f "${f}" ] && scrub_log "${f}"
			done
		done
		for d in "${days[@]}"; do
			f="${out}/${LOG_UNIFIED_PREFIX}${d}${LOG_EXTENSION}"
			[ -f "${f}" ] && day_logs+=("${f}")
		done
		if [ "${#day_logs[@]}" -gt 0 ]; then
			step digest_boot grep -hE "Boot complete|Boot CPU|Boot stage completed|held the main thread" "${day_logs[@]}"
			step digest_slow grep -hE "\[HotPath\]|Slow |Main-thread hold of" "${day_logs[@]}"
			step digest_errors grep -hE "\[(ERROR|WARNING)\]" "${day_logs[@]}"
			step digest_input grep -hE "key_event_health|karabiner.lease|guardian" "${day_logs[@]}"
			step digest_hotstrings grep -hiE "expand|hotstring|terminator|rescan|priority" "${day_logs[@]}"
		fi
	else
		printf '%-28s missing\n' "logs" >> "${steps}"
	fi
	# The launcher's own log and fatal report live in the default folder even
	# when LogsDirPath moves the others: looking for them in LOG_DIR skipped
	# them silently, so the reload lost on 2026-10-30 21:06 left no trace of
	# how the launcher saw its runtime end.
	for f in "${LOG_LAUNCHER}" "${LOG_FATAL_REPORT}"; do
		if [ -f "${LOG_DEFAULT_DIR}/${f}" ]; then
			scrub_log "${LOG_DEFAULT_DIR}/${f}"
		else
			printf '%-28s missing\n' "${f}" >> "${steps}"
		fi
	done
	# The last controlled reload's stage trail (diagnostics/adapters/reload_breadcrumb.lua):
	# stage names and monotonic times only, so it travels unscrubbed. Its last
	# line names the stage a lost reload stopped in; `boot` proves one followed.
	if [ -f "${RELOAD_BREADCRUMB}" ]; then
		cp "${RELOAD_BREADCRUMB}" "${out}/reload_breadcrumb.txt"
	else
		printf '%-28s missing\n' "reload_breadcrumb" >> "${steps}"
	fi
	# Which personal triggers share a bundled one, with both sides' flags and no
	# replacement text: the personal file itself never travels.
	step hotstring_collisions python3 "${REPO_ROOT}/tools/dev/hotstring-collisions.py" \
		"${PERSONAL_HOTSTRINGS}" "${REPO_ROOT}/${BUNDLED_HOTSTRINGS}"
	# One verdict per TODO « To confirm on the Mac » point, from the results and
	# steps.txt above; printed here so the terminal ends on what to tick.
	local summary_flags=()
	"${installed}" && summary_flags+=(--installed)
	step todo_summary python3 "${REPO_ROOT}/tools/dev/field-todo-summary.py" --report "${out}" \
		${summary_flags[@]+"${summary_flags[@]}"}
	if [ -f "${out}/todo_summary.txt" ]; then
		log "TODO « To confirm on the Mac », one verdict per point (todo_summary.md):"
		sed 's/^/[field-report]   /' "${out}/todo_summary.txt"
	fi
	# env.json and the timeline from the fact lines, the step timings, the field
	# run's results and the scrubbed day logs; the analysis reads both.
	field_report_facts mac
	# Last: it also reads the check verdicts the steps above wrote.
	field_report_analyse ${day_logs[@]+"${day_logs[@]}"}
	# After every step that reads the flat names: the synthesis goes to 0_main,
	# the rest to numbered subfolders (field-report-tidy.py). Nothing writes
	# ${steps} after this point.
	python3 "${REPO_ROOT}/tools/dev/field-report-tidy.py" "${out}" \
		&& log "Read first: ${out#"${REPO_ROOT}/"}/0_main/analysis.md (index in 0_main/README.md)." \
		|| log "WARNING: the report folder could not be sorted into subfolders; it stays flat."

	subject="docs(field): macOS field report ${stamp} on ${base}"
	"${interrupted}" && subject="${subject} (interrupted)"
	field_report_commit "${subject}"
}

# Ctrl-C or TERM: the field run's partial results and today's logs are still
# copied and saved (committed and pushed with --push). A second signal during
# that work is ignored.
on_interrupt() {
	trap '' INT TERM HUP
	interrupted=true
	field_steps_stop_background
	printf '\n'
	log "Interrupted: keeping the results and logs collected so far."
	printf '%-28s interrupted\n' "collector" >> "${steps}"
	copy_field_run_results || true
	finalize
	exit 130
}
trap on_interrupt INT TERM HUP

# Says at once, in the terminal, when one phase saw two Ergopti drivers: a
# release beside a developer app spoils every key check of the run.
# $1: the instance step's name.
warn_multiple_drivers() {
	local launchers engines
	# One driver is one launcher and its engine; two of either is two drivers.
	launchers="$(grep -cE "^fact	instance	.*	role=driver	" "${out}/$1.txt" 2>/dev/null)"
	engines="$(grep -cE "^fact	instance	.*	role=engine	" "${out}/$1.txt" 2>/dev/null)"
	[ "${launchers:-0}" -gt 1 ] || [ "${engines:-0}" -gt 1 ] || return 0
	log "⚠️  Two Ergopti drivers are running at once (see $1.txt): quit the one you are not testing."
	grep -E "^fact	instance	.*	role=(driver|engine)	" "${out}/$1.txt" \
		| sed -n 's/.*	name=\([^	]*\)	pid=\([0-9]*\).*	origin=\([a-z_]*\)	path=\([^	]*\).*/[field-report]    \1 pid \2 (\3): \4/p'
}

# ===========================================
# ======= 2/ System and toolchain ===========
# ===========================================

step versions sh -c 'git rev-parse --short HEAD; sw_vers; uname -m; sysctl -n hw.ncpu hw.memsize'
# Go builds the developer app's own Ollama (stage-macos-dev-ollama-catalogue.py).
step toolchain sh -c 'xcode-select -p; swift --version; swift build --version; which -a swift; go version || echo "no go on PATH"'
step karabiner sh -c '"/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli" --version'
# The app's field check only sees codesign's exit code; keep both tools' own
# reasons so a failed signature check names its cause.
step karabiner_signature sh -c 'codesign --verify --deep --strict --verbose=4 /Applications/Karabiner-Elements.app; echo "codesign exit=$?"; spctl -a -vv /Applications/Karabiner-Elements.app; echo "spctl exit=$?"'
step memory sh -c 'memory_pressure | tail -1; vm_stat | head -5'
# Only a Mac compiles AppleScript, so a .applescript edited elsewhere leaves
# its .scpt stale (the Encryptor comment of the keystats rename). The rebuilt
# files are committed on the field branch, apart from the report, so the push
# carries them and the next run starts from a clean tree; cherry-pick that
# commit to the base. A local run leaves them in the tree and says so.
step scpt_recompile python3 "${REPO_ROOT}/tools/dev/recompile-applescripts.py" "${REPO_ROOT}"
if [ "${push}" != true ] && ! git -C "${REPO_ROOT}" diff --quiet -- '*.scpt'; then
	log "Recompiled AppleScript left uncommitted in the tree (a local run commits nothing)."
elif ! git -C "${REPO_ROOT}" diff --quiet -- '*.scpt'; then
	(cd "${REPO_ROOT}" && git add -u -- '*.scpt' \
		&& git commit -q -m "chore(macos): recompile the AppleScript sources the field run found stale" -- '*.scpt') \
		&& log "Recompiled AppleScript committed on ${branch}; cherry-pick that commit to ${base}." \
		|| log "WARNING: the recompiled AppleScript could not be committed; see ${out}/scpt_recompile.txt."
fi
# The process names of _shared/ai/data/local_servers.json (discovery) too,
# so a report shows which local API server runs
step processes sh -c 'pgrep -ilf "$1|$2|ErgoptiPlus|Hammerspoon|karabiner|ollama|omlx|llama-server|local-ai|LM Studio|llmster|Jan" || true' \
	sh "${ERGOPTI_APP_NAME}" "${ERGOPTI_APP_ENGINE_EXECUTABLE}"
step launchd sh -c 'launchctl list | grep -iE "ergopti|pqrs" || true'
# Unfiltered: a server renamed by setproctitle (oMLX's Python shows as
# "Python" to lsof) or listening on a port set by the user must still appear.
# It holds only process names, pids and loopback ports.
step listeners sh -c 'lsof -nP -iTCP -sTCP:LISTEN || true'
step input_sources sh -c 'defaults read com.apple.HIToolbox AppleEnabledInputSources; defaults read com.apple.HIToolbox AppleSelectedInputSources'
step user_layouts sh -c 'ls -la "${HOME}/Library/Keyboard Layouts" 2>&1'
# The Trackpad and Dock gesture keys the gesture conflict read uses
# (gestures/engine/conflicts.lua), read only: a slot macOS still takes after
# "Restore recommended" reads against them. The Dock domain also lists the
# user's applications, so only its gesture switches are read.
step trackpad_gestures sh -c '
	for domain in com.apple.AppleMultitouchTrackpad com.apple.driver.AppleBluetoothMultitouch.trackpad; do
		echo "== $domain"; defaults read "$domain" 2>&1
	done
	echo "== -currentHost -globalDomain (gesture keys)"
	defaults -currentHost read -globalDomain 2>&1 | grep -iE "trackpad|gesture" || echo "no gesture key"
	echo "== com.apple.dock (gesture switches)"
	for key in showMissionControlGestureEnabled showAppExposeGestureEnabled showDesktopGestureEnabled showLaunchpadGestureEnabled; do
		printf "%s: " "$key"; defaults read com.apple.dock "$key" 2>&1
	done'
# The day's sleeps and wakes: a key stuck across a sleep or a lease lost at
# wake reads against them.
step power sh -c 'uptime; pmset -g batt | head -2; pmset -g log | grep -E " (Sleep|Wake|DarkWake) " | grep "$(date +%Y-%m-%d)" | tail -40'
# Whether a proxy or a PAC file is set, never its address.
step proxy sh -c 'scutil --proxy | sed -nE "s/^ *([A-Za-z]+Enable) : ([0-9]+)$/\1: \2/p; s/^ *([A-Za-z]*(Proxy|URLString)) : .+$/\1: set/p"; for v in HTTP_PROXY HTTPS_PROXY NO_PROXY http_proxy https_proxy; do eval "x=\${$v:-}"; [ -n "$x" ] && echo "$v: set" || echo "$v: unset"; done'
# Crash reports of the day of the processes Ergopti runs or drives: named, not copied.
step crash_reports sh -c 'names="$(find "${HOME}/Library/Logs/DiagnosticReports" /Library/Logs/DiagnosticReports -maxdepth 2 -type f -mtime -1 2>/dev/null | sed "s#.*/##" | grep -iE "^($1|$2|ErgoptiPlus|Hammerspoon|karabiner|ollama|omlx|python|uv)[-_. ]")"; [ -n "$names" ] && printf "%s\n" "$names" || echo "no crash report today"' \
	sh "${ERGOPTI_APP_NAME}" "${ERGOPTI_APP_ENGINE_EXECUTABLE}"
step launch_agents sh -c 'ls "${HOME}/Library/LaunchAgents" /Library/LaunchAgents /Library/LaunchDaemons 2>/dev/null | grep -iE "ergopti|pqrs|karabiner|ollama|hammerspoon" || echo "none"'
step disk sh -c 'df -h / "${TMPDIR:-/tmp}" | sed "s#${HOME}#~#g"'
# One user folder name (maintainer decision of 2026-12-14): every user-level
# folder named after the app, in any case or with "Plus", so a split between
# Ergopti and an older name left by the migration shows here.
step user_folders sh -c '
	for base in "${HOME}/Library/Application Support" "${HOME}/Library/Logs" "${HOME}/Library/Caches" "${HOME}/.config"; do
		find "$base" -maxdepth 1 -iname "ergopti*" 2>/dev/null | sed "s#${HOME}#~#"
	done
'
# Ergopti's own Karabiner runtime (ADR 011) without the app: both launchd jobs,
# the installed files, the DriverKit approval, the verified download and the
# signing authority of the installed app (the install needs a certificate).
step owned_runtime sh -c '
	for label in "$1" "$2"; do launchctl print "system/$label" >/dev/null 2>&1; echo "$label: launchctl print exit=$?"; done
	for path in "/Library/Application Support/Ergoptia/Runtime" "/Library/LaunchDaemons/$1.plist" "/Library/LaunchDaemons/$2.plist"; do
		[ -e "$path" ] && echo "present: $path" || echo "absent: $path"
	done
	systemextensionsctl list 2>&1 | grep -i "Karabiner-DriverKit-VirtualHIDDevice" || echo "no pqrs driver extension listed"
	ls "${HOME}/Library/Application Support/${APP_FOLDER}/RemapRuntime"/*/receipt 2>/dev/null | sed "s#${HOME}#~#" || echo "no verified runtime download"
	codesign -dv --verbose=2 "/Applications/$3" 2>&1 | grep -E "^(Authority|TeamIdentifier|Signature)=" || echo "no installed $3"
	# The Console is the launcher'"'"'s child (never disclaimed), so macOS files its
	# Input Monitoring under the app: its parent must be the launcher.
	console="$(pgrep -f "Ergoptia-Remap-Console.app/Contents/MacOS/" | head -1)"
	if [ -n "$console" ]; then
		parent="$(ps -o ppid= -p "$console" | tr -d " ")"
		echo "console parent: $(ps -o comm= -p "$parent" | sed "s#.*/##")"
	else
		echo "console parent: no owned Console running"
	fi
' sh "${ERGOPTI_SERVICE_LABEL_MACOS_CORE}" "${ERGOPTI_SERVICE_LABEL_MACOS_VIRTUAL_HID}" "${ERGOPTI_APP_BUNDLE}"
# Every file a first install left in the owned runtime's parent folder (the
# stage, the journal, a partial Runtime), with owners, modes and ACLs: a failed
# install of 2026-11-08 left a Runtime folder that blocked the next one, and
# only a person typing ls could see it. It is listed again after the run.
OWNED_RUNTIME_FILES='p="/Library/Application Support/Ergoptia"; if [ -e "$p" ]; then ls -laeR "$p" 2>&1 | head -n 400; else echo "absent: $p"; fi'
step owned_runtime_files sh -c "${OWNED_RUNTIME_FILES}"
# The install journal says which service step an install stopped at (the helper
# exits 75, install_cleanup_pending, and the field run names no step): it is
# root-only (mode 600) and the run's reset removes it, so it is copied here
# before the run and again after it (field report 2026-11-15).
OWNED_RUNTIME_JOURNAL='j="/Library/Application Support/Ergoptia/.runtime-install-journal"; if sudo /bin/test -e "$j"; then sudo /bin/cat "$j"; echo; sudo /bin/ls -le "$j"; else echo "absent: $j"; fi'
FIELD_STEP_HINT="type your administrator password if sudo asks (the journal is root-only)"
step owned_runtime_journal sh -c "${OWNED_RUNTIME_JOURNAL}"
FIELD_STEP_HINT=""
# Every Ergopti launcher, embedded Hammerspoon and owned runtime helper now,
# before the run, every FIELD_SAMPLER_SECONDS during it and after it: a second
# driver (release and developer app) or a restart is on record (2026-11-15).
bstep instances_start 30 field_mac_instances start
warn_multiple_drivers instances_start
bstep remappers 60 field_mac_remappers "${REPO_ROOT}"
bstep permissions 30 field_mac_permissions
bstep input_devices 30 field_mac_input_devices "${REPO_ROOT}"
bstep environment 60 field_mac_environment
bstep services 30 field_mac_services
bstep app_folders 60 field_mac_app_folders

# ===========================================
# ======= 3/ Field run in the app ===========
# ===========================================

# Prints the pid a readiness file names when that process is alive.
ready_pid() {
	local pid
	[ -f "${ready_file}" ] || return 1
	pid="$(plutil -extract pid raw -o - "${ready_file}" 2>/dev/null)" || return 1
	case "${pid}" in ''|*[!0-9]*) return 1 ;; esac
	kill -0 "${pid}" 2>/dev/null || return 1
	printf '%s\n' "${pid}"
}

# Maps a step verdict to the mark the maintainer scans the output for; the
# verdict word stays after it so the logs remain searchable.
verdict_mark() {
	case "$1" in
		pass) printf '✅' ;;
		fail) printf '❌' ;;
		skip) printf '⏭️' ;;
		needs_typing) printf '⌨️' ;;
		*) printf '⚠️' ;;
	esac
}

# Prints each step result once, as it appears, and counts the passes and fails.
report_new_results() {
	local file name verdict
	for file in "${results_dir}"/[0-9][0-9]_*.json; do
		[ -f "${file}" ] || continue
		name="$(basename "${file}" .json)"
		case " ${seen_results} " in *" ${name} "*) continue ;; esac
		seen_results="${seen_results} ${name}"
		verdict="$(plutil -extract verdict raw -o - "${file}" 2>/dev/null || printf 'unreadable')"
		case "${verdict}" in
			pass) passed_results=$((passed_results + 1)) ;;
			fail) failed_results=$((failed_results + 1)) ;;
			*) other_results=$((other_results + 1)) ;;
		esac
		log "  $(verdict_mark "${verdict}") field run ${name}: ${verdict}"
	done
}

# Waits until the app accepts the request, across a reload or a restart of the
# developer app: a readiness that goes away gets the readiness budget again, a
# new readiness the acceptance budget again, both within their sum since the
# request. A request the app consumed is its run: the caller waits for done. A
# request still unconsumed at the end is withdrawn, so no run starts after the
# collector gave up (and loses its results).
# Returns 0 once accepted, consumed, refused or done; 1 when it gave up.
wait_for_acceptance() {
	local now current app_pid="${pid}" waited_from="${sent_at}" budget taken_at=""
	while [ ! -f "${results_dir}/${accepted_name}" ]; do
		[ -f "${run_folder}/${refused_name}" ] && return 0
		[ -f "${results_dir}/${done_name}" ] && return 0
		now="$(date +%s)"
		# An app that took the request accepts it at once; one that took it and
		# never accepts it is not running the field run.
		if [ ! -f "${run_folder}/${request_name}" ]; then
			taken_at="${taken_at:-${now}}"
			if [ $((now - taken_at)) -ge "${FIELD_RUN_ACCEPT_SECONDS}" ]; then
				log "The request was taken but not accepted within ${FIELD_RUN_ACCEPT_SECONDS} s; no developer app is running the field run."
				return 1
			fi
			sleep "${FIELD_RUN_POLL_SECONDS}"
			continue
		fi
		if current="$(ready_pid)"; then
			if [ "${current}" != "${app_pid}" ]; then
				log "The developer app published its readiness again (pid ${current}); waiting for it to accept the request."
				app_pid="${current}"
				waited_from="${now}"
			fi
		elif [ -n "${app_pid}" ]; then
			log "The developer app (pid ${app_pid}) is reloading or gone; waiting for its readiness again."
			app_pid=""
			waited_from="${now}"
		fi
		budget="${FIELD_RUN_ACCEPT_SECONDS}"
		[ -n "${app_pid}" ] || budget="${FIELD_RUN_READY_SECONDS}"
		if [ $((now - waited_from)) -ge "${budget}" ] \
			|| [ $((now - sent_at)) -ge $((FIELD_RUN_READY_SECONDS + FIELD_RUN_ACCEPT_SECONDS)) ]; then
			if rm "${run_folder}/${request_name}" 2>/dev/null; then
				log "The app did not accept the request within $((now - sent_at)) s; request withdrawn so no run starts without the collector."
				return 1
			fi
			# The app took it between the check and the withdrawal: wait for its
			# acceptance like any taken request.
			continue
		fi
		sleep "${FIELD_RUN_POLL_SECONDS}"
	done
	return 0
}

# The guided step this terminal last announced: each prompt is printed once.
guided_announced=""

# Waits one poll. While a guided step's prompt is published, prints it once
# and, on a terminal, takes the person's answer during that poll and writes
# the answer file the step reads (y pass, n fail, s skip; an observed step
# takes s only, since it sees the gesture by itself).
guided_poll() {
	local prompt="${run_folder}/${guided_prompt_name}" prompt_step mode gesture seconds key answer=""
	if [ -f "${prompt}" ] && prompt_step="$(plutil -extract step raw -o - "${prompt}" 2>/dev/null)"; then
		case "${prompt_step}" in ''|*[!a-z0-9_]*) sleep "${FIELD_RUN_POLL_SECONDS}"; return 0 ;; esac
		mode="$(plutil -extract mode raw -o - "${prompt}" 2>/dev/null)"
		if [ "${prompt_step}" != "${guided_announced}" ]; then
			guided_announced="${prompt_step}"
			gesture="$(plutil -extract gesture raw -o - "${prompt}" 2>/dev/null)"
			seconds="$(plutil -extract seconds raw -o - "${prompt}" 2>/dev/null)"
			printf '\a'
			log "  👉 GUIDED ${prompt_step} (up to ${seconds} s): ${gesture}"
			if [ "${mode}" = attest ]; then
				log "     Then type y (it worked), n (it did not) or s (skip), and Enter."
			else
				log "     The run sees it by itself; type s and Enter to skip it."
			fi
		fi
		if [ -t 0 ]; then
			if read -r -t "${FIELD_RUN_POLL_SECONDS}" key; then
				case "${key}" in
					y|Y) [ "${mode}" = attest ] && answer=pass ;;
					n|N) [ "${mode}" = attest ] && answer=fail ;;
					s|S) answer=skip ;;
				esac
				if [ -z "${answer}" ]; then
					log "     Not an answer for ${prompt_step}: type $([ "${mode}" = attest ] && printf 'y, n or s' || printf 's')."
				else
					printf '{"step":"%s","answer":"%s"}\n' "${prompt_step}" "${answer}" \
						> "${run_folder}/.${guided_answer_name}.tmp" \
						&& mv -f "${run_folder}/.${guided_answer_name}.tmp" "${run_folder}/${guided_answer_name}" \
						&& log "     Recorded ${answer} for ${prompt_step}."
				fi
			fi
			return 0
		fi
	fi
	sleep "${FIELD_RUN_POLL_SECONDS}"
}

# The signed dev prerelease runs its own bundled Lua but reads field_run.json
# from this clone: a clone newer than the prerelease declared a step kind the
# prerelease's field_run.lua refused ("step guided_window_topology has an
# unknown kind", field report 2026-11-15) and no step ran. The declaration of
# the prerelease's own tag replaces the clone's for the run, and the clone's
# copy is put back when the collector exits.
FIELD_RUN_SPEC_BACKUP=""
restore_field_run_spec() {
	[ -n "${FIELD_RUN_SPEC_BACKUP}" ] && [ -f "${FIELD_RUN_SPEC_BACKUP}" ] || return 0
	mv -f "${FIELD_RUN_SPEC_BACKUP}" "${REPO_ROOT}/${FIELD_RUN_SPEC}" && FIELD_RUN_SPEC_BACKUP=""
}
trap restore_field_run_spec EXIT
align_field_run_spec_with_prerelease() {
	local remote tag spec_path="${REPO_ROOT}/${FIELD_RUN_SPEC}" tagged
	# Outside the report folder: only that folder is committed.
	tagged="$(mktemp "${TMPDIR:-/tmp}/ergopti-field-run-tagged.XXXXXX")" || return 0
	remote="$(git -C "${REPO_ROOT}" remote get-url origin 2>/dev/null)" || return 0
	tag="$(git ls-remote --tags --refs "${remote}" 'v*-dev.*' 2>/dev/null \
		| sed -n 's|.*refs/tags/\(v[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*-dev\.[0-9][0-9]*\)$|\1|p' \
		| awk '{ t = $0; sub(/^v/, "", t); split(t, a, /[.-]/); print a[1], a[2], a[3], a[5], $0 }' \
		| sort -n -k1,1 -k2,2 -k3,3 -k4,4 | tail -n 1 | cut -d' ' -f5)"
	[ -n "${tag}" ] || { log "WARNING: no dev prerelease tag found; the clone's field_run.json is used as is."; return 0; }
	if ! git -C "${REPO_ROOT}" rev-parse -q --verify "refs/tags/${tag}" >/dev/null; then
		git -C "${REPO_ROOT}" fetch -q --depth 1 origin tag "${tag}" 2>/dev/null \
			|| { log "WARNING: tag ${tag} could not be fetched; the clone's field_run.json is used as is."; return 0; }
	fi
	git -C "${REPO_ROOT}" show "${tag}:${FIELD_RUN_SPEC}" > "${tagged}" 2>/dev/null \
		|| { rm -f "${tagged}"; log "WARNING: ${tag} has no ${FIELD_RUN_SPEC}; the clone's copy is used as is."; return 0; }
	if cmp -s "${tagged}" "${spec_path}"; then rm -f "${tagged}"; return 0; fi
	FIELD_RUN_SPEC_BACKUP="${TMPDIR:-/tmp}/ergopti-field-run-clone.$$.json"
	cp -f "${spec_path}" "${FIELD_RUN_SPEC_BACKUP}" && mv -f "${tagged}" "${spec_path}" \
		|| { FIELD_RUN_SPEC_BACKUP=""; log "WARNING: the field run declaration could not be aligned with ${tag}."; return 0; }
	log "The clone is newer than the prerelease ${tag}: the run uses ${tag}'s field_run.json (the clone's copy comes back at the end)."
}

# Opens the developer app, sends the request, waits for done and copies it.
run_field_run() {
	local request_name accepted_name done_name refused_name deadline_seconds guided_prompt_name guided_answer_name
	[ -n "${run_folder}" ] || { log "Cannot read ${FIELD_RUN_SPEC}."; return 1; }
	guided_prompt_name="$(spec_value guided.prompt)"
	guided_answer_name="$(spec_value guided.answer)"
	ready_file="${run_folder}/$(spec_value files.ready)"
	request_name="$(spec_value files.request)"
	refused_name="$(spec_value files.refused)"
	accepted_name="$(spec_value files.accepted)"
	done_name="$(spec_value files.done)"
	deadline_seconds="$(spec_value deadline_seconds.default)"
	seen_results=""
	passed_results=0
	failed_results=0
	other_results=0
	local started_at now pid
	started_at="$(date +%s)"

	# A developer app built from the current launcher is reused when it is ready.
	# A launcher, native helper or build recipe newer than the built binary means
	# the running app is stale: the runner stops it (and any installed
	# ErgoptiPlus or kept-alive guardian) and rebuilds, even when it answers. A
	# Lua-only change needs no rebuild: the developer app reloads it.
	local app_binary="${REPO_ROOT}/build/macos/${ERGOPTI_APP_BUNDLE}/Contents/MacOS/${ERGOPTI_APP_NAME}"
	local stale=""
	if [ "${installed}" = true ]; then
		rm -f "${ready_file}" || { log "Cannot remove the previous readiness."; return 1; }
		# An earlier install that stopped before its services blocks the next one
		# (field report 2026-11-09): its leftovers go first, finished installs stay.
		bash "${REPO_ROOT}/tools/dev/reset-macos-owned-runtime.sh" \
			|| { log "The leftovers of an unfinished owned runtime install could not be removed (reason above)."; return 1; }
		# Before the app opens: its watcher reads the declaration at start.
		align_field_run_spec_with_prerelease
		bash "${REPO_ROOT}/tools/dev/install-macos-dev-prerelease.sh" \
			|| { log "The signed dev prerelease could not be installed and opened (reason above)."; return 1; }
		# Read again from the declaration the prerelease runs with: the clone's
		# newer default deadline (21310 s) passed the prerelease's max (10300 s)
		# and the app refused the request as bad_deadline (field report 2026-11-15).
		guided_prompt_name="$(spec_value guided.prompt 2>/dev/null || true)"
		guided_answer_name="$(spec_value guided.answer 2>/dev/null || true)"
		ready_file="${run_folder}/$(spec_value files.ready)"
		request_name="$(spec_value files.request)"
		refused_name="$(spec_value files.refused)"
		accepted_name="$(spec_value files.accepted)"
		done_name="$(spec_value files.done)"
		deadline_seconds="$(spec_value deadline_seconds.default)"
		log "Three steps may need you: if System Settings opens Accessibility, switch on the entry Ergopti's dialog"
		log "names (never add one with +); type your password if macOS asks for it (Ergopti installs its own"
		log "Karabiner runtime); and if System Settings opens Login Items & Extensions, switch on the Karabiner driver."
		log "Nothing else needs a click; the run waits for all three."
	elif [ ! -x "${app_binary}" ]; then
		stale="no developer app is built"
	else
		stale="$(find "${REPO_ROOT}/apps/ergoptia/src/macos/launcher" "${REPO_ROOT}/tools/build" \
			-type f -newer "${app_binary}" -print -quit 2>/dev/null)"
	fi
	# A readiness left by an app the runner is about to stop would send the
	# request to that app: only the readiness of the app opened here counts.
	if [ "${installed}" = true ]; then
		: # Opened above with its field-run root; its readiness is the one to wait for.
	elif [ -n "${stale}" ] || ! ready_pid >/dev/null; then
		rm -f "${ready_file}" || { log "Cannot remove the previous readiness."; return 1; }
	fi
	if [ "${installed}" = true ]; then
		:
	elif [ -n "${stale}" ]; then
		log "Building and opening the developer app (${stale#"${REPO_ROOT}/"} is newer than the build; a few minutes)..."
		bash "${REPO_ROOT}/tools/dev/run-macos-dev-app.sh" || { log "The developer app could not be built."; return 1; }
	elif ! ready_pid >/dev/null; then
		log "Opening the developer app..."
		bash "${REPO_ROOT}/tools/dev/run-macos-dev-app.sh" --open-only \
			|| { log "The developer app could not be opened."; return 1; }
	else
		log "Reusing the running developer app: it was built from the current launcher."
		# The runner stages the managed Ollama only when it opens the app. The
		# installer reads the catalogue at each install, so staging it here gives
		# the ollama_runtime step the build of this clone's current sources.
		python3 "${REPO_ROOT}/tools/dev/stage-macos-dev-ollama-catalogue.py" \
			|| log "WARNING: the managed Ollama was not built from this clone's pinned sources (reason above); the ollama_runtime step will fail."
	fi

	# The readiness budget counts from the app's opening, not from before the
	# install: the download and the administrator password once used all 240 s
	# while the new app became ready 2 s after it opened (field report 2026-11-05).
	started_at="$(date +%s)"
	# A reload (from the menu, or one the run triggers) closes the run as
	# interrupted before any step result; the run is requested again, up to
	# FIELD_RUN_RELOAD_RETRIES times, so one reload does not cost the report.
	local attempt=1 cause
	while :; do
		run_field_attempt
		case $? in
			0) return 0 ;;
			2) ;;
			*) return 1 ;;
		esac
		cause="$(plutil -extract cause.kind raw -o - "${results_dir}/${done_name}" 2>/dev/null || true)"
		if [ "${cause}" != reload ] || [ "${attempt}" -gt "${FIELD_RUN_RELOAD_RETRIES}" ]; then
			log "The field run was cut short in the app (see its log); the results so far are kept."
			return 1
		fi
		# The attempt's copy moves aside so the next attempt's results are the report's
		mv "${out}/field_run" "${out}/field_run_attempt_${attempt}" 2>/dev/null || true
		attempt=$((attempt + 1))
		started_at="$(date +%s)"
		request_id="mac-${stamp}-r${attempt}"
		results_dir="${run_folder}/$(spec_value files.results)/${request_id}"
		seen_results="" passed_results=0 failed_results=0 other_results=0
		log "Ergopti reloaded during the run; requesting the field run again (attempt ${attempt})."
	done
}

# One request of the field run: readiness, request, acceptance, done.
# Returns 0 when done, 2 when the app closed it as interrupted, 1 otherwise.
run_field_attempt() {
	local now pid ready_note
	log "Waiting for the developer app to publish its readiness..."
	ready_note="$(date +%s)"
	while ! pid="$(ready_pid)"; do
		now="$(date +%s)"
		if [ $((now - started_at)) -ge "${FIELD_RUN_READY_SECONDS}" ]; then
			log "No ready developer app after ${FIELD_RUN_READY_SECONDS} s. If an installed ${ERGOPTI_APP_NAME} is running, quit it and run this again."
			return 1
		fi
		# A first boot waits for Accessibility: the wait says so, at the heartbeat.
		if [ $((now - ready_note)) -ge "${FIELD_HEARTBEAT_SECONDS}" ]; then
			ready_note="${now}"
			log "  ... waiting for the app's readiness ($((now - started_at)) s of at most ${FIELD_RUN_READY_SECONDS} s)."
			log "  ... waiting for you: if System Settings shows Accessibility, switch on the entry Ergopti's dialog names."
		fi
		sleep "${FIELD_RUN_POLL_SECONDS}"
	done
	# The developer app is signed ad hoc: the owned runtime refuses to install
	# under it, so the steps that need the signed app are left to --installed.
	local steps_json='["all"]'
	if [ "${installed}" != true ]; then
		steps_json="$(python3 -c 'import json, sys
steps = json.load(open(sys.argv[1]))["steps"]
print(json.dumps([s["id"] for s in steps if not s.get("signed_app")]))' "${REPO_ROOT}/${FIELD_RUN_SPEC}")" \
			|| { log "Cannot read the steps of ${FIELD_RUN_SPEC}."; return 1; }
		log "Developer app of this branch: the Karabiner runtime install steps are left out; --installed runs them on the signed dev prerelease."
	fi
	# One report does everything (decided by the coordinator on 2026-11-11, to
	# review by the maintainer): the guided steps always run, with no mode that
	# leaves them out.
	log "Stay at the Mac: the guided steps print a gesture here (👉 GUIDED), each waits for it, and the attested"
	log "ones take y, n or s then Enter. Nothing done in time is recorded needs_person, never a pass."
	local requested_total
	requested_total="$(python3 -c 'import json, sys
requested = json.loads(sys.argv[2])
steps = json.load(open(sys.argv[1]))["steps"]
print(len(steps) if requested == ["all"] else len(requested))' "${REPO_ROOT}/${FIELD_RUN_SPEC}" "${steps_json}" 2>/dev/null || echo "?")"
	log "Developer app ready (pid ${pid}); requesting the field run (${requested_total} steps) within ${deadline_seconds} s."
	log "The run is working now: do not reload or quit Ergopti; each step prints its verdict here."

	rm -f "${run_folder}/${refused_name}"
	printf '{"schema":1,"request_id":"%s","steps":%s,"deadline_seconds":%s}\n' \
		"${request_id}" "${steps_json}" "${deadline_seconds}" > "${run_folder}/.${request_name}.tmp" \
		|| { log "Cannot write the field run request."; return 1; }
	mv -f "${run_folder}/.${request_name}.tmp" "${run_folder}/${request_name}" \
		|| { log "Cannot publish the field run request."; return 1; }
	local sent_at last_note gone_since="" seen_count last_count=0 last_change
	sent_at="$(date +%s)"
	last_note="${sent_at}"
	last_change="${sent_at}"
	wait_for_acceptance || return 1

	while [ ! -f "${results_dir}/${done_name}" ]; do
		if [ -f "${run_folder}/${refused_name}" ]; then
			log "The app refused the request: $(cat "${run_folder}/${refused_name}")"
			cp "${run_folder}/${refused_name}" "${out}/field_run_refused.json"
			return 1
		fi
		now="$(date +%s)"
		if [ $((now - sent_at)) -ge $((deadline_seconds + FIELD_RUN_GRACE_SECONDS)) ]; then
			log "No done marker $((deadline_seconds + FIELD_RUN_GRACE_SECONDS)) s after the request; keeping the partial results."
			report_new_results
			copy_field_run_results
			return 1
		fi
		# An app that is gone writes no done: wait for it to come back (a reload)
		# for as long as a first readiness, then keep the partial results.
		if ready_pid >/dev/null; then
			gone_since=""
		else
			gone_since="${gone_since:-${now}}"
			if [ $((now - gone_since)) -ge "${FIELD_RUN_READY_SECONDS}" ]; then
				log "The developer app has been gone for ${FIELD_RUN_READY_SECONDS} s; keeping the partial results."
				report_new_results
				copy_field_run_results
				return 1
			fi
		fi
		report_new_results
		# A download or an install can stay silent for minutes: a heartbeat says
		# how far the run is, how long the current step has run and, on the
		# signed app, which prompt may be waiting for the person.
		seen_count="$(printf '%s\n' ${seen_results} | grep -c .)"
		if [ "${seen_count}" != "${last_count}" ]; then
			last_count="${seen_count}"
			last_change="${now}"
		fi
		if [ $((now - last_note)) -ge "${FIELD_HEARTBEAT_SECONDS}" ]; then
			last_note="${now}"
			if [ ! -f "${run_folder}/${guided_prompt_name}" ]; then
				log "  ... field run still running: ${seen_count} of ${requested_total} step results, $((now - sent_at)) s since the request, the current step for $((now - last_change)) s."
				[ "${installed}" != true ] \
					|| log "  ... waiting for you if macOS asks: your administrator password, or the Karabiner driver switch in System Settings > Login Items & Extensions."
			fi
		fi
		guided_poll
	done
	report_new_results
	copy_field_run_results || { log "Cannot copy the field run results."; return 1; }
	log "Field run done: $(cat "${results_dir}/${done_name}")"
	log "Field run summary: ✅ ${passed_results} pass, ❌ ${failed_results} fail, ${other_results} other."
	# A run a reload cut short is closed by the app with interrupted=true
	if [ "$(plutil -extract interrupted raw -o - "${results_dir}/${done_name}" 2>/dev/null)" = "true" ]; then
		return 2
	fi
	return 0
}

bstep instances_before_run 30 field_mac_instances before_run
warn_multiple_drivers instances_before_run
field_sampler_start field_mac_instances
field_run_started="$(date +%s)"
log "▶ field run: the app runs its steps now; each verdict prints here, with a heartbeat every ${FIELD_HEARTBEAT_SECONDS} s."
run_field_run 2>&1 | tee "${out}/field_run.txt"
field_run_status=${PIPESTATUS[0]}
field_sampler_stop
field_phase_done field_run "${field_run_started}" "${field_run_status}" \
	"$(( $(spec_value deadline_seconds.default 2>/dev/null || echo 0) + FIELD_RUN_GRACE_SECONDS ))"
bstep instances_end 30 field_mac_instances end
warn_multiple_drivers instances_end
# The CPU each driver process spends while nothing is typed, with a sample of
# the embedded Hammerspoon when it is over the idle budget: the 2026-11-15 run
# spent 785 ms of idle CPU that no timer explained.
FIELD_STEP_HINT="keep your hands off the keyboard and mouse for ${FIELD_IDLE_SECONDS} s (idle CPU)"
bstep idle_cpu $((FIELD_IDLE_SECONDS + 40)) field_mac_idle_cpu "${REPO_ROOT}"
FIELD_STEP_HINT=""
bstep unified_log 180 field_mac_unified_log "${run_started_epoch}"
# After the run, on the app it installed: the managed Ollama guardian refuses a
# launcher whose strict signature fails
# (OwnedSuspendedImageGuardian); a file written into the bundle breaks it.
step app_signature sh -c 'app="/Applications/$1"; verdict=$(codesign --verify --deep --strict "$app" 2>&1); status=$?; printf "%s\n" "$verdict" | sed "s#$HOME#~#g"; echo "codesign exit=$status"; n=$(find "$app/Contents" -name __pycache__ 2>/dev/null | wc -l | tr -d " "); echo "pycache_folders=$n"' sh "${ERGOPTI_APP_BUNDLE}"
step owned_runtime_files_after sh -c "${OWNED_RUNTIME_FILES}"
FIELD_STEP_HINT="type your administrator password if sudo asks (the journal is root-only)"
step owned_runtime_journal_after sh -c "${OWNED_RUNTIME_JOURNAL}"
FIELD_STEP_HINT=""
# What no command can do on its own, said once instead of faked.
cat > "${out}/not_automated.txt" <<'NOTE'
typing through the owned runtime: refused. Karabiner captures the keyboards at the HID level, below the event system;
  synthetic key events (CGEvent) never reach it, and macOS offers no HID injection without a signed driver. The
  field run's tap-hold, chord and hotstring checks prove the rules and the Quartz path; typing on the internal keyboard
  stays a person's check.
sleep and wake: refused. Waking the Mac on its own needs a pmset power schedule, a system setting this collector never
  writes, and a sleeping Mac cannot run the collector.
driver approval and administrator password: a person's steps. macOS forbids clicking them for the user; the run waits.
reload: automated (the field run's owned_install_reload and driver_reload steps).
NOTE
printf '%-28s exit=%s\n' "field_run" "${field_run_status}" >> "${steps}"
[ "${field_run_status}" -eq 0 ] || log "step 'field_run' exited ${field_run_status} (kept in ${out}/field_run.txt)"

# The owned Ollama install of the 22:32 run of 2026-10-27 ended with exit 137
# (SIGKILL) and no output. These show which binaries it left, whether macOS
# accepts their signatures, and any kernel or code-signing kill around the run.
native_root="${HOME}/Library/Application Support/${APP_FOLDER}"
step native_runtime sh -c '
	root="$1"
	for dir in "$root/native-bootstrap/bin" "$root/native-bootstrap/python-bin" "$root/ollama-native-http"; do
		printf "== %s\n" "$dir"; ls -la "$dir" 2>&1
	done
	for bin in "$root/native-bootstrap/bin/uv" "$root/ollama-native-http/ollama" "$root"/native-bootstrap/python-bin/python3*; do
		[ -e "$bin" ] || continue
		printf "== codesign %s\n" "$bin"; codesign --verify --strict --verbose=2 "$bin" 2>&1; codesign -dv "$bin" 2>&1 | head -8
	done
	printf "== diagnostic reports of the last hour\n"
	find "$HOME/Library/Logs/DiagnosticReports" -mmin -60 -type f 2>/dev/null | grep -iE "python|uv|ollama|bash|ErgoptiPlus" || true
	printf "== kernel and code-signing kills of the last 30 minutes\n"
	log show --last 30m --style compact --predicate "(process == \"kernel\" OR sender == \"AppleMobileFileIntegrity\") AND (eventMessage CONTAINS[c] \"code sign\" OR eventMessage CONTAINS[c] \"killed\" OR eventMessage CONTAINS[c] \"cs_invalid\" OR eventMessage CONTAINS[c] \"memorystatus\")" 2>&1 | tail -60
' native_runtime "${native_root}"

# The app's own crash reports of this run (the 2026-10-30 runs left
# ErgoptiPlus .ips files with no cause in the report): process, exception,
# signal, termination and the faulting thread's frames of the app's own
# images, scrubbed of paths and user data (tools/dev/field-ips-summary.py).
step crash_summaries python3 "${REPO_ROOT}/tools/dev/field-ips-summary.py" --since "${run_started_epoch}" \
	"${HOME}/Library/Logs/DiagnosticReports"
# The day's reports too: a crash before the run (often the reason it was
# started) is named with the same scrubbing.
bstep crash_summaries_day 60 python3 "${REPO_ROOT}/tools/dev/field-ips-summary.py" --since "$((run_started_epoch - 86400))" \
	"${HOME}/Library/Logs/DiagnosticReports"

# The native PTY guardian runs its installer as /bin/bash /dev/fd/3 over an
# unlinked copy. On the 2026-10-27 runs that bash was killed by SIGKILL about
# 10 s after it started, before any output, and nothing in Ergopti sent it.
# The same shape from this shell, beside a plain script path, shows whether
# an endpoint-security agent kills fileless script execution on this Mac.
step security_agents sh -c '
	systemextensionsctl list 2>&1 | grep -v -i "com.apple" || true
	pgrep -lf -i "falcon|crowdstrike|sentinel|wdav|defender|jamf|cylance|carbonblack|cbagent|tanium|sophos|trend|zscaler|netskope|forcepoint|elastic|santa|kandji|mosyle|cortex|traps" || true
'
step fileless_bash_probe bash -c '
	[ "$(uname -s)" = Darwin ] || { printf "skipped: not a Mac\n"; exit 0; }
	dir="$(mktemp -d "${TMPDIR:-/tmp}/ergopti-bash-probe.XXXXXX")" || exit 1
	# The test fixture shortens the run with FIELD_FILELESS_PROBE_SECONDS_OVERRIDE.
	printf "%s\n" "printf \"started\\n\"; sleep ${FIELD_FILELESS_PROBE_SECONDS_OVERRIDE:-12}; printf \"survived\\n\"" > "$dir/probe.sh"
	cp "$dir/probe.sh" "$dir/unlinked.sh"
	# Both shapes run at once: the kill came about 10 s in, so 12 s covers it.
	start=$(date +%s)
	( /bin/bash "$dir/probe.sh" > "$dir/path.out" 2>&1; printf "%s" "$?" > "$dir/path.status" ) &
	exec 3< "$dir/unlinked.sh"
	rm -f "$dir/unlinked.sh"
	( /bin/bash /dev/fd/3 > "$dir/fd.out" 2>&1; printf "%s" "$?" > "$dir/fd.status" ) &
	exec 3<&-
	wait
	elapsed=$(( $(date +%s) - start ))
	printf "path script: exit=%s output=%s\n" "$(cat "$dir/path.status")" "$(tr "\n" " " < "$dir/path.out")"
	printf "unlinked /dev/fd/3 script: exit=%s output=%s\n" "$(cat "$dir/fd.status")" "$(tr "\n" " " < "$dir/fd.out")"
	printf "both finished after %ss\n" "$elapsed"
	rm -rf "$dir"
'

# Checklist items that need no person: which privacy pane URL form this macOS
# opens (ledger L29) and the system bash 3.2 (tools/dev/macos-field-shell-checks.sh)
step privacy_pane_urls field_privacy_pane_urls "${REPO_ROOT}"
step system_bash field_system_bash

# ===========================================
# ======= 4/ Input-source probe =============
# ===========================================

probe_src="tools/diagnostics/macos_tis_register_probe.swift"
# A unique binary per run: a failed build must never leave an older probe to run.
probe_bin="/tmp/ep_tis_probe_${stamp}"
if [ -f "${probe_src}" ]; then
	log "Input-source probe: 1 compile + 3 runs, a few minutes in all; each prints its progress."
	loud_step "Probe 1/4: compiling the Swift probe" probe_compile swiftc -O -o "${probe_bin}" "${probe_src}"
	if [ -x "${probe_bin}" ]; then
		# A previous --write-prefs run kept one enabled layout and a marker for
		# the after-logout questions (P10, P8 a, P6). The probe names its own
		# marker; that run goes first, before a new run could keep another
		# layout, and it only says so when no logout happened since.
		probe_marker="$("${probe_bin}" marker-path)"
		if [ -n "${probe_marker}" ] && [ -f "${probe_marker}" ]; then
			loud_step "Probe: answering the after-logout questions of the previous run" probe_after_logout "${probe_bin}" after-logout
		else
			printf '%-28s skipped (no marker from an earlier run)\n' "probe_after_logout" >> "${steps}"
		fi
		# Plain run, then the preferences route alone and with each re-read
		# mechanism (writes and restores com.apple.HIToolbox, keeps one layout
		# for the next run), then a layout added inside the enabled Ergopti
		# bundle and that bundle's content replaced in place (both backed up
		# and restored).
		loud_step "Probe 2/4: plain run" probe_run "${probe_bin}"
		loud_step "Probe 3/4: preferences route (writes then restores the input sources)" probe_write_prefs "${probe_bin}" --write-prefs
		loud_step "Probe 4/4: Ergopti layout bundle replaced in place (backed up and restored)" probe_replace_ergopti "${probe_bin}" --replace-ergopti --write-prefs
		rm -f "${probe_bin}"
	else
		printf '%-28s skipped (the probe did not compile)\n' "probe_runs" >> "$steps"
	fi
fi

# ===========================================
# ======= 5/ Logs, commit and push ==========
# ===========================================

finalize
