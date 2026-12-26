// tools/test/test-lib-load-cjs-module.cjs

/**
 * ==============================================================================
 * MODULE: CommonJS Loader Test
 * DESCRIPTION:
 * Loads planted .js files a type: module package would read as empty, and refuses the
 * ones that export nothing.
 *
 * ROOT CAUSE ENCODED:
 * An empty module read as {} turned a corpus gate into a check of nothing at all.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-cjs-'));
try {
	const plant = (text) => {
		const file = path.join(folder, 'planted.js');
		fs.writeFileSync(file, text);
		return file;
	};
	assert.deepEqual(loadCjsModule(plant('module.exports = { a: 1 };')), { a: 1 });
	assert.deepEqual(loadCjsModule(plant('exports.b = 2;')), { b: 2 });
	assert.deepEqual(loadCjsModule(plant('module.exports = ["x"];')), ['x']);
	const file = plant(
		'module.exports = { __filename, __dirname, same: module.exports === exports, sep: require("path").sep, é: "é" };'
	);
	assert.deepEqual(loadCjsModule(file), {
		__filename: file,
		__dirname: folder,
		same: true,
		sep: path.sep,
		é: 'é'
	});
	for (const text of ['', 'const a = 1;', 'module.exports = {};', 'module.exports = null;'])
		assert.throws(() => loadCjsModule(plant(text)), /planted\.js exported nothing/, text);
	assert.throws(() => loadCjsModule(plant('throw new Error("inside")')), /^Error: inside$/);
	assert.throws(() => loadCjsModule(path.join(folder, 'absent.js')), /no such file: .*absent\.js/);
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}
console.log('[OK] CommonJS loader: the exports as written, or a refusal.');
