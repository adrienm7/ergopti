// tools/test/lib/module-reads.cjs

/**
 * ==============================================================================
 * MODULE: Modules A Recorded Script Loads
 * DESCRIPTION:
 * Tells the recorder of check-scans.json that an entry has become incomplete
 * although its check did not change: a script the check runs now loads one more
 * module, so the check reads a file its entry leaves out.
 *
 * FEATURES & RATIONALE:
 * 1. An entry is recorded under the check's own source, and a program it starts
 *    is not part of it. On 2026-12-24 one line added to rerun-unstarted.cjs left
 *    a check of the planner incomplete, and only the push told so.
 * 2. Only a module the script did not load where the branch left dev counts. Some
 *    checks read a script as text and never load what it does: an entry made since
 *    then names such a module as unread, so that it is complete.
 * 3. Only the modules loaded at the start of a line count: one loaded inside a
 *    function may never be.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO_ROOT, expand } = require('#paths');
const { Coverage, isName, isPattern } = require('./check-scans.cjs');

const SCRIPT = /\.c?js$/;
const LOADED = /^(?:const|let|var)\s[^;]*?=\s*require\(\s*['"](\.{1,2}\/[^'"]+)['"]\s*\)/gm;

/** What Git prints, or an empty text for what it does not have. */
const git = (args) => {
	const result = spawnSync('git', args, { cwd: REPO_ROOT, encoding: 'utf8' });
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

/**
 * Says which modules the scripts of this branch load that they did not on dev.
 * @returns {(file: string) => string[]} The added modules of a script.
 */
function createAddedModules() {
	const base = git(['merge-base', 'HEAD', 'origin/dev']).trim() || 'HEAD';
	const changed = git(['diff', '--name-only', '-z', base]).split('\0').filter(Boolean);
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
 * @param {{scans: string[], unread?: string[]}} entry What a check reads, and the
 *   modules it was seen not to load, since it reads the script as text.
 * @param {{source: string}[]} sources Sources of its check, which pick a file they name.
 * @param {(file: string) => string[]} addedModules From createAddedModules.
 * @returns {string[]} Repo-relative paths.
 */
function unrecordedModules({ scans, unread = [] }, sources, addedModules) {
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
	return [...added].filter(
		(file) =>
			held.ownersOf(file) === null && !isNamed(file) && !unread.some((one) => expand(one) === file)
	);
}

module.exports = { createAddedModules, modulesOf, unrecordedModules };
