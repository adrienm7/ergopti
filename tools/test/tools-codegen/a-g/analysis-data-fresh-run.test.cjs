// tools/test/tools-codegen/a-g/analysis-data-fresh-run.test.cjs

/**
 * ==============================================================================
 * MODULE: Generators of a to g in a Fresh Checkout
 * DESCRIPTION:
 * A generator whose output folder does not exist yet creates it, and says what
 * it is doing and where it wrote.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { freshOutputFs } = require('../helpers/fresh-output-fs.cjs');

test('the analysis data is written into a new folder, and announced', () => {
	const fresh = freshOutputFs();
	// The corpus counts take minutes and are not what is under test.
	const counted = { tables: { chars: { a: 2 }, bigrams: {}, trigrams: {}, references: {} } };
	const run = load('layouts/codegen-layout-analysis-data-js.cjs', {
		main: true,
		modules: { ...fresh.modules, '../../lib/host/derived-cache.cjs': { derived: () => counted } }
	});
	assert.ok(fresh.writes.has(run.exports.OUT_PATH));
	assert.deepEqual(run.logs, [
		'codegen:layout-analysis-data:js — generating the layout analysis data…',
		`codegen:layout-analysis-data:js — wrote ${run.exports.OUT_PATH}`
	]);
});

test('the function words reach output folders that do not exist yet', () => {
	const fresh = freshOutputFs();
	load('hotstrings/codegen-function-words.cjs', { main: true, modules: fresh.modules });
	assert.equal(fresh.writes.size, 2);
});

test('the file-system port table is announced', () => {
	const run = load('app/codegen-file-system-ports.cjs', { main: true });
	assert.deepEqual(run.logs, ['[OK] Generated the Windows file-system port table.']);
});
