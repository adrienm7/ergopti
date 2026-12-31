// tools/lib/modules/path-moves.cjs

/**
 * ==============================================================================
 * MODULE: File Move Plan
 * DESCRIPTION:
 * Which file goes where when a crowded folder is split, or when a branch follows
 * a range that moved files: from a map kept by hand, or from Git's own renames.
 * Nothing here reads or writes the repository, so test-split-folder.cjs holds each
 * rule on invented trees.
 * ==============================================================================
 */

'use strict';

const posix = require('node:path').posix;
const { globToRegExp } = require('../quality/literal-ratchet.cjs');

/** The last segment of a row that moves a folder with everything below it. */
const TREE = '**';

/**
 * Reads the rows of a move map.
 * @param {string} text Its content; blank lines and lines opened by # are skipped.
 * @returns {{from: string, to: string}[]} The rows, in order.
 * @throws {Error} On a malformed row or a path given twice.
 */
function parseMap(text) {
	const rows = [];
	const seen = new Set();
	for (const [index, line] of text.split('\n').entries()) {
		if (!line.trim() || line.startsWith('#')) continue;
		const cells = line.split('\t');
		const [from, to] = cells;
		const at = `line ${index + 1}`;
		if (cells.length !== 2 || !from || !to)
			throw new Error(`${at}: expected "old path<TAB>new path".`);
		if (seen.has(from)) throw new Error(`${at}: ${from} is given twice.`);
		seen.add(from);
		const isTree = posix.basename(from) === TREE;
		if (posix.dirname(from).includes('*') || (!isTree && from.split('*').length > 2))
			throw new Error(`${at}: one * at most, in the last segment.`);
		if (from.includes('*') !== to.endsWith('/'))
			throw new Error(`${at}: a * row, and only a * row, goes to a folder ending in "/".`);
		rows.push({ from, to });
	}
	return rows;
}

/**
 * Old to new, for every file a row names or its `*` takes.
 * @param {{from: string, to: string}[]} rows The map.
 * @param {string[]} tracked Repository-relative tracked files.
 * @returns {Map<string, string>}
 */
function placesOf(rows, tracked) {
	const exact = rows.filter((row) => !row.from.includes('*'));
	const isTree = ({ from }) => posix.basename(from) === TREE;
	const trees = rows.filter(isTree).map(({ from, to }) => ({ dir: `${posix.dirname(from)}/`, to }));
	const globs = rows
		.filter((row) => row.from.includes('*') && !isTree(row))
		.map((row) => ({ ...row, dir: posix.dirname(row.from), re: globToRegExp(row.from) }));
	const places = new Map(exact.map((row) => [row.from, row.to]));
	for (const file of tracked) {
		if (places.has(file)) continue;
		const row = globs.find(({ dir, re }) => posix.dirname(file) === dir && re.test(file));
		if (row) places.set(file, row.to + posix.basename(file));
		const tree = !row && trees.find(({ dir }) => file.startsWith(dir));
		if (tree) places.set(file, tree.to + file.slice(tree.dir.length));
	}
	// A file moved earlier by a * row keeps its old name known to late references.
	for (const { from, to, re } of globs)
		for (const file of tracked) {
			if (`${posix.dirname(file)}/` !== to) continue;
			const old = `${posix.dirname(from)}/${posix.basename(file)}`;
			if (re.test(old) && !places.has(old)) places.set(old, file);
		}
	return places;
}

/**
 * The place of every file the map moves, tracked or already moved.
 * @param {{from: string, to: string}[]} rows The map.
 * @param {string[]} tracked Repository-relative tracked files.
 * @returns {{places: Map<string, string>, moves: {from: string, to: string}[], gone: string[]}}
 *   `places` gives old to new for the references; `moves` the files still to move;
 *   `gone` the rows whose file is at neither place, removed since the split.
 * @throws {Error} When two files take one place, or a file sits at both places.
 */
function planSplit(rows, tracked) {
	const present = new Set(tracked);
	const places = placesOf(rows, tracked);
	const owners = new Map();
	const moves = [];
	const gone = [];
	for (const [from, to] of places) {
		if (owners.has(to)) throw new Error(`${from} and ${owners.get(to)} both go to ${to}.`);
		owners.set(to, from);
		if (!present.has(from)) {
			if (!present.has(to)) gone.push(from);
			continue;
		}
		if (present.has(to)) throw new Error(`${from} and ${to} both exist: merge them by hand.`);
		moves.push({ from, to });
	}
	return { places, moves, gone };
}

/**
 * The folder pairs of a rename, the deepest first: a/b/c.x that became z/b/c.x says
 * that a/b became z/b, and a became z.
 * @param {{from: string, to: string}} rename
 * @returns {[string, string][]}
 */
function folderPairs({ from, to }) {
	const pairs = [];
	let [old, now] = [posix.dirname(from), posix.dirname(to)];
	for (;;) {
		pairs.push([old, now]);
		if (old === '.' || now === '.' || posix.basename(old) !== posix.basename(now)) return pairs;
		[old, now] = [posix.dirname(old), posix.dirname(now)];
	}
}

/**
 * The map of a range that moved files, for a tree merged with it. A file the range
 * does not know is one the branch added: it follows its neighbors, by the deepest
 * folder that moved. Neighbors that went to several folders say nothing.
 * @param {{from: string, to: string}[]} renames The renames of the range.
 * @param {string[]} late Files of the merged tree that the range's tip lacks.
 * @param {(file: string) => boolean} isTaken True for a path that holds a file.
 * @returns {{rows: {from: string, to: string}[], unplaced: {file: string, folders: string[]}[]}}
 */
function rowsOfRange(renames, late, isTaken) {
	const went = new Map();
	for (const rename of renames)
		for (const [old, now] of folderPairs(rename)) {
			if (!went.has(old)) went.set(old, new Set());
			went.get(old).add(now);
		}
	const rows = [...renames];
	const unplaced = [];
	for (const file of late) {
		let old = posix.dirname(file);
		while (old !== '.' && !went.has(old)) old = posix.dirname(old);
		if (old === '.') continue;
		const folders = [...went.get(old)].sort();
		const to = folders[0] + file.slice(old.length);
		if (folders.length > 1 || isTaken(to)) unplaced.push({ file, folders });
		else rows.push({ from: file, to });
	}
	return { rows, unplaced };
}

module.exports = { parseMap, planSplit, rowsOfRange };
