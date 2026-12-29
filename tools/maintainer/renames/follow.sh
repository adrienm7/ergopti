#!/usr/bin/env bash
# tools/maintainer/renames/follow.sh

# ==============================================================================
# MODULE: Branch Over A Folder Rename
# DESCRIPTION:
# Brings the current branch over a rename that landed after it left. A plain
# merge meets the rename in every file the branch touched, and leaves the files
# the branch added under the old folder with the old name inside.
#
# FEATURES & RATIONALE:
# 1. The commit before the rename is merged first: only the true conflicts of
#    the branch are left, and the tree then holds the tool and the move file.
# 2. The branch runs the same rename itself, so its own new files move and are
#    rewritten by the same rules.
# 3. That tree is the rename commit plus the work of the branch, by
#    construction. The rename commit is then recorded as merged, unread.
#
# USAGE: bash follow.sh <rename commit> <move file>
#        A conflict in step 1 stops here: resolve it, commit, run this again.
#        Then merge the rest of dev as usual.
# ==============================================================================

set -euo pipefail

RENAME="$(git rev-parse --verify "${1:?usage: follow.sh <rename commit> <move file>}^{commit}")"
MOVE="${2:?usage: follow.sh <rename commit> <move file>}"
cd "$(git rev-parse --show-toplevel)"

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
	echo "[follow] commit or discard the changes of this checkout first" >&2
	exit 1
fi
if git merge-base --is-ancestor "$RENAME" HEAD; then
	echo "[follow] this branch holds the rename already"
	exit 0
fi

git merge --no-edit "$RENAME^"
# The branch may bring generators whose packages the checkout does not hold yet.
rel() { node -e 'process.stdout.write(require("#paths").rel(...process.argv.slice(1)))' "$@"; }
node "$(rel tools.maintainer rename-folder.cjs)" "--move=$MOVE" --apply
git commit -q -m "refactor(repo): follow the rename of $(basename "$MOVE" .json)"
git merge -q -s ours --no-edit "$RENAME"
echo "[follow] done: $(git diff --name-only "$RENAME" HEAD | wc -l) file(s) differ from the rename commit"
