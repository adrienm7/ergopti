#!/usr/bin/env bash
# apps/ergoptia/src/linux/uninstall.sh
#
# Removes an explicitly confirmed standalone installation. Native packages are
# removed by their package manager so its ownership database stays consistent.
# Personal configuration, credentials, metrics and dependencies are retained,
# unless the menu's erase-everything choice names the data folders
# (--erase-data): they and the stored credentials are erased once the removal
# succeeded, and anything left behind is reported.

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
source "$SCRIPT_DIR/install/startup/desktop_entry.sh"
# Load the complete catalogue before uninstallation retires its owned files.
source "$SCRIPT_DIR/install/messages.sh"
PREFIX="${HOME:+${HOME}/.local}"
source "$SCRIPT_DIR/install/config_home.sh"
# shellcheck source=install/ownership_schema.sh
source "$SCRIPT_DIR/install/ownership_schema.sh"
ergopti_resolve_config_home CONFIG_ROOT
PACKAGE_NAME=ergoptia
CONFIRMED=false
CHECK_ONLY=false
WAIT_OWNER=
GUI_TITLE=
GUI_ERROR=
GUI_MISSING=
MISSING_PROGRAM=
UNINSTALL_RECOVERY=
UNINSTALL_REMOVAL_STARTED=false
UNINSTALL_REMOVAL_COMMITTED=false
UNINSTALL_FINALIZED=false
SNAPSHOT_SOURCES=()
SNAPSHOT_DIGESTS=()
SOURCE_PRESENT=false
ERASE=false
ERASE_FOLDERS=()
ERASE_NAMES=
ERASE_SECRET_ATTRIBUTE=
ERASE_SECRET_VALUE=
GUI_ERASE_INCOMPLETE=
declare -A DIRECTORY_CATALOGS=()
declare -A DIRECTORY_ENTRIES=()

while [ "$#" -gt 0 ]; do
	case "$1" in
		--yes) CONFIRMED=true; shift ;;
		--check) CHECK_ONLY=true; shift ;;
		--wait-owner)
			[ "$#" -ge 2 ] && [[ "$2" =~ ^[0-9]+:[0-9]+$ ]] || exit 64
			WAIT_OWNER="$2"; shift 2 ;;
		--gui)
			[ "$#" -ge 4 ] || exit 64
			for gui_value in "$2" "$3" "$4"; do
				case "$gui_value" in ''|--yes|--check|--wait-owner|--gui|--prefix) exit 64 ;; esac
			done
			GUI_TITLE="$2"; GUI_ERROR="$3"; GUI_MISSING="$4"; shift 4 ;;
		--erase-data)
			[ "$#" -ge 2 ] || exit 64
			case "$2" in /*) ;; *) exit 64 ;; esac
			ERASE=true; ERASE_FOLDERS+=("$2"); shift 2 ;;
		--erase-names)
			[ "$#" -ge 2 ] && [ -n "$2" ] || exit 64
			ERASE_NAMES="$2"; shift 2 ;;
		--erase-secrets)
			[ "$#" -ge 3 ] && [ -n "$2" ] && [ -n "$3" ] || exit 64
			ERASE_SECRET_ATTRIBUTE="$2"; ERASE_SECRET_VALUE="$3"; shift 3 ;;
		--erase-incomplete)
			[ "$#" -ge 2 ] || exit 64
			GUI_ERASE_INCOMPLETE="$2"; shift 2 ;;
		--prefix)
			[ "$#" -ge 2 ] || { ergopti_msg uninstall.missing_prefix_value >&2; exit 64; }
			# Use ./-name or an absolute path for a prefix beginning with '-'.
			case "$2" in ''|-*) ergopti_msg uninstall.missing_prefix_value >&2; exit 64 ;; esac
			PREFIX="$2"; shift 2 ;;
		*) ergopti_msg uninstall.unsupported_argument "$1" >&2; exit 64 ;;
	esac
done

# The failure is shown in Ergoptia's own dialog (core/ui/ui/dialog_host.lua), run by the
# private runtime's LuaJIT when the package carries one, else the source
# install's. The report runs after recovery, so the driver tree is back. When
# the dialog cannot open the failure must still reach the user, so the last
# resort is stderr plus a desktop notification when one is available.
show_failure_dialog() {
	local interpreter="$SCRIPT_DIR/runtime/bin/luajit"
	[ -x "$interpreter" ] || interpreter="$(command -v luajit || true)"
	if [ -n "$interpreter" ] && [ -f "$SCRIPT_DIR/core/ui/ui/dialog_host.lua" ]; then
		if "$interpreter" "$SCRIPT_DIR/core/ui/ui/dialog_host.lua" --error --no-markup --title="$GUI_TITLE" --text="$GUI_ERROR"; then
			return 0
		fi
	fi
	echo "$GUI_TITLE: $GUI_ERROR" >&2
	if command -v notify-send >/dev/null 2>&1; then
		notify-send --urgency=critical -- "$GUI_TITLE" "$GUI_ERROR" || ergopti_msg uninstall.notification_failed >&2
	else
		ergopti_msg uninstall.no_dialog_tool >&2
	fi
}

# Recovery is for observed unlink failures only. Snapshot every admitted file
# before mutation so losing this script or its helpers cannot prevent retry.
# These copies do not claim hard-kill or concurrent-writer transaction safety.
uninstall_record() {
	local record="[uninstall] code=$1 role=$2"
	printf '%s path=%q\n' "$record" "$3" >&2
}

# Hashes files in one process per argument list instead of one per file, which
# took most of an uninstallation, and fills FILE_DIGESTS in the given order.
# Fails unless every file was read: a digest is matched to its file by place.
FILE_DIGESTS=()
hash_files() {
	FILE_DIGESTS=()
	[ "$#" -gt 0 ] || return 0
	local position line
	# The last line says that every file was hashed: `wait` sometimes lost the
	# status of the ended process.
	mapfile -t FILE_DIGESTS < <(printf '%s\0' "$@" | /usr/bin/xargs -0 sha256sum -- && echo complete)
	[ "${#FILE_DIGESTS[@]}" -eq $(($# + 1)) ] && [ "${FILE_DIGESTS[-1]}" = complete ] || return 1
	unset 'FILE_DIGESTS[-1]'
	for position in "${!FILE_DIGESTS[@]}"; do
		# A leading backslash only marks an escaped spelling of the name.
		line="${FILE_DIGESTS[$position]#\\}"
		FILE_DIGESTS[$position]="${line%% *}"
	done
}

# Whether a folder is its own physical path, asked once per folder while the
# sources are admitted and nothing has been changed yet.
declare -A DIRECT_FOLDERS=()
is_direct_folder() {
	if [ -z "${DIRECT_FOLDERS["$1"]:-}" ]; then
		[ "$(cd -- "$1" && pwd -P)" = "$1" ] || return 1
		DIRECT_FOLDERS["$1"]=true
	fi
}

# A source refusal keeps the existing startup diagnostic shape on every path.
uninstall_invalid_source() {
	local record="[uninstall] code=invalid-source"
	printf '%s path=%q\n' "$record" "$1" >&2
}

# The XDG root is an explicit user selection and may itself be a symlink (as
# /home can be). Resolve that root once, then retain the existing direct-path
# checks for every component and file below it. Missing suffixes stay missing.
resolve_selected_config_root() {
	local probe="$CONFIG_ROOT" suffix= component physical
	while [ ! -e "$probe" ] && [ ! -L "$probe" ]; do
		component="${probe##*/}"
		suffix="/$component$suffix"
		probe="${probe%/*}"
		[ -n "$probe" ] || probe=/
	done
	[ -d "$probe" ] || return 1
	IFS= read -r -d '' physical < <(CDPATH= cd -Pe -- "$probe" && printf '%s\0' "$PWD") || return 1
	# Empty for the root folder itself, whose entries are then « /autostart/… »: a
	# « / » here spelled them « //autostart/… », which the admission refuses.
	CONFIG_ROOT="${physical%/}$suffix"
}
# Cache only complete native directory catalogs during pre-mutation admission.
# A failed stat cannot authorize absence, including below an external XDG root.
catalog_directory() {
	local directory="$1" entry scan_pid scan_status=0 loop_status read_status
	local completed=false invalid=false
	local -a entries=()
	if [ -n "${DIRECTORY_CATALOGS["$directory"]:-}" ]; then return 0; fi
	if [ -L "$directory" ] || [ ! -d "$directory" ] || [ ! -x "$directory" ] \
		|| ! (CDPATH= cd -Pe -- "$directory" && [ "$PWD" = "$directory" ]); then
		return 1
	fi
	while :; do
		entry=
		if IFS= read -r -d '' entry; then
			if "$completed"; then invalid=true
			elif [ -z "$entry" ]; then completed=true
			else entries+=("$entry")
			fi
		else
			read_status=$?
			if [ "$read_status" -ne 1 ] || [ -n "$entry" ]; then invalid=true; fi
			break
		fi
	done < <(
		if find "$directory" -mindepth 1 -maxdepth 1 -print0; then
			# Empty paths are impossible: this final NUL proves successful completion.
			printf '\0'
		else
			exit "$?"
		fi
	)
	loop_status=$?
	scan_pid="${!:-}"
	# Consume the entire pipe and reap its exact producer before publishing data.
	# Completion is mandatory even if process-substitution allocation was refused.
	if [ -z "$scan_pid" ]; then return 1; fi
	wait "$scan_pid" || scan_status=$?
	# The final NUL alone tells success: once in thousands of runs bash 5.2 answers
	# -1 for a producer that has ended well. The status only says why one failed.
	if [ "$loop_status" -ne 0 ] || ! "$completed" || "$invalid"; then
		[ "$scan_status" -eq 0 ] || return "$scan_status"
		return 1
	fi
	for entry in "${entries[@]}"; do DIRECTORY_ENTRIES["$entry"]=true; done
	DIRECTORY_CATALOGS["$directory"]=true
}

# Walk exact components from a known root. Only a successful complete catalog
# may prove an optional component absent; aliases are never absence witnesses.
admit_source_path() {
	local source="$1" remaining directory=/ component child
	SOURCE_PRESENT=false
	case "$source" in /*) remaining="${source#/}" ;; *) return 1 ;; esac
	# Reject aliases before any optional component can be declared absent.
	while [ -n "$remaining" ]; do
		case "$remaining" in
			*/*) component="${remaining%%/*}"; remaining="${remaining#*/}" ;;
			*) component="$remaining"; remaining= ;;
		esac
		case "$component" in ''|.|..) return 1 ;; esac
	done
	if [ -e "$source" ] || [ -L "$source" ]; then SOURCE_PRESENT=true; return 0; fi
	# Failed probes choose only where to query, never whether a path is absent.
	# Start at the nearest observable ancestor rather than cataloging unrelated
	# root or temporary directories for every ordinary optional startup path.
	directory="${source%/*}"
	while [ -n "$directory" ] && [ ! -e "$directory" ] && [ ! -L "$directory" ]; do
		directory="${directory%/*}"
	done
	if [ -z "$directory" ]; then directory=/; remaining="${source#/}"
	else remaining="${source#"$directory"/}"
	fi
	while [ -n "$remaining" ]; do
		case "$remaining" in
			*/*) component="${remaining%%/*}"; remaining="${remaining#*/}" ;;
			*) component="$remaining"; remaining= ;;
		esac
		case "$component" in ''|.|..) return 1 ;; esac
		if catalog_directory "$directory"; then :; else return "$?"; fi
		child="${directory%/}/$component"
		if [ -z "${DIRECTORY_ENTRIES["$child"]:-}" ]; then return 0; fi
		if [ -z "$remaining" ]; then SOURCE_PRESENT=true; return 0; fi
		if [ -L "$child" ] || [ ! -d "$child" ] || [ ! -x "$child" ]; then return 1; fi
		directory="$child"
	done
	return 1
}

finish_uninstall() {
	local failed=false index original snapshot parent temporary actual original_mode snapshot_mode
	[ -n "$UNINSTALL_RECOVERY" ] || return 0
	if "$UNINSTALL_FINALIZED"; then return 0; fi
	UNINSTALL_FINALIZED=true
	if "$UNINSTALL_REMOVAL_STARTED" && ! "$UNINSTALL_REMOVAL_COMMITTED"; then
		for index in "${!SNAPSHOT_SOURCES[@]}"; do
			original="${SNAPSHOT_SOURCES[$index]}"
			snapshot="$UNINSTALL_RECOVERY/$index"
			# An incumbent, including a replacement link, is never overwritten.
			parent="$(dirname -- "$original")"
			if [ -e "$original" ] || [ -L "$original" ]; then
				if [ -L "$original" ] || [ ! -f "$original" ] \
					|| [ "$(cd -- "$parent" && pwd -P)" != "$parent" ] \
					|| ! actual="$(sha256sum < "$original")" \
					|| [ "${actual%% *}" != "${SNAPSHOT_DIGESTS[$index]}" ] \
					|| ! original_mode="$(stat -c %a -- "$original")" \
					|| ! snapshot_mode="$(stat -c %a -- "$snapshot")" \
					|| [ "$original_mode" != "$snapshot_mode" ]; then
					uninstall_record rollback-failed original "$original"
					failed=true
				fi
				continue
			fi
			if [ ! -d "$parent" ] \
				|| [ "$(cd -- "$parent" && pwd -P)" != "$parent" ]; then
				uninstall_record rollback-failed original "$original"
				failed=true
				continue
			fi
			# Publish by a same-parent hard link, which refuses every incumbent.
			# Staging in that parent also supports external XDG filesystems.
			if ! temporary="$(mktemp "$parent/.ergopti-restore.XXXXXX")"; then
				uninstall_record rollback-failed original "$original"
				failed=true
				continue
			fi
			if ! cp -p -- "$snapshot" "$temporary" \
				|| ! actual="$(sha256sum < "$temporary")" \
				|| [ "${actual%% *}" != "${SNAPSHOT_DIGESTS[$index]}" ] \
				|| ! ln -T -- "$temporary" "$original"; then
				uninstall_record rollback-failed original "$original"
				failed=true
			fi
			if ! rm -f -- "$temporary"; then
				uninstall_record cleanup-failed temporary "$temporary"
				failed=true
			fi
		done
	fi
	if "$failed"; then
		uninstall_record recovery-retained snapshot "$UNINSTALL_RECOVERY"
		return 1
	fi
	# Once payload and receipt removal committed, cleanup cannot roll back it.
	if ! rm -rf -- "$UNINSTALL_RECOVERY"; then
		uninstall_record cleanup-failed snapshot "$UNINSTALL_RECOVERY"
		return 1
	fi
	UNINSTALL_RECOVERY=
}

prepare_uninstall_snapshots() {
	local index original candidate
	local -a copies=()
	# Refused allocation output cannot grant ownership of a recovery directory.
	if ! candidate="$(mktemp -d "$LIBRARY/.ergopti-uninstall.XXXXXX")"; then return 1; fi
	UNINSTALL_RECOVERY="$candidate"
	# NUL-framed paths and ordered digests make retained copies recoverable
	# without evaluating filenames as shell text or relying on vanished files.
	printf '%s\0' "${SNAPSHOT_SOURCES[@]}" > "$UNINSTALL_RECOVERY/paths"
	printf '%s\n' "${SNAPSHOT_DIGESTS[@]}" > "$UNINSTALL_RECOVERY/digests"
	for index in "${!SNAPSHOT_SOURCES[@]}"; do
		original="${SNAPSHOT_SOURCES[$index]}"
		cp -p -- "$original" "$UNINSTALL_RECOVERY/$index"
		copies+=("$UNINSTALL_RECOVERY/$index")
	done
	if ! hash_files "${copies[@]}"; then
		uninstall_record snapshot-refused snapshot "$UNINSTALL_RECOVERY"
		exit 1
	fi
	for index in "${!SNAPSHOT_SOURCES[@]}"; do
		original="${SNAPSHOT_SOURCES[$index]}"
		if [ "${FILE_DIGESTS[$index]}" != "${SNAPSHOT_DIGESTS[$index]}" ]; then
			uninstall_record snapshot-refused original "$original"
			exit 1
		fi
	done
}

# Erases the data folders the menu named, then the stored credentials, and
# prints every item left behind, one per line. A folder is erased only when it
# is an absolute, normalized path named after the application (current or
# former name), a real directory owned by this user, and does not hold this
# script: a configuration folder moved to a folder of another name is reported,
# never emptied. rm -r removes a link it meets without following it.
erase_personal_data() {
	local folder name
	for folder in "${ERASE_FOLDERS[@]}"; do
		name="${folder##*/}"
		case "$folder/" in /*//*|*/./*|*/../*) printf '%s\n' "$folder"; continue ;; esac
		case ":$ERASE_NAMES:" in *":$name:"*) ;; *) printf '%s\n' "$folder"; continue ;; esac
		if [ -z "$name" ] || [ "$folder" = "${HOME:-}" ]; then printf '%s\n' "$folder"; continue; fi
		case "$SCRIPT_DIR/" in "$folder"/*) printf '%s\n' "$folder"; continue ;; esac
		if [ ! -e "$folder" ] && [ ! -L "$folder" ]; then continue; fi
		if [ -L "$folder" ] || [ ! -d "$folder" ] || [ ! -O "$folder" ]; then
			printf '%s\n' "$folder"
			continue
		fi
		rm -rf -- "$folder" || true
		if [ -e "$folder" ] || [ -L "$folder" ]; then printf '%s\n' "$folder"; fi
	done
	# Only the secret service holds the keys, and only through secret-tool: with
	# no secret-tool, no key was ever stored.
	if [ -n "$ERASE_SECRET_ATTRIBUTE" ] && command -v secret-tool >/dev/null 2>&1; then
		secret-tool clear "$ERASE_SECRET_ATTRIBUTE" "$ERASE_SECRET_VALUE" \
			|| printf '%s\n' "$ERASE_SECRET_ATTRIBUTE=$ERASE_SECRET_VALUE"
	fi
}

# EX_UNAVAILABLE names a missing program: the menu passes a localized message
# whose {1} is that program, so the dialog says what to install.
report_exit() {
	local status=$? remaining item
	trap - EXIT
	if ! finish_uninstall; then status=1; fi
	# Only after a removal that succeeded: a refused one keeps every file.
	if [ "$status" -eq 0 ] && "$ERASE" && ! "$CHECK_ONLY"; then
		remaining="$(erase_personal_data)"
		if [ -n "$remaining" ]; then
			status=1
			while IFS= read -r item; do
				printf '[uninstall] code=erase-incomplete path=%q\n' "$item" >&2
			done <<< "$remaining"
			GUI_ERROR="${GUI_ERASE_INCOMPLETE//\{1\}/$remaining}"
		fi
	fi
	if [ "$status" -eq 69 ] && [ -n "$MISSING_PROGRAM" ] && [ -n "$GUI_MISSING" ]; then
		GUI_ERROR="${GUI_MISSING//\{1\}/$MISSING_PROGRAM}"
	fi
	if [ "$status" -ne 0 ] && [ -n "$GUI_TITLE" ]; then
		show_failure_dialog
	fi
	exit "$status"
}
trap report_exit EXIT
# Without these, a stopped script reaches the trap above with the status of its
# last command, often 0: the removal looked done and the user's data was erased.
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

if ! resolve_selected_config_root; then
	uninstall_invalid_source "$CONFIG_ROOT"
	exit 1
fi

if "$ERASE" && [ -z "$ERASE_NAMES" ]; then exit 64; fi

if ! "$CONFIRMED" && ! "$CHECK_ONLY"; then
	ergopti_msg uninstall.confirmation_required >&2
	exit 64
fi

# A menu worker runs outside the daemon's systemd control group. It may only
# remove files after the exact requesting process has finished its cleanup.
if [ -n "$WAIT_OWNER" ]; then
	[[ "$WAIT_OWNER" =~ ^([0-9]+):([0-9]+)$ ]] || exit 64
	owner_pid="${BASH_REMATCH[1]}"
	owner_start="${BASH_REMATCH[2]}"
	for ((attempt = 0; attempt < 300; attempt++)); do
		if [ ! -e "/proc/$owner_pid/stat" ]; then break; fi
		if ! stat="$(cat "/proc/$owner_pid/stat")"; then
			# A transient read error is still one timed wait, not an instant
			# retry that can exhaust the entire shutdown deadline immediately.
			sleep 0.1
			continue
		fi
		read -ra fields <<< "${stat##*) }"
		if [ "${fields[19]:-}" != "$owner_start" ]; then break; fi
		# A zombie has finished cleanup; only its parent can reap the proc entry.
		if [ "${fields[0]:-}" = Z ]; then break; fi
		sleep 0.1
	done
	[ "$attempt" -lt 300 ] || { ergopti_msg uninstall.shutdown_timeout >&2; exit 1; }
fi

remove_native_startup() {
	local entry="${CONFIG_ROOT}/autostart/ergoptia.desktop" command actual expected hidden
	[ -f "$entry" ] && [ ! -L "$entry" ] || return 0
	command="$(ergopti_desktop_exec /usr/bin/ergoptia)" || return 1
	actual="$(sha256sum < "$entry")" || return 1
	for hidden in true false; do
		expected="$(printf '[Desktop Entry]\nType=Application\nName=Ergoptia\n%s\nTerminal=false\nHidden=%s\nX-Ergopti-Startup=true\n' "$command" "$hidden" | sha256sum)" || return 1
		if [ "${actual%% *}" = "${expected%% *}" ]; then
			rm -- "$entry"
			return
		fi
	done
	return 0
}

if [ "$SCRIPT_DIR" = /usr/lib/ergopti ]; then
	# Never remove package files ourselves, even if authorization is refused.
	if command -v dpkg-query >/dev/null 2>&1 && grep -Fxq "${PACKAGE_NAME}: $SCRIPT_DIR/uninstall.sh" <<< "$(dpkg-query -S "$SCRIPT_DIR/uninstall.sh")"; then
		if "$CHECK_ONLY"; then exit 0; fi
		# EX_UNAVAILABLE: the package manager that owns the package is missing.
		# The stderr line is a machine-readable token, not a sentence.
		command -v apt-get >/dev/null 2>&1 || { MISSING_PROGRAM=apt-get; printf '%s %s\n' missing-program apt-get >&2; exit 69; }
		pkexec /usr/bin/apt-get remove -y "$PACKAGE_NAME"
		remove_native_startup
		exit 0
	elif command -v rpm >/dev/null 2>&1 \
		&& rpm_owner="$(rpm -qf --qf '%{NAME}' "$SCRIPT_DIR/uninstall.sh")" \
		&& [ "$rpm_owner" = "$PACKAGE_NAME" ]; then
		if "$CHECK_ONLY"; then exit 0; fi
		pkexec /usr/bin/rpm -e "$PACKAGE_NAME"
		remove_native_startup
		exit 0
	elif command -v pacman >/dev/null 2>&1 \
		&& pacman_owner="$(pacman -Qoq -- "$SCRIPT_DIR/uninstall.sh")" \
		&& [ "$pacman_owner" = "$PACKAGE_NAME" ]; then
		if "$CHECK_ONLY"; then exit 0; fi
		pkexec /usr/bin/pacman -R --noconfirm "$PACKAGE_NAME"
		remove_native_startup
		exit 0
	fi
	ergopti_msg uninstall.no_package_owner >&2
	exit 1
fi

# Resolve before deleting and reject system roots and link aliases. The only
# removable standalone tree is the layout created by install.sh.
[ -d "$PREFIX" ] || { ergopti_msg uninstall.prefix_missing >&2; exit 1; }
IFS= read -r -d '' PREFIX < <(CDPATH= cd -Pe -- "$PREFIX" && printf '%s\0' "$PWD")
case "$PREFIX" in
	/|/usr|/usr/local|/app|/nix|/nix/*) ergopti_msg uninstall.system_prefix >&2; exit 1 ;;
esac
LIBRARY="$PREFIX/lib/ergopti"
# The command, its unit and its login entry were named ergopti-hotstrings up to
# 1.2.x; public_names.sh keeps that command and that unit beside the new ones.
FORMER_WRAPPER="$PREFIX/bin/ergopti-hotstrings"
WRAPPER="$PREFIX/bin/ergoptia"
if [ ! -e "$WRAPPER" ] && [ ! -L "$WRAPPER" ]; then
	WRAPPER="$FORMER_WRAPPER"
fi
if [ -L "$LIBRARY" ] || [ -L "$WRAPPER" ] || [ ! -f "$LIBRARY/linux/ergopti_hotstrings.lua" ] \
	|| [ ! -f "$LIBRARY/_shared/core/i18n/data/locales/en.json" ] || [ ! -f "$WRAPPER" ]; then
	ergopti_msg uninstall.incomplete_installation >&2
	exit 1
fi
[ "$(cd -- "$LIBRARY" && pwd -P)" = "$LIBRARY" ] || { ergopti_msg uninstall.symlink_in_path >&2; exit 1; }
if { grep -Fqx "INSTALL_ROOT=$(printf '%q' "$LIBRARY")" "$WRAPPER" \
	&& grep -Fqx 'exec bash "${INSTALL_ROOT}/bin/ergopti-hotstrings" "$@"' "$WRAPPER"; }; then
	:
elif ! { grep -Fqx "DRIVER_ROOT=\"$LIBRARY/linux\"" "$WRAPPER" \
		|| grep -Fqx "DRIVER_ROOT=$(printf '%q' "$LIBRARY/linux")" "$WRAPPER"; } \
	|| ! { grep -Fqx 'exec bash "${DRIVER_ROOT}/install/launch.sh" --service "$@"' "$WRAPPER" \
		|| grep -Fqx 'exec luajit "${DRIVER_ROOT}/ergopti_hotstrings.lua" "$@"' "$WRAPPER"; }; then
	ergopti_msg uninstall.foreign_launcher >&2
	exit 1
fi
# Use a match only as a nonempty marker; never parse filenames as lines.
# A refused walk cannot prove either absence of a checkout or complete access.
if ! checkout_marker="$(find "$LIBRARY" -name .git -print -quit)"; then
	uninstall_record scan-refused library "$LIBRARY"
	exit 1
fi
if [ -n "$checkout_marker" ]; then
	ergopti_msg uninstall.source_checkout >&2
	exit 1
fi
ancestor="$LIBRARY"
while [ "$ancestor" != / ]; do
	if [ -e "$ancestor/.git" ] || [ -L "$ancestor/.git" ]; then
		ergopti_msg uninstall.inside_source_checkout >&2
		exit 1
	fi
	ancestor="${ancestor%/*}"
	[ -n "$ancestor" ] || ancestor=/
done
MANIFEST="$LIBRARY/.ergopti-owned-files"
FORMER_UNIT="$CONFIG_ROOT/systemd/user/ergopti-hotstrings.service"
SERVICE="$CONFIG_ROOT/systemd/user/ergoptia.service"
FORMER_ENTRY="$CONFIG_ROOT/autostart/ergopti-hotstrings.desktop"
LOGIN_ENTRY="$CONFIG_ROOT/autostart/ergoptia-standalone.desktop"
[ -f "$MANIFEST" ] && [ ! -L "$MANIFEST" ] && [ -s "$MANIFEST" ] || { ergopti_msg uninstall.manifest_missing >&2; exit 1; }
OWNED=()
OWNED_DIGESTS=()
RECEIPT_FILES=()
RECEIPT_DIGESTS=()
declare -A REMOVE_UNITS=()
declare -A SEEN=()
while IFS=$'\t' read -r digest relative || [ -n "$digest$relative" ]; do
	[[ "$digest" =~ ^[0-9a-f]{64}$ ]] || { ergopti_msg uninstall.invalid_digest >&2; exit 1; }
	case "$relative" in
		linux/*|_shared/*|bin/ergopti-hotstrings) owned="$LIBRARY/$relative" ;;
		@wrapper) owned="$FORMER_WRAPPER" ;;
		@command) owned="$PREFIX/bin/ergoptia" ;;
		@unit) owned="$FORMER_UNIT" ;;
		@service) owned="$SERVICE" ;;
		@autostart) owned="$FORMER_ENTRY" ;;
		@login) owned="$LOGIN_ENTRY" ;;
		*) ergopti_msg uninstall.invalid_path >&2; exit 1 ;;
	esac
	case "/$relative/" in
		*/../*|*/./*|*//*|*\\*) ergopti_msg uninstall.unsafe_path >&2; exit 1 ;;
	esac
	[ -z "${SEEN[$owned]:-}" ] || { ergopti_msg uninstall.duplicate_path >&2; exit 1; }
	SEEN[$owned]=1
	if admit_source_path "$owned"; then :
	else
		admission_status=$?
		uninstall_invalid_source "$owned"
		exit "$admission_status"
	fi
	if "$SOURCE_PRESENT"; then
		[ ! -L "$owned" ] && [ -f "$owned" ] \
			&& is_direct_folder "${owned%/*}" \
			|| { ergopti_msg uninstall.owned_file_replaced >&2; exit 1; }
		RECEIPT_FILES+=("$owned")
		RECEIPT_DIGESTS+=("$digest")
	fi
done < "$MANIFEST"
hash_files "${RECEIPT_FILES[@]}" || exit 1
for position in "${!RECEIPT_FILES[@]}"; do
	# A modified shipped file might contain personal data. Keep it, just as
	# we keep files absent from the installer's payload manifest.
	if [ "${FILE_DIGESTS[$position]}" = "${RECEIPT_DIGESTS[$position]}" ]; then
		OWNED+=("${RECEIPT_FILES[$position]}")
		OWNED_DIGESTS+=("${RECEIPT_DIGESTS[$position]}")
		REMOVE_UNITS["${RECEIPT_FILES[$position]}"]=1
	fi
done

for entry in "$FORMER_UNIT" "$SERVICE" "$FORMER_ENTRY" "$LOGIN_ENTRY"; do
	if admit_source_path "$entry"; then :
	else
		admission_status=$?
		uninstall_invalid_source "$entry"
		exit "$admission_status"
	fi
	if ! "$SOURCE_PRESENT"; then continue; fi
	# Unlisted startup entries bypass the payload receipt loop. Admit the same
	# regular, direct source before grep can follow an alias or wait on a FIFO.
	if [ -L "$entry" ] || [ ! -f "$entry" ] \
		|| [ "$(cd -- "$(dirname -- "$entry")" && pwd -P)" != "$(dirname -- "$entry")" ]; then
		uninstall_invalid_source "$entry"
		exit 1
	fi
	entry_owned=false
	for launcher in "$WRAPPER" "$FORMER_WRAPPER"; do
		if grep -Fq "$launcher --tray" "$entry" \
			|| grep -Fxq "$(ergopti_desktop_exec "$launcher")" "$entry" \
			|| grep -Fxq "$(ergopti_systemd_exec "$launcher")" "$entry"; then entry_owned=true; fi
	done
	if ! "$entry_owned"; then
		ergopti_msg uninstall.foreign_startup_entry "$entry" >&2
		exit 1
	fi
done
UNITS=()
for entry in "$FORMER_UNIT" "$SERVICE"; do
	[ -f "$entry" ] || continue
	if [ -z "${REMOVE_UNITS[$entry]:-}" ]; then
		ergopti_msg uninstall.service_refused >&2
		exit 1
	fi
	UNITS+=("${entry##*/}")
done
if "$CHECK_ONLY"; then exit 0; fi
SNAPSHOT_SOURCES=("${OWNED[@]}" "$MANIFEST")
manifest_digest="$(sha256sum < "$MANIFEST")"
SNAPSHOT_DIGESTS=("${OWNED_DIGESTS[@]}" "${manifest_digest%% *}")
prepare_uninstall_snapshots
stopped_unit=false
if [ "${#UNITS[@]}" -gt 0 ] && command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
	# The service may own the singleton lock itself. Stop it first, but do not
	# change its enabled preference until removal can acquire that lock.
	for unit in "${UNITS[@]}"; do systemctl --user stop "$unit"; done
	stopped_unit=true
fi
# A terminal-launched daemon is not owned by systemd. Hold the same singleton
# lock as every Linux entry point until removal finishes, so its live files are
# never unlinked and a new session cannot start midway through removal.
lock_root="${XDG_RUNTIME_DIR:-${HOME:+$HOME/.cache}}"
case "$lock_root" in /*) ;; *) uninstall_record invalid-source lock "$lock_root"; exit 1 ;; esac
# The application's XDG folder, as install/launch.sh names it.
lock_root="$lock_root/ergoptia"
install -d -m 700 "$lock_root"
exec 9<>"$lock_root/ergopti.lock"
if [ ! -f /proc/self/fd/9 ]; then
	uninstall_record invalid-source lock "$lock_root/ergopti.lock"
	exit 1
fi
if lock_diagnostic="$(flock -n 9 2>&1)"; then
	if [ -n "$lock_diagnostic" ]; then printf '%s\n' "$lock_diagnostic" >&2; fi
else
	lock_status=$?
	if [ "$lock_status" -eq 1 ] && [ -z "$lock_diagnostic" ]; then
		uninstall_record busy lock "$lock_root/ergopti.lock"
		exit 75
	fi
	if [ -n "$lock_diagnostic" ]; then printf '%s\n' "$lock_diagnostic" >&2; fi
	exit "$lock_status"
fi
if "$stopped_unit"; then
	for unit in "${UNITS[@]}"; do systemctl --user disable "$unit"; done
fi
# The desktop focus integration lives in the XDG data folder, outside the
# manifest; its helper removes only the folders it wrote. Run it while the
# helper is still installed.
bash "$LIBRARY/linux/install/compositor_focus.sh" remove || true
UNINSTALL_REMOVAL_STARTED=true
for owned in "${OWNED[@]}"; do rm -- "$owned"; done
# The bytecode package is derived from the payload, never listed in the
# receipt: removed whole, and only as the real directory the schema names.
bytecode_tree="$LIBRARY/${OWNERSHIP_DERIVED_TREE:?}"
if [ -d "$bytecode_tree" ] && [ ! -L "$bytecode_tree" ]; then rm -rf -- "$bytecode_tree"; fi
rm -- "$MANIFEST"
UNINSTALL_REMOVAL_COMMITTED=true
finish_uninstall
find "$LIBRARY" -depth -type d -empty -delete
if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
	systemctl --user daemon-reload
fi
