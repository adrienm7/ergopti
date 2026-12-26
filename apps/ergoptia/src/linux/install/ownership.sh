#!/usr/bin/env bash
# apps/ergoptia/src/linux/install/ownership.sh
#
# Records only files supplied by the installer, never pre-existing user files.
# SHA-256 lets uninstall retain a shipped file that the user later modified.
# Each optional pair of arguments after the third names a tree the installer
# copied from outside the driver source and where it landed below the
# installation root: the layout registry (install/layout_registry.sh) and the
# XKB helpers (install/xkb_helpers.sh) of a checkout install. Their files are
# the installer's too. The helper and its canonical schema travel together:
# the updater runs the previous installation's owner against a new payload.

set -euo pipefail
ownership_directory="$(cd -- "$(dirname -- "$0")" && pwd -P)"
# Canonical receipt constants are also read by the native rollback verifier.
source "$ownership_directory/ownership_schema.sh"

# Refuses with one closed developer record and exits. This helper prints no
# prose: the installer and the updater that call it report the failure in the
# user's language, and the updater may run an earlier installation's copy of
# it, so it cannot depend on that copy's message catalogue.
# @param $1 Refusal code.
# @param $2 Exit status.
ownership_refuse() {
	local record="[ownership] code=$1"
	printf '%s\n' "$record" >&2
	exit "$2"
}

valid_owned_relative() {
	local relative="$1"
	case "$relative" in ''|*$'\n'*|*$'\r'*|*$'\t'*|*\\*) return 1 ;; esac
	case "/$relative/" in */../*|*/./*|*//*) return 1 ;; esac
	[[ "$relative" != */ ]] || return 1
	# What the uninstaller may own is decided here too, whatever the callers chose.
	case "$relative" in
		"$OWNERSHIP_DRIVER_TREE"/*|"$OWNERSHIP_SHARED_TREE"/*|"$OWNERSHIP_LAUNCHER") return 0 ;;
	esac
	return 1
}

# Refuses a file without a usable checksum, naming it: the path's native bytes
# stay in one developer record.
refuse_checksum() {
	local record="[ownership] code=invalid_checksum"
	printf '%s path=%q\n' "$record" "$1" >&2
	exit 1
}

# Prints the SHA-256 of one file.
file_digest() {
	local line
	line="$(sha256sum < "$1")" || return 1
	printf '%s' "${line%% *}"
}

valid_digest() {
	[[ "$1" =~ ^[0-9a-f]+$ ]] && [ "${#1}" -eq "$OWNERSHIP_HEX_LENGTH" ]
}
[ "$#" -ge 3 ] && [ $(( ($# - 3) % 2 )) -eq 0 ] || {
	ownership_refuse usage 64
}
DRIVER_SOURCE="$1"
SHARED_SOURCE="$2"
INSTALL_ROOT="$3"
shift 3
EXTRA_SOURCES=()
EXTRA_PREFIXES=()
[ -f "$DRIVER_SOURCE/$OWNERSHIP_DRIVER_SENTINEL" ] && [ -f "$SHARED_SOURCE/$OWNERSHIP_SHARED_SENTINEL" ] \
	&& [ -d "$INSTALL_ROOT" ] || ownership_refuse invalid_source 1
while [ "$#" -gt 0 ]; do
	# Only below the driver tree, which is all uninstall.sh accepts, and never
	# outside it.
	case "/$2/" in
		/"$OWNERSHIP_DRIVER_TREE"/*/) ;;
		*) ownership_refuse invalid_extra_path 1 ;;
	esac
	case "/$2/" in
		*/../*|*/./*|*//*|*\\*) ownership_refuse invalid_extra_path 1 ;;
	esac
	[ -d "$1" ] || ownership_refuse invalid_extra_source 1
	EXTRA_SOURCES+=("$1")
	EXTRA_PREFIXES+=("$2")
	shift 2
done
target="$INSTALL_ROOT/$OWNERSHIP_MANIFEST"
if [ -L "$target" ] || { [ -e "$target" ] && [ ! -f "$target" ]; }; then
	ownership_refuse invalid_destination 1
fi
manifest="$(mktemp "$INSTALL_ROOT/$OWNERSHIP_MANIFEST.XXXXXX")"
trap 'rm -f -- "$manifest"' EXIT
sources=("$DRIVER_SOURCE" "$SHARED_SOURCE" "${EXTRA_SOURCES[@]}")
prefixes=("$OWNERSHIP_DRIVER_TREE" "$OWNERSHIP_SHARED_TREE" "${EXTRA_PREFIXES[@]}")
for index in "${!sources[@]}"; do
	source="${sources[$index]}"
	prefix="${prefixes[$index]}"
	# Python's caches in a checkout are not installed. The name stays out of the
	# schema: an installed updater refuses a schema with a key it does not know.
	# The list ends with a marker only when find succeeded. `wait` cannot tell:
	# bash sometimes lost the status of the ended process, and one installation
	# in some two thousand refused for no reason.
	mapfile -d '' -t files < <(
		find "$source" -name __pycache__ -prune -o -type f -print0 && printf 'complete\0'
	)
	[ "${#files[@]}" -gt 0 ] && [ "${files[-1]}" = complete ] || ownership_refuse unreadable_source 1
	unset 'files[-1]'
	[ "${#files[@]}" -gt 0 ] || continue
	# One checksum process per argument list, not per file: thousands of forks
	# took most of an installation. Each file yields one line in the given order,
	# whose digest is read by position; its escaped spelling of an unusual name
	# (a leading backslash marks it) never becomes part of the receipt.
	mapfile -t checksums < <(
		printf '%s\0' "${files[@]}" | /usr/bin/xargs -0 sha256sum -- && echo complete
	)
	if [ "${#checksums[@]}" -ne $((${#files[@]} + 1)) ] || [ "${checksums[-1]}" != complete ]; then
		# Lines no longer match files one to one; only this path pays a process
		# per file, to name the one that cannot be hashed.
		for file in "${files[@]}"; do
			digest="$(file_digest "$file")" || refuse_checksum "$file"
			valid_digest "$digest" || refuse_checksum "$file"
		done
		ownership_refuse unreadable_source 1
	fi
	for position in "${!files[@]}"; do
		file="${files[$position]}"
		digest="${checksums[$position]#\\}"
		digest="${digest%% *}"
		valid_digest "$digest" || refuse_checksum "$file"
		relative="$prefix/${file#"$source/"}"
		if ! valid_owned_relative "$relative"; then
			# The caller owns localized status; native path bytes stay in one
			# developer record instead of becoming untranslated UI prose.
			filename_refusal="[ownership] code=invalid_receipt"
			printf '%s path=%q\n' "$filename_refusal" "$file" >&2
			exit 1
		fi
		printf '%s\t%s\n' "$digest" "$relative"
	done >> "$manifest"
done
launcher="$INSTALL_ROOT/$OWNERSHIP_LAUNCHER"
if [ -f "$launcher" ]; then
	digest="$(file_digest "$launcher")"
	printf '%s\t%s\n' "$digest" "$OWNERSHIP_LAUNCHER" >> "$manifest"
fi
mv -T -- "$manifest" "$target"
