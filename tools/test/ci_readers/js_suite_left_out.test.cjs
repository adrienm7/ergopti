// tools/test/ci_readers/js_suite_left_out.test.cjs

/**
 * ==============================================================================
 * MODULE: Checks Another System Runs Tests
 * DESCRIPTION:
 * run-js-suite.cjs --checks left out the checks of another system without a word, and said
 * « All 0 JS checks passed » when none of them was for this one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const { loadInventory } = require('../lib/js-feature-inventory.cjs');

const ROOT = path.resolve(__dirname, '..', '..', '..');
const { checks } = loadInventory(ROOT);
const foreign = checks.find(({ platforms }) => platforms && !platforms.includes(process.platform));
const QUICK = 'js-scratch-copies';

/** Runs some checks with a temporary folder of their own. */
function run(t, ids) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-left-out-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	return spawnSync(
		process.execPath,
		[path.join(ROOT, 'tools/test/run-js-suite.cjs'), `--checks=${ids.join(',')}`],
		{ encoding: 'utf8', env: { ...process.env, RUNNER_TEMP: folder } }
	);
}
const LEFT_OUT = `  NOT EXECUTED on this host — ${foreign.name} (runs on ${foreign.platforms.join(', ')})`;

test('a check of another system is named beside those that ran', (t) => {
	const { status, stdout } = run(t, [QUICK, foreign.id]);
	assert.equal(status, 0, stdout);
	assert.ok(stdout.split('\n').includes(LEFT_OUT), stdout);
	assert.match(stdout, /All 1 JS check\(s\) passed\./);
});

test('no check is said to have passed when none ran', (t) => {
	const { status, stdout } = run(t, [foreign.id]);
	assert.equal(status, 0);
	assert.ok(stdout.split('\n').includes(LEFT_OUT), stdout);
	assert.match(stdout, /No JS check ran on this host\./);
	assert.doesNotMatch(stdout, /passed/);
});
