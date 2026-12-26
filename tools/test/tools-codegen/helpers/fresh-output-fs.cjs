// tools/test/tools-codegen/helpers/fresh-output-fs.cjs

/**
 * ==============================================================================
 * MODULE: Fresh Checkout File System
 * DESCRIPTION:
 * A file system for running a generator as in a checkout that holds none of its
 * output folders yet: reads come from the repository, writes stay in memory and
 * fail, as the real call does, until their folder has been created.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/**
 * @returns {{modules: object, writes: Map<string, string>}} The `modules` option
 * of memory-sandbox `load`, and what the run wrote.
 */
function freshOutputFs() {
	const made = new Set();
	const writes = new Map();
	const stub = {
		...fs,
		mkdirSync(dir, options) {
			if (!options || !options.recursive) throw new Error(`EEXIST: ${dir}`);
			for (let at = dir; !made.has(at); at = path.dirname(at)) made.add(at);
		},
		writeFileSync(file, content) {
			if (!made.has(path.dirname(file)))
				throw Object.assign(new Error(`ENOENT: ${file}`), { code: 'ENOENT' });
			writes.set(file, String(content));
		}
	};
	return { modules: { fs: stub, 'node:fs': stub }, writes };
}

module.exports = { freshOutputFs };
