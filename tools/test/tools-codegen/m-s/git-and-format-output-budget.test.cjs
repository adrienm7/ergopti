// tools/test/tools-codegen/m-s/git-and-format-output-budget.test.cjs

/**
 * ==============================================================================
 * MODULE: Child Process Output Budget
 * DESCRIPTION:
 * The generators read a child's output up to 64 MiB and refuse more, instead of
 * keeping a truncated text. The child here is real and prints exactly the size
 * asked, under the options the generator passed.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const os = require('node:os');
const { load } = require('../helpers/memory-sandbox.cjs');

const BUDGET = 64 * 1024 * 1024;

/** A child_process whose every command prints `size` characters. */
const printing = (size) => ({
	execFileSync: (_command, _args, options) =>
		execFileSync(process.execPath, ['-e', `process.stdout.write('x'.repeat(${size}))`], options)
});

const history = (size) => {
	const child = printing(size);
	return load('site/codegen-site-history.cjs', {
		modules: { 'node:child_process': child, child_process: child }
	}).exports;
};

const parity = (size) => {
	const child = printing(size);
	return load('settings/codegen-platform-parity.cjs', {
		modules: { 'node:child_process': child, child_process: child }
	}).exports;
};

test('a Git listing of 64 MiB is read, one byte more is refused', () => {
	assert.deepEqual(history(BUDGET).releases(os.tmpdir()), []);
	assert.throws(() => history(BUDGET + 1).releases(os.tmpdir()), { code: 'ENOBUFS' });
});

test('a formatted table of 64 MiB is read, one byte more is refused', () => {
	assert.equal(parity(BUDGET).format('').length, BUDGET);
	assert.throws(() => parity(BUDGET + 1).format(''), { code: 'ENOBUFS' });
});
