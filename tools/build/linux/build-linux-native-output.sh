#!/usr/bin/env bash
# tools/build/linux/build-linux-native-output.sh
# Build the private retained-archive backend from the repository C/header.
# SOURCE ONLY until native qualification and packaging-owner integration.
set -euo pipefail
# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/../../lib/_generated/paths.env"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
IFS= read -r -d '' REPO_ROOT < <(CDPATH= cd -Pe -- "${SCRIPT_DIR}/../../.." && printf '%s\0' "$PWD")
SOURCE_DIR="${REPO_ROOT}/${P_ERGOPTIA_LINUX}/updater/native"
OUTPUT_DIR="${REPO_ROOT}/build/linux/linux/bin"

while [[ $# -gt 0 ]]; do
	case "$1" in
		--source-directory) [[ $# -ge 2 ]] || exit 2; SOURCE_DIR="$2"; shift 2 ;;
		--output-directory) [[ $# -ge 2 ]] || exit 2; OUTPUT_DIR="$2"; shift 2 ;;
		*) echo "Unknown native output build option" >&2; exit 2 ;;
	esac
done

[[ "$(uname -s)" == Linux ]] || { echo "Native archive output requires Linux" >&2; exit 1; }
[[ "$SOURCE_DIR" == /* && "$OUTPUT_DIR" == /* ]] || { echo "Absolute owned build directories required" >&2; exit 1; }
IFS= read -r -d '' SOURCE_DIR < <(CDPATH= cd -Pe -- "$SOURCE_DIR" && printf '%s\0' "$PWD")
for source_name in archive_publication.c archive_publication.h; do
	[[ -f "${SOURCE_DIR}/${source_name}" && ! -L "${SOURCE_DIR}/${source_name}" ]] || {
		echo "Ordinary native backend source required" >&2; exit 1;
	}
done

TASK_COMPILER="${CC:-cc}"
command -v "$TASK_COMPILER" >/dev/null || { echo "Native C compiler unavailable" >&2; exit 1; }
mkdir -p "$OUTPUT_DIR"
IFS= read -r -d '' OUTPUT_DIR < <(CDPATH= cd -Pe -- "$OUTPUT_DIR" && printf '%s\0' "$PWD")
DESTINATION="${OUTPUT_DIR}/libergopti_archive_publication.so"
[[ ! -e "$DESTINATION" && ! -L "$DESTINATION" ]] || { echo "Native backend destination occupied" >&2; exit 1; }
STAGE_DIR="$(mktemp -d "${OUTPUT_DIR}/.ergopti-native-output.XXXXXX")"
COMPILE_ACTIVE=0
cleanup_stage() {
	if [[ "$COMPILE_ACTIVE" == 1 ]]; then
		echo "Native build stage retained: compiler retirement unobserved" >&2
		return
	fi
	rm -f -- "${STAGE_DIR}/libergopti_archive_publication.so"
	rmdir -- "$STAGE_DIR" || echo "Native build stage cleanup incomplete" >&2
}
trap cleanup_stage EXIT

COMPILE_ACTIVE=1
if "$TASK_COMPILER" -std=c11 -O2 -fPIC -shared -Wall -Wextra -Werror \
	-Wl,-z,defs -Wl,-z,relro,-z,now -Wl,-soname,libergopti_archive_publication.so \
	-I "$SOURCE_DIR" "$SOURCE_DIR/archive_publication.c" \
	-o "${STAGE_DIR}/libergopti_archive_publication.so"; then
	COMPILE_ACTIVE=0
else
	TASK_COMPILE_STATUS=$?
	# Failure/cancellation does not prove every compiler descendant retired.
	# Retain this owned stage for the external build-process owner to settle.
	exit "$TASK_COMPILE_STATUS"
fi
if [[ ! -f "${STAGE_DIR}/libergopti_archive_publication.so" \
	|| -L "${STAGE_DIR}/libergopti_archive_publication.so" \
	|| ! -s "${STAGE_DIR}/libergopti_archive_publication.so" ]]; then
	echo "Native compiler did not produce a nonempty ordinary file" >&2
	exit 1
fi
# This is only a basic format admission: the runtime still verifies the ABI.
ELF_MAGIC="$(od -An -tx1 -N4 -- "${STAGE_DIR}/libergopti_archive_publication.so")"
ELF_MAGIC="${ELF_MAGIC//[[:space:]]/}"
if [ "$ELF_MAGIC" != 7f454c46 ]; then
	echo "Native compiler output is not ELF" >&2
	exit 1
fi
chmod 755 "${STAGE_DIR}/libergopti_archive_publication.so"
# Atomic no-replace publication, including a concurrent destination arrival.
ln -T -- "${STAGE_DIR}/libergopti_archive_publication.so" "$DESTINATION"
echo "Native retained archive backend generated"
