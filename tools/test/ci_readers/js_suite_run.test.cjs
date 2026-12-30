// tools/test/ci_readers/js_suite_run.test.cjs

/**
 * ==============================================================================
 * MODULE: JavaScript Suite Runner Tests
 * DESCRIPTION:
 * run-js-suite.cjs over a few planted checks: what it runs, what it prints of each, the
 * journal it leaves, and the verdict of the whole.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');

const RUNNER = path.join(__dirname, '..', 'run-js-suite.cjs');
const PLANT = path.join(__dirname, 'support', 'planted_suite.cjs');
const TICK = '5.000';
const says = (code) => ({ args: ['-e', code] });
const GREEN = { id: 'green', feature: 'alpha', ...says("console.log('quiet')") };
const RED = {
	id: 'red',
	feature: 'beta',
	...says("console.log('told'); console.error('why'); process.exit(3)")
};
const CHECKS = [GREEN, RED, { id: 'last', feature: 'alpha', ...says('') }];

/** Runs the command over planted checks, in a temporary folder of its own. */
function run(t, args = [], { checks = CHECKS, env = {}, ...plan } = {}) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-suite-run-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const { status, stdout, stderr } = spawnSync(
		process.execPath,
		['--require', PLANT, RUNNER, ...args],
		{
			encoding: 'utf8',
			input: 'never read',
			maxBuffer: 16 * 1024 * 1024,
			env: {
				...process.env,
				GITHUB_ACTIONS: '',
				GITHUB_SHA: '',
				GITHUB_RUN_ID: '',
				GITHUB_RUN_ATTEMPT: '',
				RUNNER_TEMP: folder,
				...env,
				PLANTED_SUITE: JSON.stringify({ checks, ...plan })
			}
		}
	);
	const [suite] = fs.readdirSync(folder).filter((name) => name.startsWith('ergopti-js-suite-'));
	const home = suite && path.join(folder, suite);
	const journal = suite
		? fs
				.readFileSync(path.join(home, 'timings.ndjson'), 'utf8')
				.trim()
				.split('\n')
				.map((line) => JSON.parse(line))
		: [];
	return { status, stdout, stderr, home, journal, folder };
}
const ran = ({ journal }) =>
	journal.filter(({ type }) => type === 'result').map(({ check_id }) => check_id);
const RULE = '='.repeat(50);
const END = '-'.repeat(50);

test('a green check, one after another: its lines and its journal', (t) => {
	const { status, stdout, stderr, home, journal } = run(t, [], { checks: [GREEN] });
	assert.deepEqual([status, stderr], [0, '']);
	assert.equal(
		stdout,
		[
			'host asked for test:js',
			'',
			'Ergopti+ JS validation suite',
			RULE,
			`Timing journal: ${path.join(home, 'timings.ndjson')}`,
			'',
			'  RUNNING 1/1 — check green',
			'  PASS 1/1 — check green',
			`    duration: ${TICK} ms (1/1)`,
			'',
			'Slowest JS checks (child wall time):',
			`  ${TICK} ms — check green`,
			'    reproduce: run green',
			'',
			END,
			'✅  All 1 JS check(s) passed.',
			'   (run "npm run test:js -- --full" to also run property + mutation tests)',
			'',
			''
		].join('\n')
	);
	const identity = { ordinal: 1, check_id: 'green', global_ordinal: 1, name: 'check green' };
	assert.deepEqual(journal, [
		{
			type: 'suite',
			schema_version: 1,
			suite: 'js',
			mode: 'default',
			feature: null,
			inventory_sha256: 'd'.repeat(64),
			planned_count: 1,
			jobs: 1,
			platform: 'linux',
			architecture: process.arch,
			node_version: process.version,
			ci_source_sha: null,
			ci_run_id: null,
			ci_run_attempt: null
		},
		{ type: 'start', ...identity },
		{
			type: 'result',
			...identity,
			reproduce: 'run green',
			status: 'PASS',
			exit_code: 0,
			signal: null,
			error_code: null,
			duration_ms: 5
		},
		{
			type: 'complete',
			executed_count: 1,
			passed: 1,
			failed: 0,
			child_duration_ms: 5,
			duration_ms: 15.001
		}
	]);
	assert.equal(fs.existsSync(path.join(home, 'failures')), false);
	if (process.platform !== 'win32')
		assert.equal(fs.statSync(path.join(home, 'timings.ndjson')).mode & 0o777, 0o600);
});

test('a red check is told at once, kept whole, and named again at the end', (t) => {
	const { status, stdout, home, journal } = run(t);
	assert.equal(status, 1);
	const kept = path.join(home, 'failures', 'red');
	const block = [
		'  RUNNING 2/3 — check red',
		'  FAIL 2/3 — check red',
		`    duration: ${TICK} ms (2/3)`,
		'  ✗ check red',
		'    reproduce: run red',
		'    process: status=3 signal=none error=none',
		'    stdout:',
		'    told',
		'',
		'    stderr:',
		'    why',
		'',
		`    Captured failure output: ${kept}`,
		'    Retained returned UTF-8 text or thrown spawn diagnostics only; maxBuffer=1048576 bytes. Uncaptured or child-truncated output is unknown.',
		'  RUNNING 3/3 — check last',
		''
	].join('\n');
	assert.ok(stdout.includes(block), stdout);
	assert.ok(
		stdout.endsWith(
			`\n${END}\n❌  1/3 JS check(s) FAILED:\n\n  ✗ check red\n    reproduce: run red\n`
		),
		stdout
	);
	assert.ok(!stdout.includes('::error'));
	assert.deepEqual(journal.at(-1), {
		type: 'complete',
		executed_count: 3,
		passed: 2,
		failed: 1,
		child_duration_ms: 15,
		duration_ms: 35.003
	});
	const text = (name) => fs.readFileSync(path.join(kept, name), 'utf8');
	assert.deepEqual([text('stdout.txt'), text('stderr.txt')], ['told\n', 'why\n']);
	assert.equal(
		text('receipt.json'),
		`${JSON.stringify({
			schema_version: 1,
			ordinal: 2,
			check_id: 'red',
			global_ordinal: 2,
			name: 'check red',
			reproduce: 'run red',
			status: 'FAIL',
			exit_code: 3,
			signal: null,
			error_code: null,
			capture: {
				encoding: 'utf8',
				max_buffer_bytes: 1048576,
				spawn_error: false,
				spawn_threw: false,
				child_output_completeness: 'unknown',
				stdout: { file: 'stdout.txt', captured_utf8_bytes: 5 },
				stderr: { file: 'stderr.txt', captured_utf8_bytes: 4 }
			}
		})}\n`
	);
	if (process.platform !== 'win32') {
		assert.equal(fs.statSync(kept).mode & 0o777, 0o700);
		for (const name of ['stdout.txt', 'stderr.txt', 'receipt.json'])
			assert.equal(fs.statSync(path.join(kept, name)).mode & 0o777, 0o600);
	}
});

test('a long output keeps its two ends', (t) => {
	const shown = (lines) => {
		const code = `for (let i = 1; i <= ${lines}; i++) console.log('line ' + i); process.exit(1)`;
		const { stdout } = run(t, [], { checks: [{ id: 'a', feature: 'a', ...says(code) }] });
		return stdout
			.slice(stdout.indexOf('    stdout:\n') + 12, stdout.indexOf('    Captured'))
			.split('\n')
			.filter(Boolean)
			.map((line) => line.slice(4));
	};
	const numbered = (from, to) =>
		Array.from({ length: to - from + 1 }, (_, at) => `line ${from + at}`);
	assert.deepEqual(shown(24), numbered(1, 24));
	assert.deepEqual(shown(25), [...numbered(1, 12), '... 1 lines omitted ...', ...numbered(14, 25)]);
});

test('GitHub reads the name of a red check, and nothing of its output', (t) => {
	const checks = [{ ...RED, name: '50% a' }];
	const { stdout } = run(t, [], { checks, env: { GITHUB_ACTIONS: 'true' } });
	assert.ok(
		stdout.includes('ms (1/1)\n::error title=Shared validation check failed::50%25 a\n  ✗ 50% a\n'),
		stdout
	);
	assert.ok(!run(t, [], { checks, env: { GITHUB_ACTIONS: '1' } }).stdout.includes('::error'));
});

test('a green check still tells what it left out and what it measured', (t) => {
	const lines = [
		'SKIP (not executed): a screen',
		'MEASURED (bound input): 3',
		'said SKIP (not executed): b',
		'SKIP (not executed): c'
	];
	const checks = [
		{ id: 'part', feature: 'a', ...says(lines.map((line) => `console.log('${line}')`).join(';')) },
		GREEN
	];
	const { status, stdout } = run(t, [], { checks });
	assert.equal(status, 0);
	assert.ok(
		stdout.includes(
			`  PASS 1/2 — check part\n    ${lines[0]}\n    ${lines[3]}\n    ${lines[1]}\n    duration: `
		),
		stdout
	);
	assert.ok(
		stdout.includes(
			`${END}\n2 case(s) in 1 check(s) were NOT EXECUTED on this host:\n  - check part (run part)\n\n✅  All 2`
		),
		stdout
	);
});

test('the slowest ten checks are listed, the longest first', (t) => {
	const checks = Array.from({ length: 12 }, (_, at) => ({
		id: `c${at + 1}`,
		feature: 'a',
		...says('')
	}));
	const { stdout } = run(t, [], { checks });
	const slowest = stdout.slice(stdout.indexOf('Slowest'), stdout.indexOf(END));
	assert.equal(slowest.match(/ ms — /g).length, 10);
	// Two run at once: the clock moves on for the first while the second starts.
	const both = run(t, ['--jobs=2'], {
		checks: [
			{ id: 'short', feature: 'a', ...says('') },
			{ id: 'long', feature: 'a', ...says('setTimeout(() => {}, 700)') },
			{ id: 'mid', feature: 'a', ...says('') }
		]
	});
	const names = [
		...both.stdout.slice(both.stdout.indexOf('Slowest')).matchAll(/ ms — check (\w+)/g)
	].map(([, name]) => name);
	assert.equal(names[0], 'long');
});

test('one lot runs over the cores of the host, one name at a time', (t) => {
	const lot = run(t, ['--feature=alpha']);
	assert.equal(lot.status, 0);
	assert.deepEqual(ran(lot).sort(), ['green', 'last']);
	const [header] = lot.journal;
	assert.deepEqual(
		[header.mode, header.feature, header.jobs, header.planned_count],
		['feature', 'alpha', 3, 2]
	);
	assert.match(lot.stdout, /^pool of 2 over 3: js\/green,js\/last$/m);
	assert.match(lot.stdout, /^pool of 0 over 1: $/m);
	assert.ok(!lot.stdout.includes('RUNNING'));
	assert.deepEqual(ran(run(t, ['--feature', 'beta', '--jobs=1'])), ['red']);
	const narrowed = run(t, ['--feature=alpha', '--only=last', '--jobs=2']);
	assert.deepEqual([ran(narrowed), narrowed.journal[0].jobs], [['last'], 2]);
});

test('the checks asked for by name, or run for every change', (t) => {
	const named = run(t, ['--checks=last,green']);
	assert.deepEqual(
		[ran(named), named.journal[0].mode, named.journal[0].jobs],
		[['green', 'last'], 'checks', 1]
	);
	assert.ok(!named.stdout.includes('NOT EXECUTED'));
	const checks = [
		GREEN,
		{ ...RED, always: true },
		{ id: 'x', feature: 'a', always: true, ...says('') }
	];
	assert.deepEqual(ran(run(t, ['--always', '--jobs=auto'], { checks })).sort(), ['red', 'x']);
	const all = run(t, ['--jobs=auto'], { jobs: 4 });
	assert.equal(all.journal[0].jobs, 4);
});

test('a check of another system is left out, and said when it was asked for', (t) => {
	const checks = [
		GREEN,
		{ id: 'mac', feature: 'alpha', platforms: ['darwin', 'win32'], ...says('') }
	];
	const said = '  NOT EXECUTED on this host — check mac (runs on darwin, win32)\n';
	const some = run(t, ['--checks=green,mac'], { checks });
	assert.deepEqual([some.status, ran(some)], [0, ['green']]);
	assert.ok(some.stdout.includes(`timings.ndjson\n\n${said}  RUNNING 1/1`), some.stdout);
	const none = run(t, ['--checks=mac'], { checks });
	assert.equal(none.status, 0);
	assert.ok(none.stdout.endsWith(`${END}\nNo JS check ran on this host.\n\n`), none.stdout);
	assert.equal(none.journal[0].planned_count, 0);
	assert.ok(!run(t, [], { checks }).stdout.includes('check mac'));
	assert.deepEqual(ran(run(t, [], { checks, platform: 'darwin' })), ['green', 'mac']);
});

test('several checks at once: each is told whole when it ends', (t) => {
	const { status, stdout, journal, home } = run(t, ['--jobs=2']);
	assert.equal(status, 1);
	assert.match(stdout, /^pool of 3 over 2: js\/green,js\/red,js\/last$/m);
	const red = journal.find(({ type, check_id }) => type === 'result' && check_id === 'red');
	assert.deepEqual(
		[red.ordinal, red.status, red.exit_code, red.signal, red.error_code],
		[2, 'FAIL', 3, null, null]
	);
	assert.ok(
		stdout.includes(
			`    process: status=3 signal=none error=none\n    stdout:\n    told\n\n    stderr:\n    why\n`
		)
	);
	const receipt = JSON.parse(
		fs.readFileSync(path.join(home, 'failures', 'red', 'receipt.json'), 'utf8')
	);
	assert.deepEqual([receipt.capture.spawn_error, receipt.capture.spawn_threw], [false, false]);
	assert.equal(journal.at(-1).executed_count, 3);
	assert.deepEqual(
		journal
			.filter(({ type }) => type === 'start')
			.map(({ ordinal, check_id }) => [ordinal, check_id])
			.sort(),
		[
			[1, 'green'],
			[2, 'red'],
			[3, 'last']
		]
	);
});

test('a check that plants files runs alone, after all the others', (t) => {
	const slow = 'setTimeout(() => {}, 400)';
	const checks = [
		{ id: 'alone', feature: 'a', exclusive: true, ...says('') },
		{ id: 'alone-too', feature: 'a', exclusive: true, ...says('') },
		{ id: 'slow', feature: 'a', ...says(slow) },
		{ id: 'other', feature: 'a', ...says(slow) }
	];
	const { journal, stdout } = run(t, ['--jobs=4'], { checks });
	const rows = journal.slice(1, -1).map(({ type, check_id }) => `${type} ${check_id}`);
	assert.deepEqual(rows.slice(0, 2).sort(), ['start other', 'start slow']);
	assert.deepEqual(rows.slice(4), [
		'start alone',
		'result alone',
		'start alone-too',
		'result alone-too'
	]);
	assert.match(stdout, /^pool of 2 over 1: js\/alone,js\/alone-too$/m);
});

test(
	'a check stopped by a signal, or that says too much, is red',
	{ skip: process.platform === 'win32' },
	(t) => {
		const checks = [
			{
				id: 'killed',
				feature: 'a',
				...says("process.kill(process.pid, 'SIGKILL'); setTimeout(() => {}, 9e3)")
			},
			{ id: 'loud', feature: 'a', ...says("process.stdout.write('x'.repeat(1048577))") },
			{ id: 'full', feature: 'a', ...says("process.stdout.write('x'.repeat(1048576))") }
		];
		for (const jobs of ['--jobs=1', '--jobs=2']) {
			const { status, journal, home } = run(t, [jobs], { checks });
			assert.equal(status, 1);
			const row = (id) =>
				journal.find(({ type, check_id }) => type === 'result' && check_id === id);
			assert.deepEqual(
				[row('killed').status, row('killed').exit_code, row('killed').signal],
				['FAIL', null, 'SIGKILL'],
				jobs
			);
			assert.deepEqual([row('loud').status, row('full').status], ['FAIL', 'PASS'], jobs);
			assert.match(row('loud').error_code, /^(ENOBUFS|ERR_CHILD_PROCESS_STDIO_MAXBUFFER)$/);
			const capture = (id) =>
				JSON.parse(fs.readFileSync(path.join(home, 'failures', id, 'receipt.json'), 'utf8'))
					.capture;
			assert.equal(capture('loud').spawn_error, true);
			assert.equal(capture('killed').spawn_threw, false);
		}
	}
);

test('a check that cannot be started is red, and says why', (t) => {
	const checks = [{ id: 'odd', feature: 'a', cmd: 'bash', args: ['x'] }, GREEN];
	for (const jobs of ['--jobs=1', '--jobs=2']) {
		const { status, stdout, journal, home } = run(t, [jobs], { checks });
		assert.equal(status, 1);
		assert.ok(
			stdout.includes(
				'process: status=none signal=none error=none\n    stderr:\n    Error: Check odd names an unsupported command: bash'
			),
			stdout
		);
		const row = journal.find(({ type, check_id }) => type === 'result' && check_id === 'odd');
		assert.deepEqual([row.exit_code, row.status], [null, 'FAIL']);
		const { capture } = JSON.parse(
			fs.readFileSync(path.join(home, 'failures', 'odd', 'receipt.json'), 'utf8')
		);
		assert.deepEqual([capture.spawn_error, capture.spawn_threw], [true, true]);
	}
});

test('a check runs from the repository, without input, and leaves no Python cache', (t) => {
	const code =
		"const seen = require('fs').readFileSync(0, 'utf8'); console.log([process.cwd(), JSON.stringify(seen), process.env.PYTHONDONTWRITEBYTECODE, process.env.GUARDED].join(' ')); process.exit(1)";
	const root = path.resolve(__dirname, '..', '..', '..');
	for (const jobs of ['--jobs=1', '--jobs=2']) {
		const seen = (guarded) =>
			run(t, [jobs], { checks: [{ id: 'look', feature: 'a', ...says(code) }], guarded }).stdout;
		assert.ok(seen(true).includes(`    ${root} "" 1 look true\n`), jobs);
		assert.ok(
			seen(false).includes(`    ${root} "" 1 \n`) || seen(false).includes(`    ${root} "" 1\n`),
			jobs
		);
	}
});

test('a green check that opened a file it does not name is red', (t) => {
	const { status, stdout, journal } = run(t, [], { guarded: true, refused: ['green', 'red'] });
	assert.equal(status, 1);
	assert.deepEqual(
		journal.filter(({ type }) => type === 'result').map((row) => row.status),
		['FAIL', 'FAIL', 'PASS']
	);
	assert.ok(stdout.includes('    stderr:\n    green opened another file\n'), stdout);
	// A check already red keeps its own reason.
	assert.ok(!stdout.includes('red opened another file'));
});

test('a check that leaves no result fails the run', (t) => {
	const { status, stderr, stdout } = run(t, ['--jobs=2'], { lose: true });
	assert.equal(status, 1);
	assert.match(stderr, /Error: 2 of 3 planned checks have a result\./);
	assert.ok(!stdout.includes('passed'));
});

test('the run says which commit and which run of CI it is, when it knows', (t) => {
	const header = (env) => run(t, [], { checks: [GREEN], env }).journal[0];
	const known = header({
		GITHUB_SHA: 'a'.repeat(40),
		GITHUB_RUN_ID: '12',
		GITHUB_RUN_ATTEMPT: '2'
	});
	assert.deepEqual(
		[known.ci_source_sha, known.ci_run_id, known.ci_run_attempt],
		['a'.repeat(40), '12', '2']
	);
	for (const [GITHUB_SHA, id] of [
		['a'.repeat(41), '012'],
		[`x${'a'.repeat(40)}`, '1x'],
		['A'.repeat(40), 'x1']
	]) {
		const unknown = header({ GITHUB_SHA, GITHUB_RUN_ID: id, GITHUB_RUN_ATTEMPT: id });
		assert.deepEqual(
			[unknown.ci_source_sha, unknown.ci_run_id, unknown.ci_run_attempt],
			[null, null, null]
		);
	}
});

test('without a folder of CI, the journal goes to the temporary one', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-suite-tmp-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const { stdout } = run(t, [], {
		checks: [GREEN],
		env: { RUNNER_TEMP: '', TMPDIR: folder, TEMP: folder, TMP: folder }
	});
	assert.ok(stdout.includes(`Timing journal: ${path.join(folder, 'ergopti-js-suite-')}`), stdout);
});

test('--full adds the slow suites at the end', { skip: process.platform === 'win32' }, (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-suite-npm-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	fs.writeFileSync(path.join(folder, 'npm'), '#!/bin/sh\necho "npm $*"\nexit 4\n', { mode: 0o755 });
	const { stdout, journal } = run(t, ['--full'], {
		checks: [GREEN],
		env: { PATH: `${folder}:${process.env.PATH}` }
	});
	assert.ok(stdout.includes(`\nErgopti+ JS validation suite (full)\n${RULE}\n`));
	assert.deepEqual([journal[0].mode, journal[0].planned_count], ['full', 3]);
	assert.deepEqual(
		journal
			.filter(({ type }) => type === 'result')
			.map((row) => [row.check_id, row.global_ordinal, row.name, row.reproduce]),
		[
			['green', 1, 'check green', 'run green'],
			['slow-properties', 2, 'property-based tests (fast-check)', 'npm run test:properties'],
			['slow-mutation', 3, 'mutation tests (Stryker)', 'npm run test:mutation']
		]
	);
	for (const name of ['properties', 'mutation'])
		assert.ok(stdout.includes(`    npm run --silent test:${name}\n`), stdout);
	fs.writeFileSync(path.join(folder, 'npm'), '#!/bin/sh\n', { mode: 0o755 });
	const green = run(t, ['--full'], {
		checks: [GREEN],
		env: { PATH: `${folder}:${process.env.PATH}` }
	});
	assert.ok(green.stdout.endsWith('✅  All 3 JS check(s) passed.\n\n'), green.stdout);
});

test('the inventory is listed without running a check', (t) => {
	const { status, stdout, folder } = run(t, ['--list-features'], { platform: 'win32' });
	assert.equal(status, 0);
	assert.equal(
		stdout,
		`${JSON.stringify({ features: ['alpha', 'beta'], inventory_sha256: 'd'.repeat(64), platform: 'win32', planned_count: 3 })}\n`
	);
	assert.deepEqual(fs.readdirSync(folder), []);
});

for (const [message, ...uses] of [
	['A nonempty --feature selector is required.', ['--feature'], ['--feature=']],
	[
		'--jobs requires a positive integer or auto.',
		['--jobs=0'],
		['--jobs=-1'],
		['--jobs=1.5'],
		['--jobs='],
		['--jobs=many']
	],
	[
		'--only requires a comma-separated list of check ids.',
		['--feature=alpha', '--only='],
		['--feature=alpha', '--only=green,']
	],
	['--checks requires a comma-separated list of check ids.', ['--checks='], ['--checks=green,']],
	[
		'--feature, --checks, --always, --list-features and --full are mutually exclusive.',
		['--full', '--always'],
		['--feature=alpha', '--checks=green'],
		['--list-features', '--full'],
		['--feature=alpha', '--list-features']
	],
	['--only narrows a --feature lot.', ['--only=green'], ['--checks=green', '--only=green']],
	['--full runs its checks one after another.', ['--full', '--jobs=2']],
	['--only names checks this lot does not hold: red, x', ['--feature=alpha', '--only=green,red,x']],
	['Unknown or duplicate JS suite argument: --other', ['--other']],
	['Unknown or duplicate JS suite argument: --full', ['--full', '--full']],
	[
		'Unknown or duplicate JS suite argument: --list-features',
		['--list-features', '--list-features']
	],
	['Unknown or duplicate JS suite argument: --feature=beta', ['--feature=alpha', '--feature=beta']],
	['Unknown or duplicate JS suite argument: --jobs=2', ['--jobs=1', '--jobs=2']],
	['Unknown or duplicate JS suite argument: --always', ['--always', '--always']],
	['Unknown or duplicate JS suite argument: --checks=red', ['--checks=green', '--checks=red']],
	[
		'Unknown or duplicate JS suite argument: --only=last',
		['--feature=alpha', '--only=green', '--only=last']
	]
])
	test(`refused: ${message}`, (t) => {
		for (const use of uses) {
			const { status, stdout, stderr, folder } = run(t, use);
			assert.deepEqual([status, stdout], [1, ''], use.join(' '));
			assert.ok(stderr.includes(`\nError: ${message}\n`), stderr);
			assert.deepEqual(fs.readdirSync(folder), []);
		}
	});
