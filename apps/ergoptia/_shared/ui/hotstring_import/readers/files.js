// _shared/ui/hotstring_import/readers/files.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Files of a Source
 * DESCRIPTION:
 * Builds a source from what the user handed in: one file, the entries of an
 * archive, or the files of a dropped folder.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * A file as the readers see it: its path, its bytes and its text on demand.
	 * @param {string} path - The path inside its source ('/'-separated).
	 * @param {Uint8Array} bytes - The bytes.
	 * @returns {Object} The file.
	 */
	function makeFile(path, bytes) {
		let decoded = null;
		const name = path.split('/').pop();
		const dot = name.lastIndexOf('.');
		return {
			path,
			name,
			extension: dot > 0 ? name.slice(dot + 1).toLowerCase() : '',
			bytes,
			get text() {
				if (!decoded) decoded = parts.decodeText(bytes);
				return decoded.text;
			},
			get replaced() {
				if (!decoded) decoded = parts.decodeText(bytes);
				return decoded.replaced;
			}
		};
	}

	/**
	 * Builds a source from what the user handed in: one file, the entries of
	 * an archive, or the files of a dropped folder.
	 * @param {string} name - What the user chose (a file or folder name).
	 * @param {Array<{path: string, bytes: Uint8Array}>} entries - Its files.
	 * @returns {Object} The source { name, files }.
	 */
	function makeSource(name, entries) {
		const files = [];
		for (const entry of entries) {
			if (entries.length === 1 && parts.isZip(entry.bytes)) {
				const unzipped = parts.deps.zip().unzipSync(entry.bytes);
				for (const inner of Object.keys(unzipped).sort()) {
					if (inner.endsWith('/') || inner.startsWith('__MACOSX/')) continue;
					files.push(makeFile(inner, unzipped[inner]));
				}
			} else files.push(makeFile(entry.path, entry.bytes));
		}
		return { name, files };
	}

	Object.assign(parts, { makeSource });
})(HOTSTRING_IMPORT_PARTS);
