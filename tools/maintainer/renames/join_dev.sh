#!/usr/bin/env bash
# tools/maintainer/renames/join_dev.sh

# ==============================================================================
# MODULE: Late Branch Over The Renames
# DESCRIPTION:
# Joins dev from a branch that left before dev took the new names (app-names.sh and
# underscores.sh). A plain merge meets those renames in every file the branch
# changed, and leaves its new files with the old names.
#
# FEATURES & RATIONALE:
# 1. The commit before the first rename is merged first: only the true conflicts of
#    the branch are left, and the tree then holds the renaming tools.
# 2. The branch then renames itself with them. Its tree is the renamed dev plus its
#    own work, so the renames of dev are recorded as merged without being read.
# 3. That is only true of commits a tool made. They are found by their
#    `Rename-Step:` line, and another commit among them stops the script: its
#    change would be lost.
# 4. Read whole before it starts, as the renames move this very file.
#
# USAGE: bash <(git show origin/dev:<this file>) [<renamed branch>]
#        After a conflict: resolve it, commit, and run it again.
#        Then run record:check-scans and the gates of verify-change.
# ==============================================================================

set -euo pipefail

say() { echo "[join] $*"; }
stop() { say "$*" >&2; exit 1; }
# The path of a tracked file from the end of it, whichever way it is spelled now.
tracked() { git ls-files | grep -E "(^|/)${1//-/[-_]}\$"; }
# The links of node_modules lead to the folders of our packages, which move.
link_packages() { npm install --ignore-scripts --no-audit --no-fund --prefer-offline > /dev/null; }
# More files are renamed than Git compares by itself.
join() { git -c merge.renameLimit=20000 merge --no-edit "$@"; }

main() {
	local target="${1:-origin/dev}" first last between
	cd "$(git rev-parse --show-toplevel)"
	[ -z "$(git status --porcelain --untracked-files=no)" ] ||
		stop "commit or discard the changes of this checkout first"
	local steps
	steps="$(git log --reverse --first-parent --format=%H --grep='^Rename-Step: ' "$target")"
	[ -n "$steps" ] || stop "$target holds no rename; merge it as usual"
	first="$(head -n 1 <<< "$steps")"
	last="$(tail -n 1 <<< "$steps")"
	if ! git merge-base --is-ancestor "$last" HEAD; then
		if git merge-base --is-ancestor "$first" HEAD; then
			stop "this branch holds a part of the renames; merge $target as usual"
		fi
		between="$(git log --first-parent --invert-grep --grep='^Rename-Step: ' --format='%h %s' "$first..$last")"
		[ -z "$between" ] || stop "a commit among the renames would be lost: $between"
		say "1/4 merge dev as it was before the renames"
		join "$first^" || stop "resolve the conflicts, commit, and run this again"
		link_packages
		say "2/4 rename this branch as dev was"
		# Another line than dev's: this branch reaches dev one day, with these commits.
		export RENAME_LINE=Followed-Step
		bash "$(tracked renames/app-names.sh)"
		bash "$(tracked underscores/underscores.sh)"
		say "3/4 record the renames of dev as merged"
		git merge -q -s ours --no-edit "$last"
	fi
	say "4/4 merge what dev received since"
	join "$target" || stop "resolve the conflicts and commit"
	link_packages
	say "done: $(git diff --name-only "$target" HEAD | wc -l) file(s) differ from $target"
}

main "$@"
exit
