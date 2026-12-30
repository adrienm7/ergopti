// tools/test/ci_readers/report_reading.test.cjs

/**
 * ==============================================================================
 * MODULE: Reporter Reading Tests
 * DESCRIPTION:
 * What report.cjs reads in the output of a runner: its totals, its red and left out tests,
 * its timing rows and its slowest tests, for the AutoHotkey format and for the Lua one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { formatCount, parseResults, slowestTests } = require('../report.cjs');

const SKIP = ' # SKIP NOT EXECUTED: no screen';
const read = (...lines) => parseResults(lines.join('\n'));
/** One timing row of the Lua runner. */
const ROW = {
	schema: 1,
	id: 1,
	kind: 'case',
	status: 'pass',
	driver: 'linux',
	module: 'tests.a',
	name: 'one',
	timing_error: '',
	elapsed_ms: 3
};
const timing = (more = {}) => `# lua_timing ${JSON.stringify({ ...ROW, ...more })}`;

test('the totals of an AutoHotkey run', () => {
	const whole = {
		failures: [],
		passed: 12,
		failed: 0,
		not_executed: [],
		not_executed_count: 0,
		format: 'tap',
		counts_available: true,
		timings: [],
		timing_errors: [],
		slowest: []
	};
	assert.deepEqual(read('ok 1 - a', '# 12 passed, 0 failed.'), whole);
	for (const footer of [
		'# 12 passed, 0 failed',
		'#12\tpassed,  0  failed. ',
		'# 12 passed, 0 failed, 0 not executed.'
	])
		assert.deepEqual(read(footer), whole, footer);
	for (const other of [
		'# 12 passed, 0 failed..',
		'x # 12 passed, 0 failed.',
		'# 12 passed 0 failed',
		'# a passed, 0 failed'
	])
		assert.equal(read(other).counts_available, false, other);
	assert.deepEqual(parseResults('ok 1 - a\r\n# 12 passed, 0 failed.\r\n'), whole);
});

test('the totals of a Lua run', () => {
	const whole = read('Passed tests:  12', 'Failed tests:\t3 ');
	assert.deepEqual(
		[whole.format, whole.counts_available, whole.passed, whole.failed],
		['lua', true, 12, 3]
	);
	for (const other of [' Passed tests: 12', 'Passed tests: twelve', 'Passed tests: 12 of 13'])
		assert.equal(read(other, 'Failed tests: 3').counts_available, false, other);
});

test('totals that are cut, doubled or mixed count nothing', () => {
	const [tap, passed, failed] = ['# 1 passed, 2 failed.', 'Passed tests: 1', 'Failed tests: 2'];
	for (const [format, ...lines] of [
		['unknown'],
		['unknown', 'any text'],
		['tap', tap, tap],
		['lua', passed],
		['lua', failed],
		['lua', passed, passed, failed],
		['lua', passed, failed, failed],
		['unknown', tap, passed, failed],
		['unknown', tap, passed],
		['unknown', tap, failed]
	]) {
		const result = read(...lines);
		assert.deepEqual(
			[result.format, result.counts_available, result.passed, result.failed],
			[format, false, null, null],
			lines.join(' / ')
		);
	}
});

test('the red tests of each format, each named once', () => {
	assert.deepEqual(read('not ok 1 - a - why ', 'not ok  2  -  b', 'not ok 3 - a - why').failures, [
		'a - why',
		'b'
	]);
	assert.equal(read('not ok 1 - a').format, 'tap');
	const lua = read(
		'  FAIL one — why — more',
		'FAIL two - why',
		'\tFAIL three-four',
		'  FAIL one — again'
	);
	assert.deepEqual([lua.failures, lua.format], [['one', 'two', 'three-four'], 'lua']);
	for (const other of ['not ok a - b', 'x not ok 1 - a', 'FAILED one', 'a FAIL one', 'ok 1 - a'])
		assert.deepEqual(read(other).failures, [], other);
	// The totals say which format the run has, whatever a red line looks like.
	assert.equal(read('  FAIL one — why', '# 0 passed, 1 failed.').format, 'tap');
	assert.equal(read('not ok 1 - a', 'Passed tests: 0', 'Failed tests: 1').format, 'lua');
	assert.equal(read('not ok 1 - a', 'Passed tests: 0').format, 'lua');
	assert.equal(
		read('  FAIL one — why', '# 0 passed, 1 failed.', '# 0 passed, 1 failed.').format,
		'tap'
	);
});

test('a test that did not run is told with its reason, and never red', () => {
	const left = read(`ok 1 - a${SKIP}`, 'ok 2 - b', '# 1 passed, 0 failed, 4 not executed.');
	assert.deepEqual(
		[left.not_executed, left.not_executed_count, left.failures],
		[['a: no screen'], 4, []]
	);
	const unfinished = read(`ok 1 - a${SKIP}`, `ok 2 - b${SKIP}`);
	assert.deepEqual([unfinished.not_executed_count, unfinished.format], [2, 'tap']);
	assert.equal(read(`ok 1 - a${SKIP}`, '# 1 passed, 0 failed.').not_executed_count, 1);
	assert.deepEqual(read(`not ok 1 - a${SKIP}`).not_executed, []);
	assert.deepEqual(read(`x ok 1 - a${SKIP}`).not_executed, []);
});

test('the timing rows are read as they are written', () => {
	const failed = { ...ROW, id: 2, kind: 'module', status: 'fail', elapsed_ms: 0 };
	const { timings, timing_errors } = read(timing(), `  ${timing()}`, timing(failed));
	assert.deepEqual([timings, timing_errors], [[ROW, failed], []]);
});

test('a timing row the runner could not time is kept, and told', () => {
	const row = { ...ROW, elapsed_ms: null, timing_error: 'no clock' };
	const { timings, timing_errors } = read('a line', timing(row));
	assert.deepEqual(
		[timings, timing_errors],
		[[row], ['Timing input line 2: tests.a: one: no clock']]
	);
});

test('a damaged timing row is refused, with its line and why', () => {
	for (const broken of [
		{ schema: 2 },
		{ id: 0 },
		{ id: 1.5 },
		{ id: '1' },
		{ kind: 'file' },
		{ status: 'skip' },
		...['driver', 'module', 'name', 'timing_error'].map((key) => ({ [key]: 7 })),
		{ elapsed_ms: -1 },
		{ elapsed_ms: '3' },
		{ elapsed_ms: null },
		{ timing_error: 'no clock' }
	]) {
		const { timings, timing_errors } = read('', timing(broken));
		assert.deepEqual(
			[timings, timing_errors],
			[[], ['Timing input line 2: invalid timing record']],
			JSON.stringify(broken)
		);
	}
	assert.deepEqual(read('# lua_timing null').timing_errors, [
		'Timing input line 1: invalid timing record'
	]);
	assert.deepEqual(read('# lua_timing {').timing_errors, ['Timing input line 1: malformed JSON']);
});

test('the timing rows come from the bytes of the output, wherever its text comes from', () => {
	const bytes = Buffer.concat([
		Buffer.from('a\r\n# lua_timing "'),
		Buffer.from([0xff]),
		Buffer.from(`"\r\n${timing({ name: 'é' })}\n`)
	]);
	const result = parseResults(timing(), bytes);
	assert.deepEqual(result.timings, [{ ...ROW, name: 'é' }]);
	assert.deepEqual(result.timing_errors, ['Timing input line 2: invalid UTF-8']);
	assert.deepEqual(parseResults('a', timing({ name: 'é' })).timings, [{ ...ROW, name: 'é' }]);
});

test('the slowest tests of a run, ten at most', () => {
	const timed = (index, name, ms) => [`ok ${index} - ${name}`, `# duration_ms ${index} ${ms}`];
	assert.deepEqual(
		slowestTests(
			[
				...timed(1, `a${SKIP} `, '1.5'),
				'not ok 12 - b — why',
				'# duration_ms 12 20',
				'# duration_ms 7 99',
				'x ok 3 - c',
				'# duration_ms 3 99',
				'# duration_ms 12 fast'
			],
			[]
		),
		[
			{ name: 'b — why', elapsed_ms: 20 },
			{ name: 'a: no screen', elapsed_ms: 1.5 }
		]
	);
	const row = (kind, module, elapsed) => ({ kind, module, name: 'n', elapsed_ms: elapsed });
	assert.deepEqual(
		slowestTests(
			[],
			[
				row('case', 'm', 1),
				row('case', '', 2),
				row('module', 'm', 9),
				row('case', 'm', null),
				row('case', 'z', 0)
			]
		),
		[
			{ name: 'n', elapsed_ms: 2 },
			{ name: 'm: n', elapsed_ms: 1 },
			{ name: 'z: n', elapsed_ms: 0 }
		]
	);
	const twelve = Array.from({ length: 12 }, (_, at) => timed(at + 1, `t${at + 1}`, at + 1)).flat();
	assert.deepEqual(
		slowestTests(twelve, []).map(({ elapsed_ms }) => elapsed_ms),
		[12, 11, 10, 9, 8, 7, 6, 5, 4, 3]
	);
});

test('a count is written with its thousands apart', () => {
	for (const [count, text] of [
		[0, '0'],
		[999, '999'],
		[1000, '1\u202F000'],
		[1234567, '1\u202F234\u202F567']
	])
		assert.equal(formatCount(count), text);
});
