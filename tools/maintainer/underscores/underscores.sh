#!/usr/bin/env bash
# tools/maintainer/underscores/underscores.sh

# ==============================================================================
# MODULE: Underscore Replay
# DESCRIPTION:
# Gives the names of the current branch underscores instead of hyphens: each step of
# underscore-names.cjs with what follows it (formatters, generators, the skills'
# mirror, the record of what the checks read), one commit a step. It can be run again:
# a step with nothing left to rename is passed.
#
# FEATURES & RATIONALE:
# 1. Each step is tried a second time and must find nothing: a name that comes back
#    was generated from a source the rules read otherwise.
# 2. The first step also renames this folder, so the program is looked up by either
#    spelling, and the whole script is read before it starts.
#
# USAGE: bash underscores.sh [<step>...]
#        Then run record:check-scans and the gates of verify-change.
# ==============================================================================

set -euo pipefail

main() {
	cd "$(git rev-parse --show-toplevel)"
	LOGS="$(mktemp -d)"
	local steps=("$@")
	if [ ${#steps[@]} -eq 0 ]; then steps=(folders paths checks scripts); fi
	if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
		echo "[underscores] commit or discard the changes of this checkout first" >&2
		exit 1
	fi
	for step in "${steps[@]}"; do take_step "$step"; done
	echo "[underscores] done; the logs are in $LOGS"
}

# The path of a tracked file from the end of it, whichever way it is spelled now.
tracked() { git ls-files | grep -E "(^|/)${1//-/[-_]}\$"; }
codemod() { node "$(tracked underscore-names.cjs)" "$@"; }

phase() {
	local name="$1"; shift
	local start=$SECONDS
	if "$@" > "$LOGS/$name.log" 2>&1; then
		echo "[underscores] $name: ok in $((SECONDS - start)) s"
	else
		echo "[underscores] $name: failed in $((SECONDS - start)) s, see $LOGS/$name.log" >&2
		exit 1
	fi
}

# The tree was clean, so every change of a tracked file is this step's.
format_changes() { git add -u && node "$(tracked lint/format.cjs)" --staged; }
# An npm script by either spelling.
script() {
	local name="$1"
	if ! node -e 'process.exit(require("./package.json").scripts[process.argv[1]] ? 0 : 1)' "$name"; then
		name="${name//-/_}"
	fi
	npm run -s "$name"
}
carry() { node "$(tracked renames/carry-check-record.cjs)" "--moves=$LOGS/moves.json"; }

# The derived pins are recorded by the former path of the file that holds each.
rekey_derived() {
	node -e 'const fs = require("node:fs");
		const [list, file] = process.argv.slice(1);
		const [moves, pins] = [new Map(require(list)), require(file)];
		const now = Object.entries(pins).map(([holder, pin]) => [moves.get(holder) ?? holder, pin]);
		fs.writeFileSync(file, JSON.stringify(Object.fromEntries(now)));' \
		"$LOGS/moves.json" "$LOGS/derived.json"
}
repinner() { node "$(tracked audit/structure/repin.cjs)" "$@"; }
# The hashes of the changed files, wherever one is pinned; true when none was stale.
repin() {
	git add -u
	phase "$1-repin" repinner --moves "$LOGS/moves.json" --derived-before "$LOGS/derived.json" \
		--requalify-out "$LOGS/requalified.json" --history "$LOGS/written.json"
	grep -q '^\[repin\] 0 file' "$LOGS/$1-repin.log"
}

# What the commit says of the immutable Windows receipts it pinned again.
requalification() {
	node -e 'const [tool, list] = process.argv.slice(1);
		const { requalificationSection } = require(require("node:path").resolve(tool));
		process.stdout.write(requalificationSection(require(list)));' \
		"$(tracked audit/structure/repin.cjs)" "$LOGS/requalified.json"
}

take_step() {
	local step="$1"
	if codemod "--step=$step" --check > "$LOGS/$step-before.log" 2>&1; then
		echo "[underscores] $step: nothing to rename"
		return
	fi
	phase "$step-pins" repinner --derive-out "$LOGS/derived.json"
	rm -f "$LOGS/requalified.json"
	phase "$step-rename" codemod "--step=$step" --apply "--moves=$LOGS/moves.json" "--written=$LOGS/written.json"
	rekey_derived
	# Before the generators too: some of them copy a formatted source.
	phase "$step-format" format_changes
	phase "$step-skills" script sync:agent-skills
	repin "$step" || true
	local round
	for round in 1 2 3; do
		phase "$step-generate-$round" script gen
		phase "$step-layouts-$round" script build:layouts-index
		phase "$step-format-$round" format_changes
		if repin "$step"; then break; fi
		if [ "$round" = 3 ]; then
			echo "[underscores] $step: pins and generators do not settle" >&2
			exit 1
		fi
	done
	phase "$step-again" codemod "--step=$step" --check
	git add -u
	phase "$step-record" carry
	git add -u
	requalification > "$LOGS/body.txt"
	# join_dev.sh finds the renames of dev by this line.
	phase "$step-commit" git commit -m "$(codemod "--step=$step" --subject)" -m "$(cat "$LOGS/body.txt")" \
		-m "${RENAME_LINE:-Rename-Step}: $step"
}

main "$@"
exit
