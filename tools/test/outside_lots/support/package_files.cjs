// tools/test/outside_lots/support/package_files.cjs

/**
 * ==============================================================================
 * MODULE: Package Files
 * DESCRIPTION:
 * Loads the entry of a package whose data are the ones a test gives it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../../lib/repo-paths.cjs');

// The folder of the sources, in every package.
const SOURCES = 'src';
const at = (...names) => repoPaths.abs('packages', ...names);

/**
 * Loads an entry whose package holds these files and no other.
 * @param {string} folder The package, by its place among them.
 * @param {string} entry Its entry, below its sources.
 * @param {Record<string, any>} files Texts, or values written as JSON.
 * @param {(entry: object, reads: string[]) => void} act
 */
function withFiles(folder, entry, files, act) {
	const file = at(folder, SOURCES, entry);
	const { readFileSync, existsSync } = fs;
	const kept = require.cache[file];
	const reads = [];
	const own = (name) => {
		const place = path.relative(at(folder), String(name)).split(path.sep).join('/');
		return place.split('/')[0] === SOURCES || place.startsWith('..') ? null : place;
	};
	delete require.cache[file];
	fs.existsSync = (name) => (own(name) === null ? existsSync(name) : own(name) in files);
	fs.readFileSync = (name, ...rest) => {
		const place = own(name);
		if (place === null) return readFileSync(name, ...rest);
		assert.ok(place in files, `${place} is read`);
		reads.push(place);
		const text = typeof files[place] === 'string' ? files[place] : JSON.stringify(files[place]);
		// As the real one: bytes, unless an encoding is asked for.
		return rest[0] ? text : Buffer.from(text);
	};
	try {
		act(require(file), reads);
	} finally {
		Object.assign(fs, { readFileSync, existsSync });
		delete require.cache[file];
		if (kept) require.cache[file] = kept;
	}
}

module.exports = { at, withFiles };
