// src/record_entries.cjs

/**
 * ==============================================================================
 * MODULE: What A Check Read, Said Briefly
 * DESCRIPTION:
 * Turns the files one check opened into the entries of the record, and writes the
 * record.
 *
 * FEATURES & RATIONALE:
 * 1. A folder stands for its files of one extension once the check read three in
 *    four of them, the highest such folder; every other file keeps its own path.
 * 2. One line for each check, so that two branches meet on a check alone.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const {
	Coverage,
	everywhere,
	foldersAbove,
	isName,
	isPattern,
	placeOf
} = require('./coverage.cjs');

// Measured over 863 checks of one repository: at 0.9 the record is twice as large for
// the same selection, at 0.5 a push runs a sixth more seconds of checks.
const MIN_SHARE = 0.75;
// Fewer files of one name than this may share it by chance.
const MIN_SAME_NAME = 3;

/** Entries kept as they are, for a repository without folder identifiers. */
const same = (entry) => entry;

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
 * @param {(entry: string) => string} [shorten] Names a folder by its identifier.
 * @returns {string[]} Patterns folder/*.extension and paths.
 */
function readEntries(read, all, shorten = same) {
	const whole = new Set();
	for (const [pattern, count] of census(read))
		if (count >= MIN_SHARE * all.get(pattern)) whole.add(pattern);
	const isCovered = (folder, name) =>
		foldersAbove(folder).some((above) => whole.has(`${above}/${name}`));
	const folders = [...whole].filter(
		(pattern) => !isCovered(path.posix.dirname(pattern), path.posix.basename(pattern))
	);
	const files = read.filter((file) => !isCovered(file, `*${path.posix.extname(file)}`));
	return [...folders, ...files].map(shorten).sort();
}

/**
 * The same entries, with the files of one name said once when the check reads nearly
 * all there are: listed by its path, each new one would leave the entry incomplete.
 * @param {string[]} scans Entries of a check.
 * @param {Map<string, string[]>} named Tracked files by name.
 * @param {(entry: string) => string} [expand] The reverse of `shorten`.
 * @returns {string[]}
 */
function withNames(scans, named, expand = same) {
	const held = new Coverage(expand);
	for (const scan of scans) held.add(scan);
	const listed = new Map();
	for (const scan of scans.filter((entry) => !isPattern(entry) && !isName(entry))) {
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
	const isSaid = (scan) => !isPattern(scan) && names.includes(path.posix.basename(scan));
	return [...scans.filter((scan) => !isSaid(scan)), ...names.map(everywhere)].sort();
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

/**
 * The folders that hold tracked files, by extension.
 * @param {string[]} tracked Every tracked file.
 * @param {(entry: string) => string} [shorten] Names a folder by its identifier.
 * @returns {string[]} Patterns; a file at the root has `./*.extension`.
 */
const knownPlaces = (tracked, shorten = same) =>
	[...new Set(tracked.filter((file) => path.posix.extname(file)).map(placeOf))].map(shorten).sort();

/**
 * The places the last record did not know, without those a move made: a check
 * still reads the same files there.
 * @param {string[]} tracked Every tracked file.
 * @param {string[]} before Places of the last record.
 * @param {Set<string>} moved Files renamed since, by their present path.
 * @param {(entry: string) => string} [shorten] Names a folder by its identifier.
 * @returns {string[]}
 */
function addedPlaces(tracked, before, moved, shorten = same) {
	const fresh = new Set(
		knownPlaces(
			tracked.filter((file) => !moved.has(file)),
			shorten
		)
	);
	return [...fresh].filter((place) => !before.includes(place));
}

/** The record with one line for each check, so that two branches meet on a check alone. */
function recordText({ description, known, checks }) {
	const lines = (rows, open, close) =>
		`${open}\n${rows.map((row) => `\t\t${row}`).join(',\n')}\n\t${close}`;
	const text = (value) => JSON.stringify(value);
	return [
		'{',
		`\t"description": ${text(description)},`,
		`\t"known": ${lines(known.map(text), '[', ']')},`,
		`\t"checks": ${lines(
			Object.entries(checks).map(([id, entry]) => `${text(id)}: ${text(entry)}`),
			'{',
			'}'
		)}`,
		'}',
		''
	].join('\n');
}

module.exports = { addedPlaces, byName, census, knownPlaces, readEntries, recordText, withNames };
