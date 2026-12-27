#!/bin/bash
# ai/engine/ensure-mtplx-deps.sh

# ==============================================================================
# SCRIPT: Ensure MTPLX Python Dependencies
# DESCRIPTION:
# Provisions the MTPLX virtualenv (apps/ergoptia/src/macos/.venv-mtplx in a
# checkout, Application Support/Ergoptia/mtplx-venv under the launcher) from
# the pinned project ai/engine/runtimes/mtplx_python (pyproject.toml and its
# hashed uv.lock). ai/engine/runtimes/mtplx.lua runs it when the user presses
# "Install MTPLX" on the model page, never at startup.
#
# FEATURES & RATIONALE:
# 1. The MLX runtime comes first: MTPLX is an MLX runtime, offered once MLX is
#    installed, and reuses the pinned uv that ensure-mlx-deps.sh installed (its
#    folder under the launcher), so this script downloads no uv and keeps one
#    owner of the uv bootstrap. Without it the script exits 3 (UV_MISSING).
# 2. Its own venv: MTPLX pins mlx==0.32.2, the MLX backend runs mlx 0.31.2,
#    so the two resolutions live in two environments.
# 3. Hash-gated, import-proven, atomic: the pyproject.toml and uv.lock pair is
#    fingerprinted; a matching venv that imports MTPLX is reused, otherwise a
#    candidate venv is synced with the frozen lock, must import MTPLX, and
#    only then replaces the live one in one rename.
# 4. Managed networks: every child gets the relay of the system network
#    settings and the system trust store (apply_system_network in
#    network-retry.sh), as for the MLX installation.
# 5. Bash 3.2 compatible: macOS still ships bash 3.2 as /bin/bash.
# Exit codes: 0 ready, 1 failure named on stderr, 3 no uv (install MLX
# first), 4 the synced venv does not import MTPLX, 5 not Apple silicon.
# ==============================================================================

set -eu
set -o pipefail 2>/dev/null || true

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
NETWORK_RETRY_LIB="$SCRIPT_DIR/network-retry.sh"
if [ ! -f "$NETWORK_RETRY_LIB" ]; then
	printf "[MTPLX-DEPS] ERROR: Required bootstrap source is missing at %s.\n" "$NETWORK_RETRY_LIB" >&2
	exit 1
fi
. "$NETWORK_RETRY_LIB"

export UV_HTTP_TIMEOUT=120
export UV_CONCURRENT_DOWNLOADS=2
export UV_NO_MODIFY_PATH=1
export PYTHONUNBUFFERED=1
export HF_HUB_DISABLE_XET=1

HS_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PROJECT_DIR="$SCRIPT_DIR/runtimes/mtplx_python"
PYPROJECT="$PROJECT_DIR/pyproject.toml"
UV_LOCK="$PROJECT_DIR/uv.lock"
VENV_DIR="$HS_ROOT/.venv-mtplx"
PYTHON_REQUEST="cpython-3.11-macos-aarch64-none"
UV_SYNC_FROZEN_FLAG=""

# The statement the venv must run before it is published or reused; the Lua
# owner reads the same line from here.
MTPLX_IMPORT_PROBE="import mtplx; import mtplx.cli; import mlx; import mlx_lm; import truststore"

emit_marker() {
	printf "%s\n" "$1"
	sync 2>/dev/null || true
}

log_info() {
	printf "[MTPLX-DEPS] %s\n" "$1" >&2
}

log_error() {
	printf "[MTPLX-DEPS] ❌ %s\n" "$1" >&2
}

NATIVE_ARCH="${ERGOPTI_NATIVE_ARCH:-$(/usr/bin/uname -m)}"
if [ "$NATIVE_ARCH" != "arm64" ]; then
	log_error "MTPLX needs Apple silicon; this Mac runs $NATIVE_ARCH."
	exit 5
fi

# The launcher's bundle is read-only: the venv lives in Application Support,
# beside the MLX one, and uv reads the committed lock without rewriting it.
if [ -n "${ERGOPTI_CONFIG_DIR:-}" ]; then
	APP_SUPPORT_DIR="$HOME/Library/Application Support/Ergoptia"
	mkdir -p "$APP_SUPPORT_DIR"
	VENV_DIR="$APP_SUPPORT_DIR/mtplx-venv"
	UV_SYNC_FROZEN_FLAG="--frozen"
	# The uv, interpreters and cache ensure-mlx-deps.sh owns.
	UV_OWNED_DIR="$APP_SUPPORT_DIR/mlx-uv"
	export UV_INSTALL_DIR="$UV_OWNED_DIR/bin"
	export UV_CACHE_DIR="$UV_OWNED_DIR/cache"
	export UV_PYTHON_INSTALL_DIR="$UV_OWNED_DIR/python"
	export UV_PYTHON_BIN_DIR="$UV_OWNED_DIR/python-bin"
fi
SYNC_HASH_FILE="$VENV_DIR/.last_sync_hash"

apply_system_network

for required in "$PYPROJECT" "$UV_LOCK"; do
	if [ ! -f "$required" ]; then
		log_error "$required is missing — the MTPLX project is incomplete."
		exit 1
	fi
done





# ===================================
# ===================================
# ======= 1/ Locate uv ==============
# ===================================
# ===================================

# Succeeds only for a Mach-O without a slice for this processor, which macOS
# would start under Rosetta.
lacks_native_slice() {
	local description
	description="$(/usr/bin/file -bL "$1" 2>/dev/null)" || return 1
	case "$description" in
		*Mach-O*) ;;
		*) return 1 ;;
	esac
	case "$description" in
		*"$NATIVE_ARCH"*) return 1 ;;
	esac
	return 0
}

UV_BIN=""
for candidate in "${UV_INSTALL_DIR:+$UV_INSTALL_DIR/uv}" "$HOME/.local/bin/uv" "$HOME/.cargo/bin/uv" \
	"$(command -v uv 2>/dev/null || true)"; do
	if [ -n "$candidate" ] && [ -x "$candidate" ] && ! lacks_native_slice "$candidate"; then
		UV_BIN="$candidate"
		break
	fi
done
if [ -z "$UV_BIN" ]; then
	emit_marker "UV_MISSING"
	log_error "uv is not installed: install the MLX runtime first, which installs it."
	exit 3
fi
if ! grep -q -- "--system-certs" <<< "$("$UV_BIN" --help 2>/dev/null)"; then
	export UV_NATIVE_TLS=1
fi





# =============================================
# =============================================
# ======= 2/ Hash-Gated Atomic Publication ====
# =============================================
# =============================================

probe_imports() {
	local probe_output
	if probe_output="$("$1" -c "$MTPLX_IMPORT_PROBE" 2>&1)"; then
		return 0
	fi
	printf "%s\n" "$probe_output" >&2
	log_error "MTPLX does not import with $1: $(printf "%s\n" "$probe_output" | tail -n 1)"
	return 1
}

dependency_fingerprint() {
	local pyproject_hash lock_hash
	pyproject_hash="$(sha256_file_digest "$PYPROJECT")" || return 1
	lock_hash="$(sha256_file_digest "$UV_LOCK")" || return 1
	printf "%s:%s" "$pyproject_hash" "$lock_hash"
}

if ! DEPS_FINGERPRINT="$(dependency_fingerprint)"; then
	log_error "Cannot fingerprint the MTPLX pyproject.toml and uv.lock."
	exit 1
fi

if [ -x "$VENV_DIR/bin/python" ] && [ -f "$SYNC_HASH_FILE" ] && ! lacks_native_slice "$VENV_DIR/bin/python" \
	&& [ "$(cat "$SYNC_HASH_FILE" 2>/dev/null || true)" = "$DEPS_FINGERPRINT" ]; then
	if probe_imports "$VENV_DIR/bin/python"; then
		exit 0
	fi
	log_info "The installed MTPLX venv does not import — rebuilding it."
fi

if ! OPAQUE_NETWORK_PAC_PROBE_URLS="$(route_origins_for_client uv)"; then
	OPAQUE_NETWORK_PAC_PROBE_URLS=""
	log_info "The shared origin inventory of the package installer is unreadable."
fi
apply_system_network opaque || exit $?

emit_marker "VENV_SYNC_RAN"

# A native Python 3.11 to 3.14 the Lua caller found builds the venv without a
# download; otherwise uv's own Apple silicon interpreter (installed by the MLX
# runtime, or fetched now).
PYTHON_FOR_VENV="$PYTHON_REQUEST"
if [ -n "${ERGOPTI_NATIVE_PYTHONS:-}" ]; then
	saved_ifs="$IFS"
	IFS=":"
	for candidate_python in $ERGOPTI_NATIVE_PYTHONS; do
		if [ "$PYTHON_FOR_VENV" = "$PYTHON_REQUEST" ] && [ -x "$candidate_python" ] \
			&& ! lacks_native_slice "$candidate_python" \
			&& "$candidate_python" -c 'import sys; sys.exit(0 if (3, 11) <= sys.version_info[:2] <= (3, 14) else 1)' \
				>/dev/null 2>&1; then
			PYTHON_FOR_VENV="$candidate_python"
		fi
	done
	IFS="$saved_ifs"
fi

STAGING_VENV="${VENV_DIR}.bootstrap.$$"
ROLLBACK_VENV="${VENV_DIR}.rollback.$$"
cleanup_staged_venv() {
	cleanup_rc=$?
	trap - EXIT INT TERM HUP
	if [ -e "$ROLLBACK_VENV" ]; then
		if [ ! -e "$VENV_DIR" ]; then
			mv "$ROLLBACK_VENV" "$VENV_DIR" 2>/dev/null || true
		else
			rm -rf "$ROLLBACK_VENV"
		fi
	fi
	if [ -e "$STAGING_VENV" ]; then rm -rf "$STAGING_VENV"; fi
	exit "$cleanup_rc"
}
trap cleanup_staged_venv EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

emit_marker "VENV_CREATING"
log_info "Creating the candidate MTPLX virtualenv: $STAGING_VENV"
if ! retry_network "$UV_BIN" venv "$STAGING_VENV" --python "$PYTHON_FOR_VENV" >&2; then
	log_error "uv venv failed; the uv error above names the cause."
	exit 1
fi

emit_marker "DEPS_SYNCING"
uv_deps_sync() {
	# shellcheck disable=SC2086
	UV_PROJECT_ENVIRONMENT="$STAGING_VENV" VIRTUAL_ENV="$STAGING_VENV" "$UV_BIN" sync \
		--project "$PROJECT_DIR" \
		--python "$STAGING_VENV/bin/python" \
		$UV_SYNC_FROZEN_FLAG \
		--verbose --no-progress >&2
}
if ! retry_network uv_deps_sync; then
	log_error "uv sync failed; the uv error above names the cause."
	exit 1
fi
emit_marker "DEPS_SYNCED"

emit_marker "IMPORT_CHECKING"
if [ -x /usr/bin/xattr ]; then /usr/bin/xattr -dr com.apple.quarantine "$STAGING_VENV" 2>/dev/null || true; fi
if ! probe_imports "$STAGING_VENV/bin/python"; then
	exit 4
fi

# A development-mode sync may rewrite uv.lock; the published venv owns the
# resolution it installed.
if ! DEPS_FINGERPRINT="$(dependency_fingerprint)"; then
	log_error "Cannot recompute the MTPLX pyproject.toml and uv.lock fingerprint."
	exit 1
fi
printf "%s" "$DEPS_FINGERPRINT" > "$STAGING_VENV/.last_sync_hash"
if [ -e "$VENV_DIR" ]; then
	if ! mv "$VENV_DIR" "$ROLLBACK_VENV"; then
		log_error "Cannot set the existing MTPLX venv aside."
		exit 1
	fi
fi
if ! mv "$STAGING_VENV" "$VENV_DIR"; then
	log_error "The MTPLX venv could not be published."
	exit 1
fi
if [ -e "$ROLLBACK_VENV" ]; then rm -rf "$ROLLBACK_VENV"; fi
trap - EXIT INT TERM HUP

emit_marker "VENV_READY"
log_info "✅ MTPLX virtualenv ready: $VENV_DIR"
exit 0
