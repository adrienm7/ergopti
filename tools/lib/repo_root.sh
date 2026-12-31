#!/bin/sh
# tools/lib/repo_root.sh

# ==============================================================================
# MODULE: Repository Root Marker Walk
# DESCRIPTION:
# repo_root prints the first folder at or above its argument (default: the
# current folder) that holds manifest/paths.json. Scripts source this file,
# then {tools.lib}/_generated/paths.env, and build every repository path from
# the P_<ID> variables instead of counting ../ hops.
# ==============================================================================

repo_root() {
	_rr_dir=$(cd "${1:-.}" && pwd -P) || return 1
	while :; do
		if [ -f "$_rr_dir/manifest/paths.json" ]; then
			printf '%s\n' "$_rr_dir"
			return 0
		fi
		[ "$_rr_dir" = "/" ] && break
		_rr_dir=$(dirname "$_rr_dir")
	done
	printf 'repo_root: no manifest/paths.json above %s\n' "${1:-.}" >&2
	return 1
}
