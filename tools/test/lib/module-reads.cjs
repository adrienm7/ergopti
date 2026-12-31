// tools/test/lib/module-reads.cjs

/**
 * ==============================================================================
 * MODULE: Files A Recorded Check Reads Since This Branch
 * DESCRIPTION:
 * Tells the recorder of check-scans.json that an entry has become incomplete
 * although its check did not change: a script the check runs now loads one more
 * module, or this branch added a file beside others the check reads.
 *
 * FEATURES & RATIONALE:
 * 1. An entry is recorded under the check's own source, and a program it starts
 *    is not part of it. On 2026-12-24 one line added to rerun-unstarted.cjs left
 *    a check of the planner incomplete, and only the push told so.
 * 2. Only a module the script did not load where the branch left dev counts. It joins
 *    the entry without a new observation, which strace makes slow: a check that reads
 *    the script as text and never loads the module runs once too often, no more.
 * 3. Only the modules loaded at the start of a line count: one loaded inside a
 *    function may never be.
 * 4. A file added to a folder whose files of that kind the check read for half or
 *    more joins the entry as well. On 2026-12-24 three checks read a file two
 *    branches had added beside files held by their paths, and a push of 40 minutes
 *    was refused. A check that read one file in ten of a folder keeps its entry.
 * 5. Two branches that took each other in have several merge bases, and what any of
 *    them holds is not new. On 2026-12-30 the first one alone counted 661 reads of
 *    files dev already had, on every branch that left the same place.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO_ROOT, expand } = require('#paths');
const { mergeBases } = require('../../lib/host/merge-bases.cjs');
const { Coverage, isName, isPattern, placeOf } = require('./check-scans.cjs');

const SCRIPT = /\.c?js$/;
const LOADED = /^(?:const|let|var)\s[^;]*?=\s*require\(\s*['"](\.{1,2}\/[^'"]+)['"]\s*\)/gm;

/** What Git prints in a checkout, or an empty text for what it does not have. */
const git = (root, args) => {
	const result = spawnSync('git', args, {
		cwd: root,
		encoding: 'utf8',
		maxBuffer: Number.POSITIVE_INFINITY
	});
	if (result.error) throw result.error;
	return result.status === 0 ? result.stdout : '';
};

/**
 * The repository's modules a script loads as it starts.
 * @param {string} file Its repo-relative path.
 * @param {string} source Its text.
 * @returns {string[]} Repo-relative paths.
 */
const modulesOf = (file, source) =>
	[...source.matchAll(LOADED)].map(([, target]) =>
		path.posix.join(path.posix.dirname(file), target)
	);

/** Every place where this branch left dev: several once each took the other in. */
function basesOf(root) {
	const found = mergeBases((args) => git(root, args), 'HEAD', 'origin/dev');
	return found.length > 0 ? found : ['HEAD'];
}
/** The paths Git prints with -z. */
const pathsOf = (text) => text.split('\0').filter(Boolean);

/** The paths a comparison names for every base: one that agrees had the file so already. */
function pathsSinceAll(root, bases, options) {
	const each = bases.map((base) =>
		pathsOf(git(root, ['diff', '--name-only', ...options, '-z', base]))
	);
	const others = each.slice(1).map((paths) => new Set(paths));
	return each[0].filter((file) => others.every((paths) => paths.has(file)));
}

/**
 * Says which modules the scripts of this branch load that they did not on dev.
 * @param {string[]} [bases] The commits to compare with, instead of where it left dev.
 * @param {string} [root] The checkout.
 * @returns {(file: string) => string[]} The added modules of a script.
 */
function createAddedModules(bases, root = REPO_ROOT) {
	const lefts = bases ?? basesOf(root);
	const changed = pathsSinceAll(root, lefts, []);
	const added = new Map();
	for (const file of changed.filter((name) => SCRIPT.test(name))) {
		const absolute = path.join(root, file);
		if (!fs.existsSync(absolute)) continue;
		const before = new Set(
			lefts.flatMap((base) => modulesOf(file, git(root, ['show', `${base}:${file}`])))
		);
		const now = modulesOf(file, fs.readFileSync(absolute, 'utf8'));
		added.set(
			file,
			now.filter((module) => !before.has(module))
		);
	}
	return (file) => added.get(file) ?? [];
}

/**
 * The modules an entry leaves out although a script it holds loads them.
 * @param {{scans: string[]}} entry What a check reads.
 * @param {{source: string}[]} sources Sources of its check, which pick a file they name.
 * @param {(file: string) => string[]} addedModules From createAddedModules.
 * @returns {string[]} Repo-relative paths.
 */
function unrecordedModules({ scans }, sources, addedModules) {
	const held = new Coverage();
	for (const scan of scans) held.add(scan);
	const isNamed = (file) =>
		sources.some(({ source }) => source.includes(path.posix.basename(file, '.cjs')));
	// A module this branch wrote loads its own: a check names the first and reads both.
	const added = new Set(
		scans
			.filter((scan) => !isPattern(scan) && !isName(scan) && SCRIPT.test(scan))
			.flatMap((scan) => addedModules(expand(scan)))
	);
	for (const file of added) for (const module of addedModules(file)) added.add(module);
	return [...added].filter((file) => !held.covers(file) && !isNamed(file));
}

/**
 * The files this branch added, each with the files of its kind its folder held before.
 * @param {string[]} [bases] The commits to compare with, instead of where it left dev.
 * @param {string} [root] The checkout.
 * @returns {Map<string, string[]>} Repo-relative paths.
 */
function addedBeside(bases, root = REPO_ROOT) {
	const added = new Set([
		...pathsSinceAll(root, bases ?? basesOf(root), ['--no-renames', '--diff-filter=A']),
		...pathsOf(git(root, ['ls-files', '--others', '--exclude-standard', '-z']))
	]);
	const places = new Map();
	for (const file of pathsOf(git(root, ['ls-files', '-z']))) {
		if (added.has(file)) continue;
		const place = placeOf(file);
		places.set(place, [...(places.get(place) ?? []), file]);
	}
	return new Map([...added].map((file) => [file, places.get(placeOf(file)) ?? []]));
}

/**
 * The added files an entry leaves out although it holds half of those beside them.
 * @param {{scans: string[]}} entry What a check reads.
 * @param {Map<string, string[]>} beside From addedBeside.
 * @returns {string[]} Repo-relative paths.
 */
function unrecordedNeighbours({ scans }, beside) {
	const held = new Coverage();
	for (const scan of scans) held.add(scan);
	const isHeld = (file) => held.covers(file);
	// Files added to one folder have the same others. Counted for each of them, a branch
	// far from dev spent four minutes of every push here (2026-12-29).
	const mostlyHeld = new Map();
	const holdsMost = (others) => {
		if (!mostlyHeld.has(others))
			mostlyHeld.set(others, 2 * others.filter(isHeld).length >= others.length);
		return mostlyHeld.get(others);
	};
	return [...beside]
		.filter(([file, others]) => others.length > 0 && !isHeld(file) && holdsMost(others))
		.map(([file]) => file);
}

/**
 * What an entry leaves out, whole: a file added beside those it holds loads modules
 * of its own, which one pass alone left to the guard.
 * @param {{scans: string[]}} entry What a check reads.
 * @param {{source: string}[]} sources Sources of its check.
 * @param {{addedModules: (file: string) => string[], beside: Map<string, string[]>}} branch
 *   From createAddedModules and addedBeside.
 * @returns {string[]} Repo-relative paths.
 */
function unrecorded({ scans }, sources, { addedModules, beside }) {
	const missing = [];
	for (;;) {
		const held = { scans: [...scans, ...missing] };
		const more = [
			...unrecordedModules(held, sources, addedModules),
			...unrecordedNeighbours(held, beside)
		];
		if (more.length === 0) return missing;
		missing.push(...new Set(more));
	}
}

module.exports = {
	addedBeside,
	createAddedModules,
	modulesOf,
	unrecorded,
	unrecordedModules,
	unrecordedNeighbours
};
