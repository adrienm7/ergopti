// tools/test/ci_readers/stress_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Stress Runner Tests
 * DESCRIPTION:
 * stress-tests.cjs: the rounds it plays of each suite, the tests it names for having given two
 * answers, and what it leaves behind. The suites and the host are planted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');
const Plan = require('../lib/stress-plan.cjs');

const COMMAND = path.join(__dirname, '..', 'stress-tests.cjs');
const PLANT = path.join(__dirname, 'support', 'planted_stress.cjs');
const POSIX = { skip: process.platform === 'win32' };

/** Runs the command over a planted host; `seen` holds the calls, `told` the other lines. */
function stress(t, args, plan = {}) {
	const folder = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-stress-test-')));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const list = path.join(folder, 'list.txt');
	if (plan.list !== undefined) fs.writeFileSync(list, plan.list);
	const report = path.join(folder, 'report.json');
	const { status, signal, stdout, stderr } = spawnSync(
		process.execPath,
		[
			'--require',
			PLANT,
			COMMAND,
			...args.map((each) => each.replace('LIST', list).replace('REPORT', report))
		],
		{
			encoding: 'utf8',
			cwd: folder,
			env: {
				...process.env,
				TMPDIR: folder,
				TEMP: folder,
				TMP: folder,
				PLANTED_STRESS: JSON.stringify(plan)
			}
		}
	);
	const lines = stdout.split('\n');
	const seen = lines
		.map((line) => /^SEEN (.+?) ([[{"\d].*)$/.exec(line))
		.filter(Boolean)
		.map(([, what, json]) => [what, JSON.parse(json)]);
	return {
		status,
		signal,
		stderr,
		seen: (what) => seen.filter(([name]) => name === what).map(([, value]) => value),
		order: seen.map(([name]) => name),
		told: lines
			.filter((line) => !line.startsWith('SEEN '))
			.join('\n')
			.replace(/, \d+ s$/gm, ', T s'),
		report: fs.existsSync(report) ? fs.readFileSync(report, 'utf8') : null,
		left: fs.readdirSync(folder).filter((name) => name.startsWith('ergopti-'))
	};
}
const LINUX = rel('ergoptia.linux');
const shard = (red = {}, output = '') => ({ red: Object.keys(red), names: red, output });

test('a Lua suite, several rounds: the red cases, sorted by what they did', (t) => {
	const files = ['tests/unit/test_a.lua', 'tests/unit/test_b.lua'];
	const why = `  ok   x\n  FAIL m — two\n${'  why \t it '.repeat(80)}\n1\n2\n3`;
	const { status, told, seen, order, report, left } = stress(
		t,
		['--suite=linux', '--rounds=3', '--seed=7', '--per-round=1', '--report=REPORT'],
		{
			tracked: [
				...files.map((file) => `${LINUX}/${file}`),
				`${LINUX}/tests/run.lua`,
				`${LINUX}/core/a.lua`
			],
			cannot: ['no-ipv6', 'no-network'],
			lua: [
				[shard({ [files[0]]: ['one', 'two'] }, why), shard()],
				[shard({ [files[0]]: ['one'] }, `${'z'.repeat(500)} end `)],
				[shard({ [files[0]]: ['one'] }, 'FAIL other\nx')]
			]
		}
	);
	const plans = Plan.planRounds({ seed: 7, rounds: 3, conditions: ['cpu', 'disk'], perRound: 1 });
	const [first, second, third] = plans.map(({ conditions }) => conditions.join(' + '));
	// A reason longer than a report line keeps its two ends: what failed first, why last.
	const ends = (line) =>
		line.length <= 300 ? line : `${line.slice(0, 150)} … ${line.slice(-150)}`;
	const flat = (text) => ends(text.replace(/\s+/g, ' ').trim());
	const two = flat(why.split('\n').slice(1, 5).join('\n'));
	const tail = (text) => flat(text.trim().slice(-400));
	assert.equal(status, 1);
	assert.equal(
		told,
		[
			'Not exercised, this host cannot give: no-ipv6, no-network',
			'Stress of linux: 3 rounds, --seed=7',
			`round 1/3 (${first}): 2 files, 2 red, T s`,
			`  red ${files[0]} — one`,
			`      ${tail(why)}`,
			`  red ${files[0]} — two`,
			`      ${two}`,
			`round 2/3 (${second}): 2 files, 1 red, T s`,
			`  red ${files[0]} — one`,
			`      ${tail(`${'z'.repeat(500)} end `)}`,
			`round 3/3 (${third}): 2 files, 1 red, T s`,
			`  red ${files[0]} — one`,
			'      FAIL other x',
			'',
			'UNSTABLE, red in some rounds only: 1',
			`  1/3 red  ${files[0]} — two`,
			`      round 1, seed ${plans[0].seed}, ${first}: ${two}`,
			'',
			'FAILING, red in every round: 1',
			`  3/3 red  ${files[0]} — one`,
			`      round 1, seed ${plans[0].seed}, ${first}: ${tail(why)}`,
			`      round 2, seed ${plans[1].seed}, ${second}: ${tail(`${'z'.repeat(500)} end `)}`,
			'',
			''
		].join('\n')
	);
	assert.deepEqual(seen('tracked'), Array(3).fill([`${LINUX}/`]));
	assert.deepEqual(
		seen('lua'),
		plans.map((plan, at) => ({
			driver: 'linux',
			lists: Plan.groupFiles(files, 40, plan.seed),
			jobs: 3,
			shuffle: plan.seed,
			host: { env: { ROUND: String(at + 1) }, wrap: [], limitSeconds: 900 },
			driverRoot: 'linux'
		}))
	);
	assert.deepEqual(
		[seen('open'), seen('close')],
		[plans.map(({ conditions }) => conditions), [1, 2, 3]]
	);
	assert.deepEqual(order.slice(0, 4), ['open', 'tracked', 'lua', 'close']);
	const kept = JSON.parse(report);
	assert.deepEqual([kept.suite, kept.seed, kept.rounds], ['linux', 7, plans]);
	assert.deepEqual([kept.unstable.length, kept.failing.length], [1, 1]);
	assert.ok(report.includes('\n\t"suite"'));
	assert.deepEqual(left, []);
});

test('a green run of listed files, on the host as it is', (t) => {
	const { status, told, seen, report } = stress(
		t,
		['--suite=macos', '--rounds=1', '--seed=3', '--conditions=none', '--files=LIST'],
		{
			list: ' tests/unit/a.lua \r\n\n',
			cannot: ['no-ipv6'],
			lua: [[shard()]]
		}
	);
	assert.equal(status, 0);
	assert.equal(
		told,
		'Stress of macos: 1 rounds, --seed=3\nround 1/1 (order only): 1 files, 0 red, T s\n\nEvery test gave the same green answer in every round.\n'
	);
	assert.deepEqual(
		[seen('lua')[0].lists, seen('lua')[0].driverRoot],
		[[['tests/unit/a.lua']], 'macos']
	);
	assert.deepEqual([seen('tracked'), seen('open'), report], [[], [[]], null]);
});

test('five rounds of two conditions, unless told', (t) => {
	const { told, seen } = stress(t, ['--suite=linux', '--conditions=cpu,disk', '--files=LIST'], {
		can: ['cpu', 'disk', 'memory'],
		cannot: ['no-ipv6'],
		list: 'a.lua',
		lua: Array(5).fill([shard()])
	});
	assert.deepEqual(seen('open'), Array(5).fill(['cpu', 'disk']));
	const [, seed] = /^Stress of linux: 5 rounds, --seed=(\d+)$/m.exec(told);
	assert.ok(Number(seed) >= 1 && Number(seed) <= 2147483646);
	assert.ok(!told.includes('Not exercised'));
	assert.match(told, /^round 1\/5 \(cpu \+ disk\): /m);
});

test('a suite that cannot run here, or a condition the host cannot give, is no answer', (t) => {
	const skipped = stress(t, ['--suite=linux', '--rounds=2', '--files=LIST'], {
		list: 'a.lua',
		lua: [{ skipped: 'no LuaJIT here' }]
	});
	assert.deepEqual([skipped.status, skipped.seen('close')], [2, [1]]);
	assert.match(skipped.stderr, /Error: no LuaJIT here/);
	assert.deepEqual(skipped.left, []);
	const missing = stress(t, ['--suite=linux', '--conditions=cpu,rain,snow']);
	assert.deepEqual([missing.status, missing.told], [2, '']);
	assert.match(missing.stderr, /Error: This host cannot give: rain, snow\./);
});

const WINDOWS = {
	tests: [{ file: 'a.ahk' }, { file: 'b.ahk' }, { file: 'a.ahk' }],
	unlisted: [],
	stale: [],
	loadFailures: [],
	notRun: []
};

test('the Windows suite is started whole, under the conditions of the round', (t) => {
	const { status, told, seen } = stress(
		t,
		['--suite=windows', '--rounds=1', '--seed=9', '--conditions=cpu'],
		{
			wrap: ['sudo', 'x'],
			suite: [{ ...WINDOWS, unlisted: [{ file: 'b.ahk', test: 'types', detail: 'why' }] }]
		}
	);
	const [{ seed }] = Plan.planRounds({ seed: 9, rounds: 1, conditions: ['cpu'], perRound: 2 });
	assert.equal(status, 1);
	assert.deepEqual(seen('start'), [
		{
			command: 'sudo',
			before: ['x', process.execPath],
			script: 'run-ahk-wine-suite.cjs',
			given: ['--all', `--shuffle=${seed}`, '--budget=7200', '--report=windows-1.json'],
			env: { ROUND: '1' },
			stdio: ['ignore', 'inherit', 'inherit'],
			cwd: path.basename(REPO_ROOT)
		}
	]);
	assert.match(told, /^round 1\/1 \(cpu\): 2 files, 1 red, T s\n {2}red b\.ahk — types\n {6}why$/m);
});

test('a part of the Windows suite is its share of the files, the same in every round', (t) => {
	const files = ['a', 'b', 'c', 'd', 'e'];
	const share = Plan.partOf(files, { index: 2, count: 2 }, 9).join('\n');
	const whole = stress(
		t,
		['--suite=windows', '--rounds=2', '--seed=9', '--part=2/2', '--conditions=none'],
		{ windowsFiles: files, suite: [WINDOWS, WINDOWS] }
	);
	assert.equal(whole.status, 0);
	assert.deepEqual(
		[whole.seen('list'), whole.seen('windows files')],
		[
			[share, share],
			['windows', 'windows']
		]
	);
	assert.equal(whole.seen('start')[0].given[0], '--files=part.txt');
	assert.match(whole.told, /^Stress of windows: 2 rounds, --seed=9, --part=2\/2$/m);
	const listed = stress(
		t,
		['--suite=windows', '--rounds=1', '--seed=9', '--part=2/2', '--files=LIST'],
		{ list: files.join('\n'), suite: [WINDOWS] }
	);
	assert.deepEqual([listed.seen('list'), listed.seen('windows files')], [[share], []]);
	const some = stress(t, ['--suite=windows', '--rounds=1', '--files=LIST'], {
		list: 'x\ny',
		suite: [WINDOWS]
	});
	assert.deepEqual(
		[some.seen('list'), some.seen('start')[0].given[0]],
		[['x\ny'], '--files=list.txt']
	);
});

test('a Windows round that did not run whole is no answer', (t) => {
	for (const broken of [{ loadFailures: ['a.ahk'] }, { notRun: ['b.ahk'] }]) {
		const { status, stderr } = stress(t, ['--suite=windows', '--rounds=1'], {
			suite: [{ ...WINDOWS, ...broken }]
		});
		assert.equal(status, 2);
		const { loadFailures, notRun } = { ...WINDOWS, ...broken };
		assert.ok(
			stderr.includes(
				`Error: round 1 did not run whole: ${JSON.stringify({ loadFailures, notRun })}`
			),
			stderr
		);
	}
	const { status, stderr } = stress(t, ['--suite=windows', '--rounds=1'], {
		suite: [{ error: 'no program' }]
	});
	assert.equal(status, 2);
	assert.match(stderr, /Error: no program/);
});

const system = { skip: process.platform === 'darwin' };

test('the JavaScript checks are judged by the journal of each round', system, (t) => {
	const green = [
		['one', 'PASS'],
		['two', 'PASS']
	];
	const { status, told, seen } = stress(
		t,
		['--suite=js', '--rounds=2', '--seed=9', '--conditions=none'],
		{
			suite: [
				{ journal: green },
				{
					journal: [
						['one', 'PASS'],
						['two', 'FAIL']
					]
				}
			]
		}
	);
	assert.equal(status, 1);
	const [first] = seen('start');
	assert.deepEqual(
		[first.script, first.given, path.basename(first.env.RUNNER_TEMP)],
		['run-js-suite.cjs', ['--jobs=auto'], 'js-1']
	);
	assert.equal(path.basename(seen('start')[1].env.RUNNER_TEMP), 'js-2');
	assert.match(told, /^round 1\/2 \(order only\): 2 files, 0 red, T s$/m);
	assert.match(
		told,
		/\nUNSTABLE, red in some rounds only: 1\n {2}1\/2 red {2}two\n {6}round 2, seed \d+, order only: \n\n$/
	);
	const listed = stress(t, ['--suite=js', '--rounds=1', '--files=LIST'], {
		list: 'two\none\n',
		suite: [{ journal: green }]
	});
	assert.deepEqual(
		[listed.status, listed.seen('start')[0].given],
		[0, ['--jobs=auto', '--checks=two,one']]
	);
});

test('a JavaScript round that left a check out, or no journal, is no answer', system, (t) => {
	const refused = (args, plan, message) => {
		const { status, stderr } = stress(t, ['--suite=js', '--rounds=1', ...args], plan);
		assert.equal(status, 2);
		assert.ok(stderr.includes(`Error: ${message}`), stderr);
	};
	refused([], { suite: [{}] }, 'round 1 left no journal: nothing says which checks ran');
	refused(
		[],
		{ suite: [{ journal: [['one', 'PASS']] }] },
		'round 1 did not run whole: two never ran'
	);
	refused(
		[],
		{ suite: [{ journal: [['one', 'FAIL']] }] },
		'round 1 did not run whole: two never ran'
	);
	refused(
		['--files=LIST'],
		{ list: 'one\ntwo', suite: [{ journal: [['x', 'PASS']] }] },
		'round 1 did not run whole: one, two never ran'
	);
	const alone = stress(t, ['--suite=js', '--rounds=1', '--files=LIST'], {
		list: 'one',
		suite: [{ journal: [['one', 'PASS']] }]
	});
	assert.equal(alone.status, 0);
});

test('a stopped run leaves neither its suite nor its load', POSIX, (t) => {
	for (const hold of ['SIGINT', 'SIGTERM', 'SIGHUP']) {
		const { status, seen, order } = stress(t, ['--suite=windows', '--rounds=2'], {
			suite: [{ ...WINDOWS, hold }, WINDOWS]
		});
		assert.equal(status, 130, hold);
		assert.deepEqual([seen('kill'), seen('close')], [['SIGINT'], [1]]);
		assert.deepEqual(order, ['open', 'start', 'kill', 'close']);
	}
});

test('refused options', (t) => {
	const suites = '--suite is one of linux, macos, windows, js';
	for (const [message, ...args] of [
		[suites],
		[suites, '--rounds=2'],
		['unknown or incomplete option --suite=android', '--suite=android'],
		['unknown or incomplete option --suite', '--suite'],
		['unknown or incomplete option --rounds=0', '--suite=js', '--rounds=0'],
		['unknown or incomplete option --seed=1x', '--suite=js', '--seed=1x'],
		['unknown or incomplete option --seed=-1', '--suite=js', '--seed=-1'],
		['unknown or incomplete option --per-round', '--suite=js', '--per-round'],
		['unknown or incomplete option --files=', '--suite=js', '--files='],
		['unknown or incomplete option --report', '--suite=js', '--report'],
		['unknown or incomplete option --conditions=', '--suite=js', '--conditions='],
		['unknown or incomplete option --other=1', '--suite=js', '--other=1'],
		['there is no part 3/2', '--suite=windows', '--part=3/2'],
		['there is no part 0/2', '--suite=windows', '--part=0/2'],
		['there is no part 1/2x', '--suite=windows', '--part=1/2x'],
		['there is no part x1/2', '--suite=windows', '--part=x1/2'],
		['there is no part undefined', '--suite=windows', '--part'],
		['--part is for the Windows suite', '--suite=js', '--part=1/2']
	]) {
		const { status, stderr, told } = stress(t, args);
		assert.deepEqual([status, told], [2, ''], args.join(' '));
		assert.ok(stderr.includes(`Error: ${message}\n`), stderr);
	}
});
