// tools/test/lib/nearest-ahk-tests.cjs

/**
 * ==============================================================================
 * MODULE: The AHK Tests Nearest To A Change
 * DESCRIPTION:
 * Orders the Windows test files of a change for the Wine gate, whose time budget
 * cuts from the end: first the changed tests, then those that quote the name of a
 * changed function, then the others.
 *
 * FEATURES & RATIONALE:
 * 1. Eight native probes compose the driver's real functions by their quoted names.
 *    A function that began to call another, or to read a new global, left them
 *    incomplete; the budget handed their files to the Windows CI, which was red
 *    hours later (2026-12-25). Running them finds any gap, where a reading of the
 *    sources would have to guess what each composition defines.
 * 2. Nothing is left out or added: only the order changes.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, rel } = require('#paths');

const DRIVER = rel('ergoptia.windows');
const TESTS = `${DRIVER}/tests/`;
// A definition starts its line: `Name(Args) {`.
const DEFINITION = /^([A-Za-z_]\w*)\([^\n]*\{\s*$/;
const HUNK = /^@@ .*? @@ ([A-Za-z_]\w*)\(/;

/**
 * The functions a diff changes: those its hunks are in, and those it writes.
 * @param {string} diff Unified diff of AHK files.
 * @returns {Set<string>}
 */
function changedFunctions(diff) {
	const names = new Set();
	for (const line of diff.split(/\r?\n/)) {
		const found =
			HUNK.exec(line) ?? (/^[-+](?![-+])/.test(line) ? DEFINITION.exec(line.slice(1)) : null);
		if (found) names.add(found[1]);
	}
	return names;
}

/**
 * The files in the order the gate runs them.
 * @param {string[]} files Test files of the change.
 * @param {{changed: Set<string>, functions: Set<string>, read: (file: string) => string}} change
 * @returns {string[]}
 */
function nearestFirst(files, { changed, functions, read }) {
	const distance = (file) => {
		if (changed.has(file)) return 0;
		const quoted = read(file).matchAll(/"([A-Za-z_]\w*)"/g);
		return [...quoted].some(([, name]) => functions.has(name)) ? 1 : 2;
	};
	const ranked = files.map((file) => [distance(file), file]);
	return ranked.sort(([one], [other]) => one - other).map(([, file]) => file);
}

/**
 * Orders the files of the suite's gate for one change.
 * @param {string[]} files Repo-relative test files.
 * @param {string|null} range Git range, or null for the working tree.
 * @returns {string[]}
 */
function nearestAhkTests(files, range) {
	const git = (options, ...paths) => {
		const args = ['diff', '--no-renames', ...options, range ?? 'HEAD', '--', ...paths];
		const result = spawnSync('git', args, {
			cwd: REPO_ROOT,
			encoding: 'utf8',
			maxBuffer: Number.POSITIVE_INFINITY
		});
		if (result.status !== 0) throw result.error ?? new Error(result.stderr);
		return result.stdout;
	};
	const changed = new Set(git(['--name-only', '-z']).split('\0').filter(Boolean));
	const functions = changedFunctions(
		git(['--unified=0'], `${DRIVER}/*.ahk`, `:(exclude)${TESTS}*`)
	);
	const read = (file) => {
		const absolute = path.join(REPO_ROOT, file);
		return fs.existsSync(absolute) ? fs.readFileSync(absolute, 'utf8') : '';
	};
	return nearestFirst(files, { changed, functions, read });
}

module.exports = { changedFunctions, nearestAhkTests, nearestFirst };
