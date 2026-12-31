// tools/test/lib/read-entries.cjs

/**
 * ==============================================================================
 * MODULE: Entries Of The Check Record
 * DESCRIPTION:
 * Says what a check read as briefly as it can be said, for record-check-scans.cjs:
 * whole folders, files of one name, then single files.
 *
 * FEATURES & RATIONALE:
 * 1. Texts in, texts out: nothing here opens a file or runs a check.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const Scans = require('./check-scans.cjs');
const { fromPlace } = require('./carried-scans.cjs');

const { foldersAbove } = Scans;
// Measured over 863 checks: at 0.9 the record is twice as large for the same
// selection, at 0.5 a push runs a sixth more seconds of checks.
const MIN_SHARE = 0.75;
// Fewer files of one name than this may share it by chance.
const MIN_SAME_NAME = 3;

/** How many files of each extension each folder holds, itself and below. */
function census(files) {
	const counts = new Map();
	for (const file of files) {
		const extension = path.posix.extname(file);
		if (!extension) continue;
		for (const folder of foldersAbove(file)) {
			const key = `${folder}/*${extension}`;
			counts.set(key, (counts.get(key) ?? 0) + 1);
		}
	}
	return counts;
}

/**
 * What a check read, as briefly as it can be said: the highest folders it read
 * most of, then the files outside them.
 * @param {string[]} read Files a check read.
 * @param {Map<string, number>} all Census of the tracked files.
 * @returns {string[]} Patterns folder/*.extension and paths.
 */
function readEntries(read, all) {
	const whole = new Set();
	for (const [pattern, count] of census(read))
		if (count >= MIN_SHARE * all.get(pattern)) whole.add(pattern);
	const isCovered = (folder, name) =>
		foldersAbove(folder).some((above) => whole.has(`${above}/${name}`));
	const folders = [...whole].filter(
		(pattern) => !isCovered(path.posix.dirname(pattern), path.posix.basename(pattern))
	);
	const files = read.filter((file) => !isCovered(file, `*${path.posix.extname(file)}`));
	return [...folders, ...files].map(fromPlace).sort();
}

/**
 * The same entries, with the files of one name said once when the check reads nearly
 * all there are. Each module.json was listed by its path: a new module left the entry
 * incomplete, and a push of 45 minutes was refused for it (2026-12-24).
 * @param {string[]} scans Entries of a check.
 * @param {Map<string, string[]>} named Tracked files by name.
 * @returns {string[]}
 */
function withNames(scans, named) {
	const held = new Scans.Coverage();
	for (const scan of scans) held.add(scan);
	const listed = new Map();
	for (const scan of scans.filter((entry) => !Scans.isPattern(entry) && !Scans.isName(entry))) {
		const name = path.posix.basename(scan);
		listed.set(name, (listed.get(name) ?? 0) + 1);
	}
	const isWhole = (name) => {
		const files = named.get(name) ?? [];
		return files.filter((file) => held.ownersOf(file)).length >= MIN_SHARE * files.length;
	};
	const names = [...listed]
		.filter(([name, count]) => count >= MIN_SAME_NAME && isWhole(name))
		.map(([name]) => name);
	const isSaid = (scan) => !Scans.isPattern(scan) && names.includes(path.posix.basename(scan));
	return [...scans.filter((scan) => !isSaid(scan)), ...names.map(Scans.everywhere)].sort();
}

/**
 * An entry with what its run did not show: the names said once, then what this branch
 * added. A name covers files the check never opened, and those bring neighbors of
 * their own: looked for before the names, one was left to the guard for good.
 * @param {string[]} scans Entries of a check.
 * @param {Map<string, string[]>} named Tracked files by name.
 * @param {(scans: string[]) => string[]} missingOf The files such an entry leaves out.
 * @returns {string[]}
 */
function completed(scans, named, missingOf) {
	for (let held = withNames(scans, named); ; ) {
		const missing = missingOf(held);
		if (missing.length === 0) return held;
		held = withNames([...held, ...missing.map(fromPlace)], named);
	}
}

/** The files of each name. */
function byName(files) {
	const named = new Map();
	for (const file of files) {
		const name = path.posix.basename(file);
		named.set(name, [...(named.get(name) ?? []), file]);
	}
	return named;
}

module.exports = Object.freeze({ byName, census, completed, readEntries, withNames });
