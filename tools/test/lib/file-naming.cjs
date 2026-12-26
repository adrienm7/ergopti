// tools/test/lib/file-naming.cjs

/**
 * ==============================================================================
 * MODULE: File Naming
 * DESCRIPTION:
 * Decides whether a source text names a repository file, and finds every text
 * of a large set that names one, for verify-change's test selection.
 *
 * FEATURES & RATIONALE:
 * 1. A text names a file by its basename, or by its stem as a whole word when
 *    the stem is a compound identifier no prose word spells (a Lua require
 *    names only the stem).
 * 2. createNameSearch() answers the same question over thousands of texts for
 *    hundreds of files. Searching every text for every changed file took
 *    minutes for a large push, and most of ten checks of this planner. The
 *    index only discards texts that cannot name the file; namesFile() decides
 *    on the others, so the answer is the exhaustive one.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { runnerPath } = require('../../lib/drivers/driver-tests.cjs');

// Layer folders that do not tell two same-named files apart.
const LAYER_FOLDER_NAMES = new Set([
	'engine',
	'adapters',
	'data',
	'ui',
	'native',
	'ports',
	'tests'
]);
// How far before a shared basename its distinguishing folder may be spelled.
const FOLDER_PROXIMITY = 80;
// A stem shorter than this, or of one word, may be prose.
const MIN_STEM = 8;
// Building the index reads every text once, as a few exhaustive searches do.
const SEARCHES_BEFORE_INDEX = 8;
// A run of the characters a file name is spelled with, and a name made of them.
const NAME_RUN = /[A-Za-z0-9_.-]+/g;
const INDEXABLE = /^[A-Za-z0-9_.-]+$/;

/** The stem of a file when a text may name the file by it, else null. */
function identifyingStem(file) {
	const stem = path.posix.basename(file).replace(/\.[^.]+$/, '');
	return stem.length < MIN_STEM || !/[_-]/.test(stem) ? null : stem;
}

/**
 * Whether a text names a file.
 * @param {string} text Source text.
 * @param {string} file Repo-relative path.
 * @param {() => Map<string, number>} basenameCounts Tracked files per basename.
 * @returns {boolean}
 */
function namesFile(text, file, basenameCounts) {
	const base = path.posix.basename(file);
	if (text.includes(base)) {
		// A basename many folders share (defaults.toml, init.lua) names this file
		// only beside the nearest folder that tells it apart, spelled just before it
		// (a path literal or a path.join argument list).
		if ((basenameCounts().get(base) || 0) < 2) return true;
		// A test kept beside its module is named by the path its runner knows.
		const folder = path.posix
			.dirname(runnerPath(file))
			.split('/')
			.reverse()
			.find((name) => !LAYER_FOLDER_NAMES.has(name));
		if (folder === undefined) return false;
		for (let at = text.indexOf(base); at >= 0; at = text.indexOf(base, at + 1))
			if (text.slice(Math.max(0, at - FOLDER_PROXIMITY), at).includes(folder)) return true;
		return false;
	}
	const stem = identifyingStem(file);
	if (stem === null) return false;
	const escaped = stem.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	return new RegExp(`(?:^|[^A-Za-z0-9_])${escaped}(?:[^A-Za-z0-9_]|$)`).test(text);
}

/**
 * Indexes texts by the distinct name runs they hold.
 * @param {string[]} texts Source texts.
 * @returns {(needle: string) => number[]} The texts holding a run that contains
 *   the needle, in order.
 */
function indexRuns(texts) {
	const textsOfRun = new Map();
	texts.forEach((text, index) => {
		for (const [run] of text.matchAll(NAME_RUN)) {
			const known = textsOfRun.get(run);
			if (!known) textsOfRun.set(run, [index]);
			else if (known.at(-1) !== index) known.push(index);
		}
	});
	const runs = [...textsOfRun.keys()];
	const joined = `\n${runs.join('\n')}\n`;
	return (needle) => {
		const found = new Set();
		for (let at = joined.indexOf(needle); at >= 0; ) {
			const end = joined.indexOf('\n', at);
			const run = joined.slice(joined.lastIndexOf('\n', at) + 1, end);
			for (const index of textsOfRun.get(run)) found.add(index);
			at = joined.indexOf(needle, end);
		}
		return [...found].sort((a, b) => a - b);
	};
}

/**
 * Finds the texts naming a file, exhaustively for a few files and through an
 * index once there are many.
 * @param {string[]} texts Source texts.
 * @param {() => Map<string, number>} basenameCounts Tracked files per basename.
 * @param {number} [before] Exhaustive searches before the index is built.
 * @returns {(file: string) => number[]} Positions of the naming texts, in order.
 */
function createNameSearch(texts, basenameCounts, before = SEARCHES_BEFORE_INDEX) {
	const answers = new Map();
	let candidates = null;
	const search = (file) => {
		// Every text that names the file holds its stem when that identifies it
		// (the basename contains the stem), else its basename.
		const needle = identifyingStem(file) ?? path.posix.basename(file);
		const indexed = INDEXABLE.test(needle) && answers.size >= before;
		if (indexed) candidates ??= indexRuns(texts);
		const asked = indexed ? candidates(needle) : texts.keys();
		return [...asked].filter((index) => namesFile(texts[index], file, basenameCounts));
	};
	return (file) => {
		if (!answers.has(file)) answers.set(file, search(file));
		return answers.get(file);
	};
}

module.exports = { createNameSearch };
