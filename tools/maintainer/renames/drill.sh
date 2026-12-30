#!/usr/bin/env bash
# tools/maintainer/renames/drill.sh

# ==============================================================================
# MODULE: Folder Rename Drill
# DESCRIPTION:
# Rehearses a move of rename-folder.cjs in a scratch worktree of a base commit,
# never in the checkout: the apply, the commit with every hook, the record of
# what the checks read, then verify-change over that commit, which runs every
# gate because every file changes. It prints the time of each phase and leaves
# the worktree for reading; run it again to start over.
#
# USAGE: bash drill.sh <base commit> <move file> [<worktree>]
# ==============================================================================

set -euo pipefail

BASE="${1:?usage: drill.sh <base commit> <move file> [<worktree>]}"
MOVE="${2:?usage: drill.sh <base commit> <move file> [<worktree>]}"
CHECKOUT="$(git rev-parse --show-toplevel)"
WORK="${3:-${CHECKOUT}-rename-drill}"

case "$WORK" in
	"$CHECKOUT" | "$CHECKOUT"/*) echo "[drill] the worktree must be outside the checkout: $WORK" >&2; exit 1 ;;
esac
if grep -qx "worktree $WORK" <<< "$(git worktree list --porcelain)"; then git worktree remove --force "$WORK"; fi
git worktree add -q --detach "$WORK" "$BASE"
# A copy, never a link to the checkout's: the workspace packages are links from
# there, so a linked tree would test the packages of the checkout.
cp -a "$CHECKOUT/node_modules" "$WORK/node_modules"
cp -r "$CHECKOUT/.husky/_" "$WORK/.husky/"
cd "$WORK"
# Every repository path comes from the manifest, through the package's own
# path reader (the `#paths` import of package.json).
rel() { node -e 'process.stdout.write(require("#paths").rel(...process.argv.slice(1)))' "$@"; }

phase() {
	local name="$1"; shift
	local start=$SECONDS
	if "$@" > "$WORK/.drill-$name.log" 2>&1; then
		echo "[drill] $name: ok in $((SECONDS - start)) s"
	else
		echo "[drill] $name: failed in $((SECONDS - start)) s, see $WORK/.drill-$name.log" >&2
		exit 1
	fi
}

phase apply node "$(rel tools.maintainer rename-folder.cjs)" "--move=$MOVE" --apply
phase commit git commit -q -m "refactor(repo): drill of $(basename "$MOVE" .json)"
phase record npm run -s record:check-scans
git add "$(rel tools data/check-scans.json)"
phase amend git commit -q --amend --no-edit
phase verify node "$(rel tools.test verify-change.cjs)" --range=HEAD~1..HEAD
