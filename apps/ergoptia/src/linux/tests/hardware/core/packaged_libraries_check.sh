#!/usr/bin/env bash
# apps/ergoptia/src/linux/tests/hardware/core/packaged_libraries_check.sh

# ===========================================================================
# Checks the programs and libraries of an installed package that builds its own:
# each one loads with all the libraries it names, and its curl still signs in to
# a proxy with the Windows or Kerberos account. The Flatpak drops the parts of
# its libraries the app never runs, after the last check of the recipe itself.
#
# Usage: packaged_libraries_check.sh <package root>
# ===========================================================================

set -euo pipefail

root="${1:?Usage: packaged_libraries_check.sh <package root>}"
loader=/lib64/ld-linux-x86-64.so.2
checked=0
missing=0

while IFS= read -r -d '' file; do
	# Only an ELF file has libraries: 7F, « ELF ».
	[ "$(head -c 4 "$file" | od -An -tx1 | tr -d ' ')" = 7f454c46 ] || continue
	checked=$((checked + 1))
	# A static program is refused by the loader and needs no library.
	if LD_TRACE_LOADED_OBJECTS=1 "$loader" "$file" 2>/dev/null | grep 'not found'; then
		echo "[ERR] $file misses a library." >&2
		missing=$((missing + 1))
	fi
done < <(find "$root/bin" "$root/lib" "$root/libexec" -type f -print0)

[ "$checked" -gt 0 ] || { echo "[ERR] No program nor library below $root." >&2; exit 1; }
[ "$missing" -eq 0 ] || exit 1

features="$("$root/bin/curl" --disable --version | sed -n 's/^Features: //p')"
for feature in GSS-API SPNEGO; do
	[[ " $features " == *" $feature "* ]] \
		|| { echo "[ERR] curl no longer signs in to a proxy ($feature): $features" >&2; exit 1; }
done
echo "[OK] $checked programs and libraries load, and curl signs in to a proxy."
