// tools/test/ci_readers/ahk_suite_manifest.test.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Suite Manifest Tests
 * DESCRIPTION:
 * validate-ahk-suite-manifest.cjs reads the transcript of an AutoHotkey run as a plan every
 * test of which started and ended once. Each way a transcript is not whole is named.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const {
	NOT_EXECUTED_MARKER,
	validateAhkSuiteManifest
} = require('../validate-ahk-suite-manifest.cjs');

const COMMAND = path.join(__dirname, '..', 'validate-ahk-suite-manifest.cjs');
const SKIP = `${NOT_EXECUTED_MARKER}no screen`;
/** Two tests, the second red, timed. */
const RUN = [
	'1..2',
	'RUNNING 1/2 - first',
	'ok 1 - first',
	'# duration_ms 1 2.5',
	'RUNNING 2/2 - second — of two',
	'not ok 2 - second — of two — why',
	'# duration_ms 2 7',
	'# 1 passed, 1 failed.'
];
const UNTIMED = RUN.filter((line) => !line.startsWith('# duration'));
const judge = (lines) => validateAhkSuiteManifest(lines.join('\n'));
/** The run after some of its lines are replaced; undefined takes one away. */
const changed = (lines, changes) =>
	lines
		.map((line, at) => (at in changes ? changes[at] : line))
		.filter((line) => line !== undefined);

test('a whole run is complete, and each test keeps its name, verdict and time', () => {
	const whole = {
		complete: true,
		planned: 2,
		executed_count: 2,
		timed_count: 2,
		passed: 1,
		failed: 1,
		not_executed: 0,
		not_executed_cases: [],
		executed: [
			{ index: 1, name: 'first', status: 'ok', duration_ms: 2.5 },
			{ index: 2, name: 'second — of two', status: 'not ok', duration_ms: 7 }
		],
		errors: []
	};
	assert.deepEqual(judge(RUN), whole);
	assert.deepEqual(validateAhkSuiteManifest(`\uFEFF${RUN.join('\r\n\r\n')}\r\n`), whole);
	assert.deepEqual(judge(UNTIMED), {
		...whole,
		timed_count: 0,
		executed: whole.executed.map((entry) => ({ ...entry, duration_ms: null }))
	});
	assert.deepEqual(judge(['# a comment', ...RUN, 'any other text']), whole);
});

test('tests may end in another order, and are listed in the order of the plan', () => {
	const [plan, start1, end1, , start2, end2, , footer] = RUN;
	const { complete, executed } = judge([plan, start2, start1, end2, end1, footer]);
	assert.ok(complete);
	assert.deepEqual(
		executed.map(({ index }) => index),
		[1, 2]
	);
});

test('a test the host could not run is counted apart, with its reason', () => {
	const lines = [
		'1..3',
		'RUNNING 3/3 - third # SKIP NOT EXECUTED: x',
		`ok 3 - third # SKIP NOT EXECUTED: x${SKIP}`,
		'RUNNING 1/3 - first',
		`ok 1 - first${SKIP}`,
		'RUNNING 2/3 - second',
		'ok 2 - second',
		'# 1 passed, 0 failed, 2 not executed.'
	];
	const manifest = judge(lines);
	assert.deepEqual(manifest.errors, []);
	assert.deepEqual(
		[manifest.passed, manifest.failed, manifest.not_executed, manifest.executed_count],
		[1, 0, 2, 3]
	);
	assert.deepEqual(manifest.not_executed_cases, [
		{ index: 1, name: 'first', reason: 'no screen' },
		{ index: 3, name: 'third # SKIP NOT EXECUTED: x', reason: 'no screen' }
	]);
	assert.deepEqual(judge(changed(lines, { 4: `ok 1 - first${NOT_EXECUTED_MARKER} ` })).errors, [
		'not-executed result 1 has no reason'
	]);
	// A red test that quotes the marker did run, and is red.
	const red = judge([
		'1..1',
		'RUNNING 1/1 - a',
		`not ok 1 - a — b${SKIP}`,
		'# 0 passed, 1 failed.'
	]);
	assert.deepEqual([red.errors, red.failed, red.not_executed], [[], 1, 0]);
});

for (const [name, lines, errors] of [
	[
		'no plan',
		UNTIMED.slice(1),
		[
			'expected one TAP plan, found 0',
			'RUNNING ordinal 1 is outside plan 1..0',
			'RUNNING ordinal 2 is outside plan 1..0',
			'result ordinal 1 is outside plan 1..0',
			'result ordinal 2 is outside plan 1..0',
			'footer covers 2 tests, expected 0'
		]
	],
	[
		'two plans',
		['1..2', ...UNTIMED],
		[
			'expected one TAP plan, found 2',
			'RUNNING ordinal 1 is outside plan 1..0',
			'RUNNING ordinal 2 is outside plan 1..0',
			'result ordinal 1 is outside plan 1..0',
			'result ordinal 2 is outside plan 1..0',
			'footer covers 2 tests, expected 0'
		]
	],
	['no footer', UNTIMED.slice(0, -1), ['expected one terminal footer, found 0']],
	['two footers', [...UNTIMED, '# 1 passed, 1 failed.'], ['expected one terminal footer, found 2']],
	[
		'a footer of another shape',
		changed(UNTIMED, { 5: '# 1 passed, 1 failed' }),
		['expected one terminal footer, found 0']
	],
	[
		'a footer that says no test was left out',
		changed(UNTIMED, { 5: '# 1 passed, 1 failed, 0 not executed.' }),
		['expected one terminal footer, found 0']
	],
	[
		'a test that never started',
		changed(UNTIMED, { 1: undefined }),
		['planned test 1/2 never started']
	],
	[
		'a test that never ended',
		changed(UNTIMED, { 4: undefined }),
		['planned test 2/2 has no terminal result', 'footer 1/1/0 disagrees with results 1/0/0']
	],
	[
		'a test that started twice',
		[...UNTIMED, 'RUNNING 1/2 - first'],
		['duplicate RUNNING ordinal 1']
	],
	['a test that ended twice', [...UNTIMED, 'ok 1 - first'], ['duplicate result ordinal 1']],
	[
		'another total',
		changed(UNTIMED, { 1: 'RUNNING 1/3 - first' }),
		['RUNNING 1 declared total 3, expected 2']
	],
	[
		'another name',
		changed(UNTIMED, { 2: 'ok 1 - other' }),
		['result ordinal 1 does not match RUNNING name "first"']
	],
	[
		'a green test with a diagnostic',
		changed(UNTIMED, { 2: 'ok 1 - first — why' }),
		['result ordinal 1 does not match RUNNING name "first"']
	],
	[
		'a red name cut short',
		changed(UNTIMED, { 4: 'not ok 2 - second' }),
		['result ordinal 2 does not match RUNNING name "second — of two"']
	],
	[
		'a footer of other counts',
		changed(UNTIMED, { 5: '# 2 passed, 0 failed.' }),
		['footer 2/0/0 disagrees with results 1/1/0']
	],
	[
		'a footer that adds a green test',
		changed(UNTIMED, { 5: '# 2 passed, 1 failed.' }),
		['footer 2/1/0 disagrees with results 1/1/0', 'footer covers 3 tests, expected 2']
	],
	[
		'a footer that hides a red test',
		changed(UNTIMED, { 5: '# 1 passed, 0 failed.' }),
		['footer 1/0/0 disagrees with results 1/1/0', 'footer covers 1 tests, expected 2']
	],
	[
		'a footer that adds one left out',
		changed(UNTIMED, { 5: '# 1 passed, 1 failed, 1 not executed.' }),
		['footer 1/1/1 disagrees with results 1/1/0', 'footer covers 3 tests, expected 2']
	],
	[
		'a test before the plan',
		[...UNTIMED, 'RUNNING 0/2 - zero', 'ok 0 - zero'],
		[
			'RUNNING ordinal 0 is outside plan 1..2',
			'result ordinal 0 is outside plan 1..2',
			'footer 1/1/0 disagrees with results 2/1/0'
		]
	],
	[
		'a test after the plan',
		[...UNTIMED, 'RUNNING 3/2 - three', 'ok 3 - three'],
		[
			'RUNNING ordinal 3 is outside plan 1..2',
			'result ordinal 3 is outside plan 1..2',
			'footer 1/1/0 disagrees with results 2/1/0'
		]
	],
	['a test without its time', changed(RUN, { 6: undefined }), ['planned test 2/2 has no duration']],
	['a time given twice', [...RUN, '# duration_ms 2 7'], ['duplicate duration ordinal 2']],
	[
		'a time before its test ended',
		changed(RUN, { 2: RUN[3], 3: RUN[2] }),
		['duration ordinal 1 precedes its terminal result']
	],
	[
		'a time before the plan',
		[...RUN, '# duration_ms 0 1'],
		['duration ordinal 0 precedes its terminal result', 'duration ordinal 0 is outside plan 1..2']
	],
	[
		'a time after the plan',
		[...RUN, '# duration_ms 3 1'],
		['duration ordinal 3 precedes its terminal result', 'duration ordinal 3 is outside plan 1..2']
	],
	[
		'a time that is no number',
		changed(RUN, { 3: '# duration_ms 1 fast' }),
		['malformed duration comment: # duration_ms 1 fast', 'planned test 1/2 has no duration']
	],
	[
		'a time without its test',
		changed(RUN, { 3: '# duration_ms' }),
		['malformed duration comment: # duration_ms', 'planned test 1/2 has no duration']
	],
	[
		'a time of a test past every number',
		[...RUN, `# duration_ms ${'9'.repeat(17)} 1`],
		[`malformed duration comment: # duration_ms ${'9'.repeat(17)} 1`]
	],
	[
		'a time past every number',
		[...RUN, `# duration_ms 1 ${'9'.repeat(400)}`],
		[`malformed duration comment: # duration_ms 1 ${'9'.repeat(400)}`]
	]
])
	test(`a run with ${name} is not whole`, () => {
		const { complete, errors: found } = judge(lines);
		assert.equal(complete, false);
		assert.deepEqual(found, errors);
	});

test('a plan larger than the run is told once, and not counted through', () => {
	const { errors } = judge(changed(UNTIMED, { 0: `1..${'9'.repeat(15)}` }));
	assert.equal(errors[0], `TAP plan ${'9'.repeat(15)} exceeds 4 available execution records`);
	assert.ok(errors.length < 12, `${errors.length} errors`);
	assert.ok(
		judge(changed(UNTIMED, { 0: `1..${'9'.repeat(20)}` })).errors.includes(
			'The TAP plan is not a safe integer.'
		)
	);
});

// ===================================
// ===================================
// ======= 1/ The command ============
// ===================================
// ===================================

/** Runs the command over a transcript. */
function command(t, lines, { github = '', args } = {}) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-manifest-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const [input, json] = ['tap.txt', 'manifest.json'].map((name) => path.join(folder, name));
	if (lines) fs.writeFileSync(input, lines.join('\n'));
	const { status, stdout, stderr } = spawnSync(
		process.execPath,
		[COMMAND, ...(args ?? ['--input', input, '--json', json])],
		{ encoding: 'utf8', cwd: folder, env: { ...process.env, GITHUB_ACTIONS: github } }
	);
	const written = fs.existsSync(json) ? fs.readFileSync(json, 'utf8') : null;
	return { status, stdout, stderr, written, input };
}

test('the command accepts a whole run and writes its manifest', (t) => {
	const { status, stdout, stderr, written } = command(t, RUN);
	assert.deepEqual([status, stderr], [0, '']);
	assert.equal(stdout, 'AHK execution manifest complete: 2/2 terminal results.\n');
	assert.equal(written, `${JSON.stringify(judge(RUN), null, 2)}\n`);
});

test('the command refuses a cut run and names the first twenty reasons', (t) => {
	const cut = RUN.slice(0, 5);
	const { status, stdout, stderr, written } = command(t, cut);
	assert.deepEqual([status, stdout], [1, '']);
	assert.equal(
		stderr,
		`AHK execution manifest incomplete (1/2).\n${judge(cut)
			.errors.map((error) => `  - ${error}\n`)
			.join('')}`
	);
	assert.equal(JSON.parse(written).complete, false);
	const many = ['1..1', ...Array.from({ length: 30 }, () => 'RUNNING 1/1 - a')];
	assert.equal(
		command(t, many)
			.stderr.split('\n')
			.filter((line) => /^ {2}- /.test(line)).length,
		20
	);
});

test('GitHub reads each reason on one line of the output', (t) => {
	const lines = ['1..1', 'RUNNING 1/1 - 100% a', 'ok 1 - b', '# 1 passed, 0 failed.'];
	const { stdout, stderr } = command(t, lines, { github: 'true' });
	const reason = 'result ordinal 1 does not match RUNNING name "100% a"';
	assert.equal(
		stdout,
		`::error::AHK execution manifest incomplete (1/1).\n::error::  - ${reason.replace('%', '%25')}\n`
	);
	assert.equal(stderr, `AHK execution manifest incomplete (1/1).\n  - ${reason}\n`);
});

test('the tests that did not run are named, and annotated on GitHub', (t) => {
	const lines = [
		'1..1',
		'RUNNING 1/1 - 5% a',
		`ok 1 - 5% a${SKIP}`,
		'# 0 passed, 0 failed, 1 not executed.'
	];
	const told = 'AHK cases NOT EXECUTED on this host (not passed): 1\n';
	const complete = 'AHK execution manifest complete: 1/1 terminal results.\n';
	const named = '  - NOT EXECUTED 1: 5% a: no screen\n';
	const local = command(t, lines);
	assert.deepEqual([local.status, local.stdout], [0, complete + told + named]);
	assert.equal(
		command(t, lines, { github: 'true' }).stdout,
		`${complete}${told}::warning title=AHK case NOT EXECUTED::5%25 a: no screen\n${named}`
	);
});

test('the command needs a file it can read', (t) => {
	for (const args of [[], ['--input'], ['--json', 'x.json']]) {
		const { status, stdout, stderr } = command(t, null, { args });
		assert.deepEqual([status, stdout], [2, '']);
		assert.match(stderr, /^Usage: node validate-ahk-suite-manifest\.cjs --input /);
	}
	const absent = command(t, null);
	assert.equal(absent.status, 2);
	assert.match(absent.stderr, /^AHK execution manifest unavailable: ENOENT/);
	assert.equal(absent.written, null);
	const alone = command(t, RUN);
	const kept = command(t, null, { args: ['--input', path.resolve(COMMAND), '--json'] });
	assert.equal(alone.status, 0);
	assert.equal(kept.status, 1);
});
