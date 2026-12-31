// tools/test/ci_readers/stress_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Stress Runner Edges Tests
 * DESCRIPTION:
 * The borders of stress-tests.cjs and of its plan: the last seed, one condition missing, a
 * run stopped in its second round, and what of a log says why a case failed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const Plan = require('../lib/stress-plan.cjs');

const COMMAND = path.join(__dirname, '..', 'stress-tests.cjs');
const PLANT = path.join(__dirname, 'support', 'planted_stress.cjs');
const WINDOWS = {
	tests: [{ file: 'a.ahk' }],
	unlisted: [],
	stale: [],
	loadFailures: [],
	notRun: []
};
const MODULUS = 2147483647;
const FILE = 'tests/unit/test_a.lua';

/** Runs the command over a planted host, with a list of files when there is one. */
function stress(t, args, plan, list = null) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-stress-edges-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const [names, report] = ['list.txt', 'report.json'].map((name) => path.join(folder, name));
	if (list) fs.writeFileSync(names, list);
	const run = spawnSync(
		process.execPath,
		[
			'--require',
			PLANT,
			COMMAND,
			...args,
			`--report=${report}`,
			...(list ? [`--files=${names}`] : [])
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
	const seen = (what) =>
		[...run.stdout.matchAll(new RegExp(`^SEEN ${what} (.*)$`, 'gm'))].map(([, json]) =>
			JSON.parse(json)
		);
	return {
		...run,
		seen,
		report: fs.existsSync(report) ? JSON.parse(fs.readFileSync(report, 'utf8')) : null
	};
}
const shard = (red = {}, output = '') => ({ red: Object.keys(red), names: red, output });

test('loading the runner runs nothing', () => {
	const { status, stdout, stderr } = spawnSync(
		process.execPath,
		['-e', `require(${JSON.stringify(COMMAND)})`],
		{ encoding: 'utf8' }
	);
	assert.deepEqual([status, stdout, stderr], [0, '', '']);
});

test('a run nobody seeded takes its seed from the clock, up to the last one', (t) => {
	const seedAt = (now) =>
		/--seed=(\d+)$/m.exec(
			stress(t, ['--suite=linux', '--rounds=1'], { now: [now], lua: [[shard()]] }, FILE).stdout
		)[1];
	assert.equal(seedAt(MODULUS - 2), String(MODULUS - 1));
	assert.equal(seedAt(MODULUS - 1), '1');
	assert.equal(seedAt(MODULUS), '2');
});

test('a round lasts what its clock says, in seconds', (t) => {
	const { stdout } = stress(
		t,
		['--suite=linux', '--rounds=1', '--seed=1'],
		{ now: [5000, 1005000], lua: [[shard()]] },
		FILE
	);
	assert.match(stdout, /, 0 red, 1000 s$/m);
});

test('two conditions a round, and forty files a process', (t) => {
	const files = Array.from({ length: 41 }, (_, at) => `f${at}.lua`).join('\n');
	const { seen } = stress(
		t,
		['--suite=linux', '--rounds=1', '--seed=1'],
		{ can: ['a', 'b', 'c', 'd'], lua: [[shard()]] },
		files
	);
	assert.equal(seen('open')[0].length, 2);
	assert.deepEqual(
		seen('lua')[0].lists.map(({ length }) => length),
		[40, 1]
	);
});

test('one condition the host lacks is named', (t) => {
	const refused = stress(
		t,
		['--suite=linux', '--rounds=1', '--conditions=rain'],
		{ lua: [[shard()]] },
		FILE
	);
	assert.equal(refused.status, 2);
	assert.match(refused.stderr, /This host cannot give: rain\./);
	const { stdout } = stress(t, ['--suite=windows', '--rounds=1'], {
		cannot: ['no-ipv6'],
		ended: [['disk']],
		suite: [WINDOWS]
	});
	assert.match(stdout, /^Not exercised, this host cannot give: no-ipv6$/m);
	assert.match(stdout, /^Not exercised to the end of round 1: disk$/m);
});

test('the log of a case is its own FAIL line and the three after it', (t) => {
	const detail = (output, name = 'two') =>
		stress(
			t,
			['--suite=linux', '--rounds=1', '--seed=1'],
			{ lua: [[shard({ [FILE]: [name] }, output)]] },
			FILE
		).report.failing[0].reds[0].detail;
	assert.equal(detail('  ok   m — two\n  FAIL m — two\nwhy\nb\nc\nd'), '  FAIL m — two\nwhy\nb\nc');
	assert.equal(detail('FAIL m — two\nwhy'), 'FAIL m — two\nwhy');
	const long = `FAIL two ${'x'.repeat(700)}`;
	assert.equal(detail(long), long.slice(0, 600));
});

test('the run keeps its files in a folder it names', (t) => {
	const { seen } = stress(t, ['--suite=windows', '--rounds=1'], { suite: [WINDOWS] });
	assert.match(seen('folder')[0], /^ergopti-stress-run-/);
});

test(
	'a run stopped in its second round closes that one',
	{ skip: process.platform === 'win32' },
	(t) => {
		const { status, seen } = stress(t, ['--suite=windows', '--rounds=2'], {
			suite: [WINDOWS, { ...WINDOWS, hold: 'SIGTERM' }]
		});
		assert.deepEqual([status, seen('close'), seen('kill')], [130, [1, 2], ['SIGINT']]);
	}
);

test('no round holds a condition twice, whatever the seed', () => {
	for (let seed = 1; seed <= 40; seed++)
		for (const { conditions } of Plan.planRounds({
			seed,
			rounds: 6,
			conditions: ['x', 'y', 'z'],
			perRound: 2
		}))
			assert.equal(new Set(conditions).size, 2, `seed ${seed}`);
});

test('every seed a round draws is one the runners accept', () => {
	// The seeds before the last two states of the generator.
	const before = (state) => {
		for (let k = 0; ; k++)
			if ((state + k * MODULUS) % 16807 === 0) return (state + k * MODULUS) / 16807;
	};
	const seedOf = (state) =>
		Plan.planRounds({ seed: before(state), rounds: 1, conditions: [], perRound: 0 })[0].seed;
	assert.deepEqual([seedOf(MODULUS - 1), seedOf(MODULUS - 2)], [1, MODULUS - 1]);
});

test('units as unstable as each other are listed by name', () => {
	const red = new Map(['c', 'a', 'd', 'b'].map((unit) => [unit, '']));
	const round = (number, reds) => ({
		round: number,
		seed: 1,
		conditions: [],
		ran: [...red.keys()],
		red: reds
	});
	const { unstable } = Plan.judgeRounds([round(1, red), round(2, new Map())]);
	assert.deepEqual(
		unstable.map(({ unit }) => unit),
		['a', 'b', 'c', 'd']
	);
});
