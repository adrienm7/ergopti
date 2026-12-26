// tools/test/tools-codegen/h-l/log-export-run.test.cjs

/**
 * ==============================================================================
 * MODULE: Generators of h to l in a Fresh Checkout
 * DESCRIPTION:
 * A generator whose output folder does not exist yet creates it, and names what
 * it wrote: the log-export data by its repository path.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { ROOT, load } = require('../helpers/memory-sandbox.cjs');
const { freshOutputFs } = require('../helpers/fresh-output-fs.cjs');

/** Runs a generator as the entry point, in a checkout without its output folders. */
function fresh(script) {
	const target = freshOutputFs();
	const run = load(script, { main: true, modules: target.modules });
	assert.equal(run.exit, null, run.errors.join('\n'));
	return { ...run, writes: target.writes };
}

test('the log-export data is created and each file named from the repository root', () => {
	const run = fresh('metrics/codegen-log-export.cjs');
	const names = [...run.writes.keys()].map((file) =>
		path.relative(ROOT, file).split(path.sep).join('/')
	);
	assert.equal(names.length, 2);
	assert.deepEqual(
		run.logs.slice(0, names.length),
		names.map((name) => `  wrote ${name}`)
	);
});

test('the DLL writer wrapper is created and announced', () => {
	const run = fresh('layouts/codegen-layout-editor-kbd-dll-js.cjs');
	assert.deepEqual(run.logs, [
		'codegen:layout-editor-kbd-dll:js — wrapping the DLL writer for the layout editor…',
		`codegen:layout-editor-kbd-dll:js — wrote ${run.exports.OUT_PATH}`
	]);
});

test('the installer stub build is announced', () => {
	const run = load('layouts/codegen-kbd-setup-stub-js.cjs', { main: true });
	assert.equal(
		run.logs[0],
		'codegen:kbd-setup-stub:js — building the generic Windows layout installer…'
	);
});

test('the composer corpus compilation is announced', () => {
	const run = load('layouts/codegen-layout-composer-corpus.cjs', { main: true });
	assert.equal(run.logs[0], 'codegen:layout-composer-corpus — compiling the corpus composition…');
});
