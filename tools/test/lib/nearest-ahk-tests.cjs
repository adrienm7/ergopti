// tools/test/lib/nearest-ahk-tests.cjs

/**
 * ==============================================================================
 * MODULE: The AHK Tests Nearest To A Change
 * DESCRIPTION:
 * Orders the Windows test files of a change for the Wine gate, whose time budget
 * cuts from the end: first the tests that still name something the change removed,
 * then the changed tests, then those that name what it changed, then every meta
 * test, then the others.
 *
 * FEATURES & RATIONALE:
 * 1. Eight native probes compose the driver's real functions by their quoted names.
 *    A function that began to call another, or to read a new global, left them
 *    incomplete; the budget handed their files to the Windows CI, which was red
 *    hours later (2026-12-25). Running them finds any gap, where a reading of the
 *    sources would have to guess what each composition defines.
 * 2. A removed name comes first: a test that still calls it fails for certain. A
 *    removed class method was pushed with its caller among the files the budget
 *    had left out (2026-12-26).
 * 3. The runner appends every meta test after the listed files, where the budget cut
 *    them first: an unguarded module state reached dev that way (2026-12-29). They
 *    read the whole driver, so no change is far from them: all are listed before the
 *    tests that name nothing of it. Nothing else is added, and nothing is left out.
 * 4. AutoHotkey names ignore case, and so does every comparison.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, rel } = require('#paths');
const { filesUnder } = require('../../lib/drivers/driver-files.cjs');

const DRIVER = rel('ergoptia.windows');
const TESTS = `${DRIVER}/tests/`;
const META_TEST = /\/test_[^/]+\.ahk$/;
const OPENING = /^(\s*)(?:static[ \t]+)?([A-Za-z_]\w*)\(/i;
const CLASS = /^\s*class\s+([A-Za-z_]\w*)/i;
// Git names the last unindented line above a hunk: a function, or the class of a method.
const HUNK = /^@@ .*? @@ (?:class\s+([A-Za-z_]\w*)|([A-Za-z_]\w*)\()/i;
// A name alone between quotes, or a word with the dot of a member before it.
const WORD = /"([A-Za-z_]\w*)"|(\.?)\b([A-Za-z_]\w*)\b/g;
// `if(Ready) {` has the shape of a definition.
const STATEMENTS = new Set(['if', 'while', 'for', 'loop', 'switch', 'catch', 'until', 'return']);
// Members that AutoHotkey's own objects have too: nearly every test calls them on
// some Map, Array or Func, so a call says nothing of the class that changed. The
// name of that class still ranks its tests.
const BUILT_IN_MEMBERS = new Set(
	[
		['__new', '__delete', '__get', '__set', '__call', '__item', '__enum', '__init'],
		['call', 'bind', 'get', 'set', 'has', 'clear', 'clone', 'count', 'delete', 'length'],
		['push', 'pop', 'insertat', 'removeat', 'hasprop', 'hasmethod', 'hasownprop', 'defineprop'],
		['add', 'show', 'hide', 'destroy', 'close', 'read', 'write']
	].flat()
);
// The order of the gate, nearest first.
const [CALLS_REMOVED, IS_CHANGED, NAMES_CHANGED, READS_DRIVER, OTHER] = [0, 1, 2, 3, 4];

/**
 * The function or method a line defines: a parameter list, then a body.
 * @param {string} line
 * @returns {{name: string, method: boolean}|null}
 */
function definition(line) {
	const opening = OPENING.exec(line);
	if (!opening || STATEMENTS.has(opening[2].toLowerCase())) return null;
	let depth = 0;
	for (let at = opening[0].length - 1; at < line.length; at += 1) {
		if (line[at] === '(') depth += 1;
		else if (line[at] === ')') depth -= 1;
		if (depth > 0) continue;
		if (!/^\s*(?:\{\s*(?:;.*)?$|=>)/.test(line.slice(at + 1))) return null;
		return { name: opening[2].toLowerCase(), method: opening[1] !== '' };
	}
	return null;
}

/**
 * The names a diff changes: those its hunks are in and those it writes, with the
 * ones it only takes away apart. Functions and classes are called by their bare
 * name, methods behind a dot.
 * @param {string} diff Unified diff of AHK files.
 * @returns {{changed: {bare: Set<string>, methods: Set<string>},
 *   removed: {bare: Set<string>, methods: Set<string>}}}
 */
function changedNames(diff) {
	const sides = { '+': new Map(), '-': new Map() };
	const bare = new Set();
	for (const line of diff.split(/\r?\n/)) {
		const hunk = HUNK.exec(line);
		if (hunk) bare.add((hunk[1] ?? hunk[2]).toLowerCase());
		if (!/^[-+](?![-+])/.test(line)) continue;
		const type = CLASS.exec(line.slice(1));
		const found = type ? { name: type[1].toLowerCase(), method: false } : definition(line.slice(1));
		if (found && !(found.method && BUILT_IN_MEMBERS.has(found.name)))
			sides[line[0]].set(`${found.method} ${found.name}`, found);
	}
	const names = (found) => ({
		bare: new Set(found.filter(({ method }) => !method).map(({ name }) => name)),
		methods: new Set(found.filter(({ method }) => method).map(({ name }) => name))
	});
	const changed = names([...sides['-'].values(), ...sides['+'].values()]);
	return {
		changed: { ...changed, bare: new Set([...bare, ...changed.bare]) },
		removed: names([...sides['-']].filter(([key]) => !sides['+'].has(key)).map(([, it]) => it))
	};
}

/**
 * How near a test is to a change.
 * @param {string} text The test's source.
 * @param {boolean} isChanged Whether the change writes this test.
 * @param {ReturnType<typeof changedNames>} names
 * @returns {number}
 */
function distance(text, isChanged, { changed, removed }) {
	let calls = false;
	for (const [, quoted, dot, word] of text.matchAll(WORD)) {
		const name = (quoted ?? word).toLowerCase();
		const isIn = ({ bare, methods }) =>
			(dot !== '.' && bare.has(name)) || (dot !== '' && methods.has(name));
		if (isIn(removed)) return CALLS_REMOVED;
		calls ||= isIn(changed);
	}
	if (isChanged) return IS_CHANGED;
	return calls ? NAMES_CHANGED : OTHER;
}

/**
 * The files in the order the gate runs them.
 * @param {string[]} files Test files of the change.
 * @param {string[]} appended Those the runner appends: the meta tests.
 * @param {{changed: Set<string>, names: ReturnType<typeof changedNames>,
 *   read: (file: string) => string}} change
 * @returns {string[]}
 */
function nearestFirst(files, appended, { changed, names, read }) {
	const appendedToo = new Set(appended);
	const rank = (file) => {
		const near = distance(read(file), changed.has(file), names);
		return [appendedToo.has(file) ? Math.min(near, READS_DRIVER) : near, file];
	};
	const ranked = [...new Set([...files, ...appended])].map(rank);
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
	const names = changedNames(git(['--unified=0'], `${DRIVER}/*.ahk`, `:(exclude)${TESTS}*`));
	const appended = filesUnder(path.join(REPO_ROOT, TESTS, 'meta'))
		.map((file) => path.relative(REPO_ROOT, file).split(path.sep).join('/'))
		.filter((file) => META_TEST.test(file));
	const read = (file) => {
		const absolute = path.join(REPO_ROOT, file);
		return fs.existsSync(absolute) ? fs.readFileSync(absolute, 'utf8') : '';
	};
	return nearestFirst(files, appended, { changed, names, read });
}

module.exports = { changedNames, nearestAhkTests, nearestFirst };
