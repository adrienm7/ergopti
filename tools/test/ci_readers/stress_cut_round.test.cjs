// tools/test/ci_readers/stress_cut_round.test.cjs

/**
 * ==============================================================================
 * MODULE: Cut Stress Round Tests
 * DESCRIPTION:
 * stress-tests.cjs runs the JavaScript checks in rounds. A round whose runner died before it
 * started every check counted as a whole green one.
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
const QUICK = 'js-scratch-copies';
// It starts once every other check has ended, so a runner can die between the two.
const ALONE = checks.find(
	({ exclusive, platforms }) => exclusive && (!platforms || platforms.includes(process.platform))
).id;

/** Runs one round over some checks, the runner ending as soon as `dies` says. */
function stress(t, ids, dies = 'false') {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-cut-round-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const list = path.join(folder, 'checks.txt');
	fs.writeFileSync(list, `${ids.join('\n')}\n`);
	const cut = path.join(folder, 'cut.cjs');
	fs.writeFileSync(
		cut,
		`if (/run-js-suite\\.cjs$/.test(process.argv[1] || '')) {
			const fs = require('node:fs');
			const append = fs.appendFileSync;
			fs.appendFileSync = (file, text, ...rest) => {
				append(file, text, ...rest);
				if (${dies}) process.exit(0);
			};
		}\n`
	);
	return spawnSync(
		process.execPath,
		[
			path.join(ROOT, 'tools/test/stress-tests.cjs'),
			...['--suite=js', '--rounds=1', '--seed=3', '--conditions=none', `--files=${list}`]
		],
		{ encoding: 'utf8', env: { ...process.env, NODE_OPTIONS: `--require=${cut}` } }
	);
}

test('a whole round is green', (t) => {
	const { status, stdout, stderr } = stress(t, [QUICK]);
	assert.equal(status, 0, stdout + stderr);
	assert.match(stdout, /^round 1\/1 \(order only\): 1 files, 0 red, /m);
	assert.match(stdout, /Every test gave the same green answer in every round\./);
});

test('a round that left a check out is refused, and the check named', (t) => {
	const { status, stdout, stderr } = stress(t, [QUICK, ALONE], `/"type":"result"/.test(text)`);
	assert.equal(status, 2, stdout + stderr);
	assert.ok(stderr.includes(`round 1 did not run whole: ${ALONE} never ran`), stderr);
	assert.doesNotMatch(stdout, /Every test gave/);
});
