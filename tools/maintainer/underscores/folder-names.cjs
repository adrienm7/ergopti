// tools/maintainer/underscores/folder-names.cjs

/**
 * ==============================================================================
 * MODULE: Folder Names We Replace
 * DESCRIPTION:
 * Renames each folder that has a name this repository no longer gives, such as
 * `shared`, and every path that leads into one. Such a name is an everyday word too,
 * so a path is rewritten only when it resolves to a renamed folder.
 * ==============================================================================
 */

'use strict';

const { posix } = require('node:path');

/** A path with a slash, whatever its separators: `{app}/src/shared`, `src\\shared\\a.js`. A long
 * line of data has none, and is read once: a match starts where a word does. */
const PATH = /(?<![\w.@${}-])[\w.@${}-]+(?:(?:\/|\\+)[\w.@${}*-]+)+/g;
const SEPARATORS = /(\/|\\+)/;
/** What an expression opens a path with, which only the program that runs it knows. */
const EXPRESSION = /^\$\{?[\w.]+\}?$/;

/**
 * The new path of each file under a folder with such a name.
 * @param {string[]} tracked Every tracked file.
 * @param {{from: string, to: string}[]} names The names to replace.
 * @param {(file: string) => boolean} isKept Whether a file is an archive.
 * @returns {{moves: Map<string, string>, folders: Set<string>}} Files old to new, and the former
 *   paths of the renamed folders.
 * @throws {Error} When a file already has the new path.
 */
function folderMoves(tracked, names, isKept) {
	const wanted = new Map(names.map(({ from, to }) => [from, to]));
	const taken = new Set(tracked);
	const [moves, folders] = [new Map(), new Set()];
	for (const file of tracked) {
		if (isKept(file)) continue;
		const parts = file.split('/');
		const now = parts.map((part, at) => {
			if (at === parts.length - 1 || !wanted.has(part)) return part;
			folders.add(parts.slice(0, at + 1).join('/'));
			return wanted.get(part);
		});
		const to = now.join('/');
		if (to === file) continue;
		if (taken.has(to)) throw new Error(`${file} would replace ${to}.`);
		moves.set(file, to);
	}
	return { moves, folders };
}

/** The paths from the root that a written path may mean, by the file that holds it. */
function meanings(parts, file, ids) {
	const [first, ...rest] = parts;
	const id = /^\{([\w.]+)\}$/.exec(first)?.[1];
	if (id !== undefined && Object.hasOwn(ids, id)) return [[...ids[id].split('/'), ...rest]];
	const own = EXPRESSION.test(first) ? rest : parts;
	const found = [parts];
	for (let at = posix.dirname(file); at !== '.'; at = posix.dirname(at))
		found.push(posix.join(at, ...own).split('/'));
	return found;
}

/** Whether each part of a written path is in this order in a path, and its file last. */
function isShortFor(parts, file) {
	const whole = file.split('/');
	if (whole.at(-1) !== parts.at(-1)) return false;
	let from = 0;
	return parts.every((part) => {
		from = whole.indexOf(part, from) + 1;
		return from > 0;
	});
}

/**
 * A text whose paths lead to the renamed folders. A table may leave folders out of the path
 * of a file, `ios/shared/Look.swift`: it is followed when one moved file has these parts.
 * @param {string} text
 * @param {string} file The former path of the file that holds it.
 * @param {{folders: Set<string>, moved?: string[], names: {from: string, to: string}[], ids: Record<string, string>}} known
 *   What folderMoves() found, the former paths of the moved files, the names, and the path
 *   ids with their former folders.
 * @returns {string}
 */
function renameFolders(text, file, { folders, moved = [], names, ids }) {
	const wanted = new Map(names.map(({ from, to }) => [from, to]));
	if (![...wanted.keys()].some((name) => text.includes(name))) return text;
	return text.replace(PATH, (written) => {
		const pieces = written.split(SEPARATORS);
		const parts = pieces.filter((_, at) => at % 2 === 0);
		if (!parts.some((part) => wanted.has(part))) return written;
		const possible = meanings(parts, file, ids);
		const isShort =
			/\.\w+$/.test(parts.at(-1)) && moved.filter((path) => isShortFor(parts, path)).length === 1;
		const leads = (at) =>
			isShort ||
			possible.some((path) =>
				folders.has(path.slice(0, path.length - (parts.length - 1 - at)).join('/'))
			);
		return pieces
			.map((piece, at) =>
				at % 2 === 0 && wanted.has(piece) && leads(at / 2) ? wanted.get(piece) : piece
			)
			.join('');
	});
}

module.exports = { folderMoves, renameFolders };
