// src/coverage.cjs

/**
 * ==============================================================================
 * MODULE: Entries Of The Record Of Reads
 * DESCRIPTION:
 * The three shapes of an entry (one file, a folder and an extension, a name in any
 * folder) and which of them cover a file.
 *
 * FEATURES & RATIONALE:
 * 1. A folder stands for all below it, so a new file there is one its readers
 *    will read; `*.md` alone stands for the root.
 * 2. A file of one name in every folder (each module's manifest) is said once.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

/** Whether an entry of the record is a folder and an extension, not one file. */
const isPattern = (entry) => path.posix.basename(entry).startsWith('*.');
/** The entry of a check that reads the files of one name in every folder. */
const everywhere = (name) => `**/${name}`;
/** Whether an entry of the record is a file name, in any folder. */
const isName = (entry) => entry.startsWith('**/');

/**
 * What a list of files and folder patterns covers, with the owners of each entry.
 * `*.md` stands for the root alone; any other folder counts with all below it.
 */
class Coverage {
	#owners = new Map();
	#expand;

	/**
	 * @param {(entry: string) => string} [expand] Turns an entry into a path, for a
	 *   repository whose record names its folders by an identifier.
	 */
	constructor(expand = (entry) => entry) {
		this.#expand = expand;
	}

	/**
	 * Adds one entry of the record.
	 * @param {string} entry A path, a folder with an extension, or everywhere(name).
	 * @param {string} [owner] The check that reads it.
	 */
	add(entry, owner) {
		const key = this.#expand(entry);
		if (!this.#owners.has(key)) this.#owners.set(key, new Set());
		this.#owners.get(key).add(owner);
	}

	/**
	 * The owners of every entry that covers a file, or null when none does.
	 * @param {string} file Repo-relative path.
	 * @returns {Set<string>|null}
	 */
	ownersOf(file) {
		const extension = path.posix.extname(file);
		const keys = [file, everywhere(path.posix.basename(file))];
		if (extension && !file.includes('/')) keys.push(`*${extension}`);
		else if (extension)
			for (const folder of foldersAbove(file)) keys.push(`${folder}/*${extension}`);
		const found = keys.filter((key) => this.#owners.has(key));
		if (found.length === 0) return null;
		return new Set(found.flatMap((key) => [...this.#owners.get(key)]));
	}
}

/**
 * Every folder above a file, the nearest first, the root left out.
 * @param {string} file Repo-relative path.
 * @returns {string[]}
 */
function foldersAbove(file) {
	const folders = [];
	for (let at = path.posix.dirname(file); at !== '.'; at = path.posix.dirname(at)) folders.push(at);
	return folders;
}

/** A file's own folder and extension, as the record lists the folders it knew. */
const placeOf = (file) => `${path.posix.dirname(file)}/*${path.posix.extname(file)}`;

module.exports = { Coverage, everywhere, foldersAbove, isName, isPattern, placeOf };
