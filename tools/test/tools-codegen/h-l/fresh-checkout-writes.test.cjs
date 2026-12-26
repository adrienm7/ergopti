// tools/test/tools-codegen/h-l/fresh-checkout-writes.test.cjs

/**
 * ==============================================================================
 * MODULE: Generators On A Missing Output Folder
 * DESCRIPTION:
 * An output folder that does not exist yet must be created before the file is
 * written: the file system here refuses a write into a folder never made.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { load } = require('../helpers/memory-sandbox.cjs');

/** Reads the repository, but holds no output folder until one is made. */
function emptyCheckout() {
	const made = new Set();
	const written = new Map();
	return {
		written,
		fs: {
			readFileSync: fs.readFileSync,
			readdirSync: fs.readdirSync,
			existsSync: fs.existsSync,
			mkdirSync(dir, options) {
				assert.equal(options?.recursive, true, dir);
				made.add(dir);
			},
			writeFileSync(file, content) {
				if (!made.has(path.dirname(file)))
					throw Object.assign(new Error(`ENOENT: ${file}`), { code: 'ENOENT' });
				written.set(file, String(content));
			}
		}
	};
}

for (const script of [
	'actions/codegen-gesture-emit-actions-hs.cjs',
	'layouts/codegen-key-legend-js.cjs'
]) {
	test(`${script} makes its output folder before writing`, () => {
		const disk = emptyCheckout();
		const run = load(script, { main: true, modules: { fs: disk.fs, 'node:fs': disk.fs } });
		assert.equal(run.exit, null, run.errors.join('\n'));
		assert.equal(disk.written.size, 1);
	});
}
