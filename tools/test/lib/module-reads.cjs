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
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO_ROOT, expand } = require('#paths');
const { Coverage, isName, isPattern, placeOf } = require('./check-scans.cjs');

const SCRIPT = /\.c?js$/;
const LOADED = /^(?:const|let|var)\s[^;]*?=\s*require\(\s*['"](\.{1,2}\/[^'"]+)['"]\s*\)/gm;

/** What Git prints, or an empty text for what it does not have. */
const git = (args) => {
	const result = spawnSync('git', args, {
		cwd: REPO_ROOT,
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

/** Where this branch left dev. */
const baseOf = () => git(['merge-base', 'HEAD', 'origin/dev']).trim() || 'HEAD';
/** The paths Git prints with -z. */
const pathsOf = (text) => text.split('\0').filter(Boolean);

/**
 * Says which modules the scripts of this branch load that they did not on dev.
 * @param {string} [base] The commit to compare with, instead of where it left dev.
 * @returns {(file: string) => string[]} The added modules of a script.
 */
function createAddedModules(base = baseOf()) {
	const changed = pathsOf(git(['diff', '--name-only', '-z', base]));
	const added = new Map();
	for (const file of changed.filter((name) => SCRIPT.test(name))) {
		const absolute = path.join(REPO_ROOT, file);
		if (!fs.existsSync(absolute)) continue;
		const before = new Set(modulesOf(file, git(['show', `${base}:${file}`])));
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
 * @param {string} [base] The commit to compare with, instead of where it left dev.
 * @returns {Map<string, string[]>} Repo-relative paths.
 */
function addedBeside(base = baseOf()) {
	const added = new Set([
		...pathsOf(git(['diff', '--name-only', '--no-renames', '--diff-filter=A', '-z', base])),
		...pathsOf(git(['ls-files', '--others', '--exclude-standard', '-z']))
	]);
	const places = new Map();
	for (const file of pathsOf(git(['ls-files', '-z']))) {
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
