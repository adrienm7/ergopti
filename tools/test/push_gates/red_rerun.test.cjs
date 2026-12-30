// tools/test/push_gates/red_rerun.test.cjs

/**
 * ==============================================================================
 * MODULE: Re-Run Of A Red Check Tests
 * DESCRIPTION:
 * A red JS check is excused when it passes alone. These hold the two ways a run
 * that stopped before its end once excused what it never ran: a re-run that died
 * before the check, and a first run that died after its first red.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const childProcess = require('node:child_process');
const { test } = require('node:test');

// Before verify-change is loaded: it keeps the function it starts npm with.
const startProcess = childProcess.spawnSync;
let npm = null;
childProcess.spawnSync = (command, ...rest) =>
	command === 'npm' ? npm(...rest) : startProcess(command, ...rest);
const { judgeRed } = require('../verify-change.cjs');

const ID = 'quiet-grep-pipes';
const NEXT = 'js-feature-inventory';
const passed = (id) => ({ type: 'result', check_id: id, status: 'PASS' });
const failed = (id) => ({ type: 'result', check_id: id, status: 'FAIL' });
const END = { type: 'complete' };

/** Writes the journal of a runner as run-js-suite.cjs does. */
function journalOf(folder, rows) {
	const own = path.join(folder, 'ergopti-js-suite-x');
	fs.mkdirSync(own);
	fs.writeFileSync(
		path.join(own, 'timings.ndjson'),
		rows.map((row) => `${JSON.stringify(row)}\n`).join('')
	);
	return folder;
}

/** Judges a red run whose checks are green on the base; `again` is what the re-run does. */
function judge(t, rows, again) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-red-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	t.mock.method(console, 'log', () => {});
	const asked = [];
	npm = (args, options) => {
		asked.push(args);
		journalOf(options.env.RUNNER_TEMP, again.rows);
		return { status: again.status };
	};
	const judged = judgeRed(
		'js',
		{},
		{ status: 1, journal: journalOf(folder, rows) },
		{ js: () => ({}), changedFiles: () => [] }
	);
	return { judged, asked };
}

test('a red that passes alone in a whole re-run is excused', (t) => {
	const { judged, asked } = judge(t, [failed(ID), END], { status: 0, rows: [passed(ID), END] });
	assert.match(judged.preExisting, /passed when re-run alone: quiet-grep-pipes/);
	assert.deepEqual(asked, [['run', 'test:js', '--', `--checks=${ID}`]]);
});

test('a re-run that died before the check excuses nothing', (t) => {
	for (const again of [
		{ status: 1, rows: [] },
		{ status: 0, rows: [] },
		{ status: null, rows: [{ type: 'start', check_id: ID }] }
	])
		assert.equal(judge(t, [failed(ID), END], again).judged.preExisting, undefined);
	const second = judge(t, [failed(ID), failed(NEXT), END], { status: 1, rows: [passed(ID)] });
	assert.equal(second.judged.preExisting, undefined, 'the check after it never started');
	assert.equal(second.judged.status, 1);
});

test('a run that died after its first red leaves checks unrun: it blocks', (t) => {
	const cut = judge(t, [failed(ID)], { status: 0, rows: [passed(ID), END] });
	assert.equal(cut.judged.preExisting, undefined);
	assert.equal(cut.judged.status, 1);
	assert.deepEqual(cut.asked, [], 'nothing it says is compared');
});
