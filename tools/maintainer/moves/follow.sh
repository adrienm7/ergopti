#!/usr/bin/env bash
# tools/maintainer/moves/follow.sh

# ==============================================================================
# MODULE: Branch Over The Moves Of A Group
# DESCRIPTION:
# Brings the current branch over groups of moves that landed after it left. A
# plain merge leaves the files the branch added at the old places, and the old
# paths in what the branch wrote.
#
# FEATURES & RATIONALE:
# 1. The commit before the first group is merged first: only the true conflicts
#    of the branch are left, and the tree then holds the tool and its lists.
# 2. The branch replays the same groups itself, so its own files move and are
#    rewritten by the same rules. An edit the branch made unfit stops the replay
#    and is named.
# 3. That tree is the landed one plus the work of the branch, by construction.
#    The landed groups are then recorded as merged, unread.
#
# USAGE: bash follow.sh <commit of the first group> <last commit of the replay> <group>...
#        A conflict in step 1 stops here: resolve it, commit, run this again.
#        Then merge the rest of dev as usual.
# ==============================================================================

set -euo pipefail

USAGE="usage: follow.sh <commit of the first group> <last commit of the replay> <group>..."
FIRST="$(git rev-parse --verify "${1:?$USAGE}^{commit}")"
LAST="$(git rev-parse --verify "${2:?$USAGE}^{commit}")"
shift 2
: "${1:?$USAGE}"
cd "$(git rev-parse --show-toplevel)"

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
	echo "[follow] commit or discard the changes of this checkout first" >&2
	exit 1
fi
if git merge-base --is-ancestor "$FIRST" HEAD; then
	echo "[follow] this branch holds these moves already"
	exit 0
fi

git merge --no-edit "$FIRST^"
GROUPS_ASKED=()
for group in "$@"; do GROUPS_ASKED+=(--group "$group"); done
npm run --silent replay:moves -- "${GROUPS_ASKED[@]}" --apply --commit
git merge -q -s ours --no-edit "$LAST"
echo "[follow] done: $(git diff --name-only "$LAST" HEAD | wc -l) file(s) differ from the last group"
