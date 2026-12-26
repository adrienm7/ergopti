// tools/test/test-checkout-climbs.cjs

/**
 * ==============================================================================
 * MODULE: Climbs From a Script to the Checkout
 * DESCRIPTION:
 * A script below the application's trees finds the repository by climbing from
 * its own place, by a count of folders. Many of them run only on a CI machine or
 * a real desktop, so when the trees moved one folder deeper, eight stopped one
 * folder short and nothing said so before CI did (2026-12-23).
 *
 * FEATURES & RATIONALE:
 * 1. A climb may end anywhere inside the application or at the repository root.
 *    The folders between the two only group applications: no script means them,
 *    so a climb that ends there, or above the root, is a miscount.
 * 2. Python climbs are followed through the names they are assigned to; shell and
 *    PowerShell ones start from the script's own folder on the same line; Swift
 *    ones remove a fixed number of components from the file's own path.
 * 3. A scan that finds no climb to the root fails, so it cannot pass on nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { REPO_ROOT, APP_REL, TREES_REL } = require('../lib/paths.cjs');

// Path(__file__) or a name, then its steps up, then the rest of the line.
const PYTHON_CLIMB =
	/(?:(?<name>[A-Za-z_]\w*)\s*=\s*)?(?<start>(?:pathlib\.)?Path\(__file__\)|\b[A-Za-z_]\w*\b)(?<steps>(?:\.resolve\([^)]*\)|\.absolute\(\)|\.parents\[\d+\]|\.parent\b)+)(?<rest>[^\n]*)/g;
const PYTHON_STEP = /\.parents\[(\d+)\]|\.parent\b/g;
// The script's own folder, then the upward path taken from it.
const SCRIPT_CLIMB = /(?:BASH_SOURCE|\$0|PSScriptRoot)[^\n]*?((?:\.\.[/\\])*\.\.)(?![\w.])/g;
// The file's own path, the components removed at once, then those a loop removes.
const SWIFT_CLIMB =
	/URL\(fileURLWithPath: #filePath\)((?:\s*\.deletingLastPathComponent\(\))*)(?:\s*for _ in 0\.\.<(\d+) \{ \w+\.deleteLastPathComponent\(\) \})?/g;

/** The folder reached by going up from a path, or null above the repository. */
const above = (parts, count) =>
	count <= parts.length ? parts.slice(0, -count || undefined) : null;

/**
 * Where each climb of a script ends.
 * @param {string} file Repository-relative path.
 * @param {string} text Its source.
 * @returns {string[]} Folders relative to the repository ('' is its root); '..' above it.
 */
function climbEnds(file, text) {
	const parts = file.split('/');
	const ends = [];
	const push = (reached) => ends.push(reached === null ? '..' : reached.join('/'));
	if (file.endsWith('.swift')) {
		for (const [, chain, loop] of text.matchAll(SWIFT_CLIMB))
			push(above(parts, chain.split('.deletingLastPathComponent').length - 1 + Number(loop ?? 0)));
		return ends;
	}
	if (!file.endsWith('.py')) {
		for (const [, climb] of text.matchAll(SCRIPT_CLIMB))
			push(above(parts, 1 + climb.split(/[/\\]/).length));
		return ends;
	}
	const names = new Map();
	for (const { groups } of text.matchAll(PYTHON_CLIMB)) {
		const start = groups.start.endsWith('Path(__file__)') ? parts : names.get(groups.start);
		if (!start) continue;
		const steps = [...groups.steps.matchAll(PYTHON_STEP)];
		const count = steps.reduce((sum, [, index]) => sum + (index ? Number(index) + 1 : 1), 0);
		const reached = above(start, count);
		if (steps.length > 0) push(reached);
		if (groups.name && reached && groups.rest.trim() === '') names.set(groups.name, reached);
	}
	return ends;
}

/** Whether a climb ends where no script means to be. */
const isMiscount = (end) => end === '..' || (end !== '' && APP_REL.startsWith(`${end}/`));

// The self-test uses a made-up script at the depth of the application's trees.
{
	const script = `${TREES_REL}/linux/tests/x`;
	const depth = script.split('/').length;
	const python = (steps) =>
		climbEnds(`${script}/a.py`, `ROOT = Path(__file__).resolve()${steps}\n`);
	assert.deepEqual(python(`.parents[${depth}]`), ['']);
	assert.deepEqual(python(`.parents[${depth - 1}]`).map(isMiscount), [true], 'one folder short');
	assert.deepEqual(python(`.parents[${depth + 1}]`), ['..']);
	assert.deepEqual(
		climbEnds(
			`${script}/a.py`,
			`HERE = Path(__file__).parent\nROOT = HERE.parents[${depth - 2}]\n`
		).map(isMiscount),
		[false, true],
		'a name is followed'
	);
	const swift = (count) =>
		`var url = URL(fileURLWithPath: #filePath)\n\t\tfor _ in 0..<${count} { url.deleteLastPathComponent() }\n`;
	assert.deepEqual(climbEnds(`${script}/a.swift`, swift(depth + 1)), ['']);
	assert.deepEqual(climbEnds(`${script}/a.swift`, swift(depth)).map(isMiscount), [true]);
	const shell = (count) =>
		`cd "$(dirname "\${BASH_SOURCE[0]}")/${Array(count).fill('..').join('/')}"\n`;
	assert.deepEqual(climbEnds(`${script}/a.sh`, shell(depth)), ['']);
	assert.deepEqual(climbEnds(`${script}/a.sh`, shell(depth - 1)).map(isMiscount), [true]);
}

let toRoot = 0;
const wrong = [];
for (const file of gitPaths(REPO_ROOT, ['ls-files', '-z', '--', TREES_REL])) {
	if (!/\.(?:py|sh|ps1|swift)$/.test(file)) continue;
	for (const end of climbEnds(file, fs.readFileSync(path.join(REPO_ROOT, file), 'utf8'))) {
		if (end === '') toRoot++;
		else if (isMiscount(end)) wrong.push(`${file} ends at ${end}`);
	}
}
assert.deepEqual(wrong, [], 'a climb to the checkout counts the wrong number of folders');
assert.ok(toRoot > 0, 'the scan must find the scripts that climb to the repository');
console.log(`[OK] ${toRoot} climb(s) from the application's scripts end at the repository root.`);
