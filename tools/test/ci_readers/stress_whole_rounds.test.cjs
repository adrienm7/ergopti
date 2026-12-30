// tools/test/ci_readers/stress_whole_rounds.test.cjs

/**
 * ==============================================================================
 * MODULE: Whole Stress Rounds Tests
 * DESCRIPTION:
 * A round of stress-tests.cjs counts only when its suite ended as its results say, over at
 * least one test, and under the conditions it is named after.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { planRounds } = require('../lib/stress-plan.cjs');

const COMMAND = path.join(__dirname, '..', 'stress-tests.cjs');
const PLANT = path.join(__dirname, 'support', 'planted_stress.cjs');
const WINDOWS = {
	tests: [{ file: 'a.ahk' }],
	unlisted: [],
	stale: [],
	loadFailures: [],
	notRun: []
};
const RED = [{ file: 'a.ahk', test: 'types', detail: 'why' }];
const linux = { skip: process.platform === 'win32' };

/** Runs one round over a planted host. */
function stress(t, args, plan, list = null) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-whole-rounds-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const file = path.join(folder, 'list.txt');
	if (list !== null) fs.writeFileSync(file, list);
	const run = childProcess.spawnSync(
		process.execPath,
		[
			'--require',
			PLANT,
			COMMAND,
			'--rounds=1',
			...args,
			...(list === null ? [] : [`--files=${file}`])
		],
		{
			encoding: 'utf8',
			env: {
				...process.env,
				TMPDIR: folder,
				TEMP: folder,
				TMP: folder,
				PLANTED_STRESS: JSON.stringify(plan)
			}
		}
	);
	return { ...run, left: fs.readdirSync(folder).filter((name) => name.startsWith('ergopti-')) };
}
const refused = ({ status, stdout, stderr }, message) => {
	assert.equal(status, 2, stdout + stderr);
	assert.ok(stderr.includes(`Error: ${message}`), stderr);
	assert.ok(!stdout.includes('Every test gave'), stdout);
};

test('a suite that ended otherwise than its results say is no answer', (t) => {
	const windows = (more) => stress(t, ['--suite=windows'], { suite: [{ ...WINDOWS, ...more }] });
	for (const ends of [null, 1, 2, 130])
		refused(windows({ ends }), `round 1 ended with ${ends}, not 0`);
	for (const ends of [null, 0, 2]) {
		refused(windows({ ends, unlisted: RED }), `round 1 ended with ${ends}, not 1`);
		refused(windows({ ends, stale: ['a'] }), `round 1 ended with ${ends}, not 1`);
	}
	assert.equal(windows({ ends: 0 }).status, 0);
	assert.equal(windows({ ends: 1, unlisted: RED }).status, 1);
	assert.equal(windows({ ends: 1, stale: ['a'] }).status, 0);
	const js = (ends, status) =>
		stress(t, ['--suite=js'], { suite: [{ ends, journal: [['one', status]] }] }, 'one');
	for (const ends of [null, 1]) refused(js(ends, 'PASS'), `round 1 ended with ${ends}, not 0`);
	for (const ends of [null, 0]) refused(js(ends, 'FAIL'), `round 1 ended with ${ends}, not 1`);
	assert.deepEqual([js(0, 'PASS').status, js(1, 'FAIL').status], [0, 1]);
});

test('a round without a test, or a list without a line, is no answer', (t) => {
	refused(
		stress(t, ['--suite=windows'], { suite: [{ ...WINDOWS, tests: [] }] }),
		'round 1 ran no test'
	);
	for (const suite of ['windows', 'js', 'linux'])
		refused(
			stress(t, [`--suite=${suite}`], { suite: [WINDOWS], lua: [[]] }, '\n \r\n'),
			'list.txt names no test'
		);
});

test('a load that ended before its round is told', (t) => {
	const { status, stdout } = stress(t, ['--suite=windows'], {
		ended: [['disk', 'memory']],
		suite: [WINDOWS]
	});
	assert.equal(status, 0);
	assert.match(stdout, /^Not exercised to the end of round 1: disk, memory$/m);
	assert.doesNotMatch(stress(t, ['--suite=windows'], { suite: [WINDOWS] }).stdout, /Not exercised/);
});

test('a stopped run leaves no folder', linux, (t) => {
	const { status, left } = stress(t, ['--suite=windows'], {
		suite: [{ ...WINDOWS, hold: 'SIGTERM' }]
	});
	assert.deepEqual([status, left], [130, []]);
});

test('a condition named twice is one', { timeout: 10000 }, () => {
	const { status, stdout } = childProcess.spawnSync(
		process.execPath,
		[
			'-e',
			`console.log(JSON.stringify(require(${JSON.stringify(require.resolve('../lib/stress-plan.cjs'))}).planRounds({ seed: 3, rounds: 2, conditions: ['cpu', 'cpu'], perRound: 2 }).map((each) => each.conditions)))`
		],
		{ encoding: 'utf8', timeout: 5000 }
	);
	assert.deepEqual([status, stdout], [0, '[["cpu"],["cpu"]]\n']);
	const names = ['x', 'y', 'x'];
	assert.deepEqual(
		planRounds({ seed: 3, rounds: 1, conditions: names, perRound: 2 })[0].conditions,
		['x', 'y']
	);
	assert.deepEqual(names, ['x', 'y', 'x']);
});

test('the end of a round names the loads that had already ended', () => {
	const LIB = require.resolve('../lib/stress-conditions.cjs');
	const { spawn } = childProcess;
	const ends = [
		[null, null],
		[1, null],
		[null, 'SIGKILL']
	];
	delete require.cache[LIB];
	childProcess.spawn = () => {
		const [exitCode, signalCode] = ends[0];
		return { exitCode, signalCode, kill() {} };
	};
	try {
		const { openConditions } = require(LIB);
		const close = (names) => openConditions(names).close();
		assert.deepEqual(close(['cpu', 'memory', 'disk']), []);
		for (let at = 0; at < 2; at++) {
			ends.shift();
			assert.deepEqual(close(['cpu', 'time-zone-east', 'disk']), ['cpu', 'disk']);
		}
	} finally {
		childProcess.spawn = spawn;
		delete require.cache[LIB];
	}
});
