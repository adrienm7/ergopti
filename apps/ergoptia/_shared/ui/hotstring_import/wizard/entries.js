// _shared/ui/hotstring_import/wizard/entries.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Files of a Folder
 * DESCRIPTION:
 * Reads the files of a dropped entry or of a picker, with their paths below
 * the folder they come from.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS */
(function (parts) {
	'use strict';

	/** One file as a source entry, under its path in the source. */
	async function readFile(file, relative) {
		return { path: relative, bytes: new Uint8Array(await file.arrayBuffer()) };
	}

	/**
	 * Reads a dropped entry into source entries, paths relative to the
	 * dropped folder (a dropped file is its own name).
	 * @param {FileSystemEntry} entry - The entry.
	 * @param {string} relative - Its path below the dropped folder ('' for the root).
	 * @returns {Promise<Array<{path: string, bytes: Uint8Array}>>} Its files.
	 */
	async function readEntry(entry, relative) {
		if (entry.isFile) {
			const file = await new Promise((resolve, reject) => entry.file(resolve, reject));
			return [await readFile(file, relative || entry.name)];
		}
		const reader = entry.createReader();
		const children = [];
		for (;;) {
			const batch = await new Promise((resolve, reject) => reader.readEntries(resolve, reject));
			if (!batch.length) break;
			children.push(...batch);
		}
		const result = [];
		for (const child of children.sort((a, b) => (a.name < b.name ? -1 : 1)))
			result.push(...(await readEntry(child, relative ? `${relative}/${child.name}` : child.name)));
		return result;
	}

	Object.assign(parts, { readFile, readEntry });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
