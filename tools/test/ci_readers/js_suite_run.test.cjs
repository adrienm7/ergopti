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
const path = require('node:path');
const test = require('node:test');
const { name } = require('../../lib/product/products.cjs');
const { TICK, says, GREEN, RED, run, ran, RULE, END } = require('./support/suite_run.cjs');

test('a green check, one after another: its lines and its journal', (t) => {
	const { status, stdout, stderr, home, journal } = run(t, [], { checks: [GREEN] });
	assert.deepEqual([status, stderr], [0, '']);
	assert.equal(
		stdout,
		[
			'host asked for test:js',
			'',
			`${name('layout', 'display_plus')} JS validation suite`,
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
