#!/usr/bin/env bash
# tools/maintainer/renames/app-names.sh

# ==============================================================================
# MODULE: Application Name Replay
# DESCRIPTION:
# Gives the application its own name in the current branch: each step of
# rename-app-names.cjs with what follows it (generators, formatters, counts of
# the spellings), one commit a step. It can be run again: a step with nothing
# left to rename is passed.
#
# FEATURES & RATIONALE:
# 1. The gate of the product names is green before a step, so the counts written
#    again after it hold the renames of that step and nothing else.
# 2. Each step is tried a second time and must find nothing: a name that comes
#    back was generated from a source the rules read otherwise.
# 3. The record of what the checks read follows the names, so that only the checks
#    it did not know before are observed again.
# 4. A pin computed from a source, not the hash of one file, is computed again.
# 5. The step that needs a Mac (the launcher's module) is never taken here.
#
# USAGE: bash app-names.sh [<step>...]
#        Then run record:check-scans and the gates of verify-change.
# ==============================================================================

set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
rel() { node -e 'process.stdout.write(require("#paths").rel(...process.argv.slice(1)))' "$@"; }
CODEMOD="$(rel tools.maintainer rename-app-names.cjs)"
NAMES_GATE="$(rel tools.test test-product-name-literals.cjs)"
NAMES_COUNTS="$(rel tools.lint baselines/product-name-literal-baseline.json)"
FORMATTER="$(rel tools.lint format.cjs)"
INVENTORY="$(rel tools audit/product-name-occurrences.cjs)"
CARRY="$(rel tools.maintainer renames/carry-check-record.cjs)"
REPIN="$(rel tools audit/structure/repin.cjs)"
LOGS="$(mktemp -d)"
STEPS=("$@")
if [ ${#STEPS[@]} -eq 0 ]; then STEPS=(text images identifiers environment); fi

if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
	echo "[names] commit or discard the changes of this checkout first" >&2
	exit 1
fi

phase() {
	local name="$1"; shift
	local start=$SECONDS
	if "$@" > "$LOGS/$name.log" 2>&1; then
		echo "[names] $name: ok in $((SECONDS - start)) s"
	else
		echo "[names] $name: failed in $((SECONDS - start)) s, see $LOGS/$name.log" >&2
		exit 1
	fi
}
count_again() { rm "$NAMES_COUNTS" && node "$NAMES_GATE" --init; }
# The tree was clean, so every change of a tracked file is this step's.
format_changes() { git add -u && node "$FORMATTER" --staged; }
# The hashes of the changed files and the pins computed from them.
repin() { git add -u && node "$REPIN" --derived-before "$LOGS/derived.json"; }
nothing_left() { node "$CODEMOD" "--step=$1" --check; }

for step in "${STEPS[@]}"; do
	if nothing_left "$step" > "$LOGS/$step-before.log" 2>&1; then
		echo "[names] $step: nothing to rename"
		continue
	fi
	phase "$step-gate-before" node "$NAMES_GATE"
	phase "$step-pins" node "$REPIN" --derive-out "$LOGS/derived.json"
	phase "$step-rename" node "$CODEMOD" "--step=$step" --apply
	# Before the generators too: some of them copy a formatted source.
	phase "$step-format" format_changes
	phase "$step-repin" repin
	phase "$step-skills" npm run -s sync:agent-skills
	phase "$step-generate" npm run -s gen
	phase "$step-layouts" npm run -s build:layouts-index
	phase "$step-format-generated" format_changes
	phase "$step-repin-generated" repin
	phase "$step-again" nothing_left "$step"
	phase "$step-inventory" node "$INVENTORY" --write
	phase "$step-count" count_again
	git add -u
	phase "$step-record" node "$CARRY"
	git add -u
	# join_dev.sh finds the renames of dev by this line.
	phase "$step-commit" git commit -m "$(node "$CODEMOD" "--step=$step" --subject)" \
		-m "${RENAME_LINE:-Rename-Step}: $step"
done
echo "[names] done; the logs are in $LOGS"
