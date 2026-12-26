#!/usr/bin/env bash
# apps/ergoptia/src/linux/install/startup/public_names.sh
#
# Gives a standalone installation the application's name: its command, its
# systemd user unit and its login entry were called ergopti-hotstrings up to
# 1.2.x. An in-app update replaces lib/ergopti alone, so launch.sh runs this at
# a later start; install.sh runs it before it writes those files.
#
# Usage: public_names.sh rename <prefix> <config root>
#        public_names.sh package <config root>   a package's enabled link takes
#                                                the unit's own name
#        public_names.sh retire <config root> <systemctl>
#                                                ends the former unit, once an
#                                                install starts its successor
#
# The former command stays, as an alias that starts the same launcher. The
# former unit stays too, never enabled: the daemon may be running in it, and a
# link to the new unit in this folder would make systemd call a disabled unit
# enabled. What a login starts moves to the new name, so it is neither lost nor
# doubled: the enabled links, and the login entry.
#
# Each file is written beside its former name before that name changes, so an
# interruption leaves one that starts. A file this application did not write
# stops the migration before the first change. Running it again changes nothing.
# The receipt keeps the former record names for the former paths; a version that
# does not know the new ones then refuses to uninstall instead of leaving half.

set -euo pipefail

# Every program by its path in a trusted folder, as the daemon's own resolver
# (core/process/engine/system_commands.lua): never the user's PATH or aliases.
for name in cat chmod getent grep id ln mktemp mv readlink rm sha256sum; do
	printf -v "tool_$name" '%s' ''
	for folder in /usr/bin /bin /usr/sbin /sbin /run/current-system/sw/bin; do
		if [ -x "$folder/$name" ]; then printf -v "tool_$name" '%s' "$folder/$name"; break; fi
	done
done

record() {
	local code="[public_names] code=$1"
	printf '%s path=%q\n' "$code" "$2" >&2
}
present() { [ -e "$1" ] || [ -L "$1" ]; }
regular() { [ -f "$1" ] && [ ! -L "$1" ]; }

# What systemd starts at login moves from the former unit name to a unit's own.
move_enabled_links() {
	local units="$1" unit="$2" wanted target
	enabled_links_moved=false
	for wanted in "$units"/*.wants/ergopti-hotstrings.service; do
		[ -L "$wanted" ] || continue
		# A package's link is told from a standalone installation's.
		if [ "$#" -gt 2 ] && [[ "$("$tool_readlink" -- "$wanted")" != *"$3" ]]; then continue; fi
		target="${wanted%/*}/ergoptia.service"
		present "$target" || "$tool_ln" -s -- "$unit" "$target"
		"$tool_rm" -f -- "$wanted"
		enabled_links_moved=true
	done
}

case "${1:-}:$#" in
	rename:3) ;;
	package:2)
		move_enabled_links "$2/systemd/user" /usr/lib/systemd/user/ergoptia.service \
			/lib/systemd/user/ergopti-hotstrings.service
		exit 0 ;;
	retire:3)
		regular "$2/systemd/user/ergopti-hotstrings.service" || exit 0
		"$3" --user stop ergopti-hotstrings.service
		"$tool_rm" -f -- "$2/systemd/user/ergopti-hotstrings.service"
		"$3" --user daemon-reload
		exit 0 ;;
	*) exit 64 ;;
esac
PREFIX="$2"
CONFIG_ROOT="$3"
source "${BASH_SOURCE[0]%/*}/desktop_entry.sh"
MANIFEST="$PREFIX/lib/ergopti/.ergopti-owned-files"
FORMER_COMMAND="$PREFIX/bin/ergopti-hotstrings"
COMMAND="$PREFIX/bin/ergoptia"
UNITS="$CONFIG_ROOT/systemd/user"
FORMER_UNIT="$UNITS/ergopti-hotstrings.service"
UNIT="$UNITS/ergoptia.service"
FORMER_ENTRY="$CONFIG_ROOT/autostart/ergopti-hotstrings.desktop"
# The packages own ergoptia.desktop, which a user entry of that name would mask.
ENTRY="$CONFIG_ROOT/autostart/ergoptia-standalone.desktop"

digest_of() { local sum; sum="$("$tool_sha256sum" < "$1")" || return 1; printf '%s' "${sum%% *}"; }

# ----- Admission: every file is known to be ours before any changes -----

regular "$FORMER_COMMAND" && regular "$MANIFEST" || exit 0
# A digest that cannot be computed proves nothing: two of them are both empty.
if present "$COMMAND" && ! { regular "$COMMAND" && own="$(digest_of "$COMMAND")" \
	&& former="$(digest_of "$FORMER_COMMAND")" && [ "$own" = "$former" ]; }; then
	record foreign-command "$COMMAND"; exit 78
fi

# The unit's one ExecStart must name this installation's former command.
former_exec="$(ergopti_systemd_exec "$FORMER_COMMAND")" || exit 78
new_exec="$(ergopti_systemd_exec "$COMMAND")" || exit 78
# The unit's own comments document a manual copy, whose %h systemd reads from
# the account database: ours only when that home holds this prefix.
manual_exec=
if [ -n "$tool_getent" ] && account="$("$tool_getent" passwd "$("$tool_id" -u)")"; then
	IFS=: read -r _ _ _ _ _ account_home _ <<< "$account"
	if [ "$account_home/.local" = "$PREFIX" ]; then
		manual_exec='ExecStart=%h/.local/bin/ergopti-hotstrings --tray'
	fi
fi
renamed_unit() {
	local line
	# A read that fails on an error keeps the last value: cleared, the loop ends.
	while line=; IFS= read -r line || [ -n "$line" ]; do
		case "$line" in ExecStart=*) line="$new_exec" ;; esac
		printf '%s\n' "$line"
	done < "$former_unit_copy"
}
add_unit=false
if present "$FORMER_UNIT"; then
	if ! regular "$FORMER_UNIT"; then record foreign-unit "$FORMER_UNIT"; exit 78; fi
	mapfile -t exec_lines < <("$tool_grep" '^ExecStart=' "$FORMER_UNIT" || true)
	if [ "${#exec_lines[@]}" -ne 1 ]; then record foreign-unit "$FORMER_UNIT"; exit 78; fi
	case "${exec_lines[0]}" in
		"$former_exec"|"ExecStart=$FORMER_COMMAND --tray"|"ExecStart=$FORMER_COMMAND --service --tray") ;;
		"$manual_exec") ;;
		*) record foreign-unit "$FORMER_UNIT"; exit 78 ;;
	esac
	if ! present "$UNIT"; then
		add_unit=true
	elif ! regular "$UNIT" || [ "$("$tool_grep" '^ExecStart=' "$UNIT")" != "$new_exec" ]; then
		record foreign-unit "$UNIT"; exit 78
	fi
fi

move_entry=false
if present "$FORMER_ENTRY"; then
	if ! regular "$FORMER_ENTRY" || ! ergopti_desktop_entry_owned "$FORMER_ENTRY" "$FORMER_COMMAND"; then
		record foreign-entry "$FORMER_ENTRY"; exit 78
	fi
	if present "$ENTRY" && ! { regular "$ENTRY" && ergopti_desktop_entry_owned "$ENTRY" "$COMMAND"; }; then
		record foreign-entry "$ENTRY"; exit 78
	fi
	move_entry=true
fi

# ----- Changes -----

# Publishes stdin at a path that holds nothing yet, with the mode of a model file.
publish() {
	local target="$1" model="$2" staged
	staged="$("$tool_mktemp" "${target%/*}/.ergoptia-name.XXXXXX")"
	# In a pipeline the exit trap of this shell does not know the staged file.
	if ! "$tool_cat" > "$staged" || ! "$tool_chmod" --reference="$model" -- "$staged" \
		|| ! "$tool_mv" -f -- "$staged" "$target"; then
		"$tool_rm" -f -- "$staged"
		return 1
	fi
}

# The bytes a rewrite reads. A loop cannot tell a failed read from the end of a
# file, so it reads a copy: a source that cannot be read to its end stops here,
# before anything is published.
# @param $1 Variable receiving the copy's path. $2 Source file.
copies=()
discard_copies() { [ "${#copies[@]}" -eq 0 ] || "$tool_rm" -f -- "${copies[@]}"; }
trap discard_copies EXIT
snapshot() {
	local made
	made="$("$tool_mktemp" "${2%/*}/.name-copy.XXXXXX")" || return 1
	copies+=("$made")
	"$tool_cat" -- "$2" > "$made" || { record unreadable "$2"; return 1; }
	printf -v "$1" '%s' "$made"
}

# Whether the receipt holds the present bytes of a file under a record name: a
# file the user edited keeps no record, as after an install.
owned_as() { "$tool_grep" -Fqx "$(digest_of "$2")"$'\t'"$1" "$MANIFEST"; }

# Replaces one record of the receipt; an empty former name only adds.
renew_record() {
	local former="$1" name="$2" file="$3" row manifest_copy
	row="$(digest_of "$file")"$'\t'"$name"
	snapshot manifest_copy "$MANIFEST"
	{
		while line=; IFS= read -r line || [ -n "$line" ]; do
			case "${line#*$'\t'}" in "$former"|"$name") ;; *) printf '%s\n' "$line" ;; esac
		done < "$manifest_copy"
		printf '%s\n' "$row"
	} | publish "$MANIFEST" "$MANIFEST"
}

if regular "$FORMER_UNIT"; then snapshot former_unit_copy "$FORMER_UNIT"; fi

changed=false
if ! present "$COMMAND"; then
	publish "$COMMAND" "$FORMER_COMMAND" < "$FORMER_COMMAND"
	changed=true
fi
# Apart from the copy: an interrupted run may have left the command unrecorded.
if owned_as @wrapper "$FORMER_COMMAND" && ! owned_as @command "$COMMAND"; then
	renew_record '' @command "$COMMAND"
	changed=true
fi

if "$add_unit"; then
	renamed_unit | publish "$UNIT" "$FORMER_UNIT"
	changed=true
fi
# A unit the user edited has no record of its own, as after an install.
if regular "$UNIT" && regular "$FORMER_UNIT" && owned_as @unit "$FORMER_UNIT" \
	&& ! owned_as @service "$UNIT" && [ "$(renamed_unit)" = "$(< "$UNIT")" ]; then
	renew_record '' @service "$UNIT"
	changed=true
fi
if regular "$UNIT"; then
	move_enabled_links "$UNITS" "$UNIT"
	if "$enabled_links_moved"; then changed=true; fi
fi

if "$move_entry"; then
	entry_owned=false
	if owned_as @autostart "$FORMER_ENTRY"; then entry_owned=true; fi
	if ! present "$ENTRY"; then
		entry_exec="$(ergopti_desktop_exec "$COMMAND")"
		main=false
		snapshot former_entry_copy "$FORMER_ENTRY"
		while line=; IFS= read -r line || [ -n "$line" ]; do
			case "$line" in
				'[Desktop Entry]'*) main=true ;;
				\[*) main=false ;;
				Exec=*|Exec\ *) if "$main"; then line="$entry_exec"; fi ;;
			esac
			printf '%s\n' "$line"
		done < "$former_entry_copy" | publish "$ENTRY" "$FORMER_ENTRY"
	fi
	if "$entry_owned"; then renew_record @autostart @login "$ENTRY"; fi
	"$tool_rm" -f -- "$FORMER_ENTRY"
	changed=true
fi

if "$changed"; then record renamed "$COMMAND"; fi
