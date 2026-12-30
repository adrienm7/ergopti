// tests/run_report.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: What A Run Prints
 * DESCRIPTION:
 * A person finds the error, the command that repeats it, and what did not run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { markedLines, redLines, summaryLines } = require('../src/run_report.cjs');

/** One result of a run. */
const result = (id, durationMs, more = {}) => ({
	check: { name: `the ${id}`, repro: `run ${id}` },
	durationMs,
	isGreen: true,
	skipped: [],
	...more
});
const ended = { status: 1, signal: null, errorCode: null, stdout: '', stderr: '' };
const numbered = (count) => Array.from({ length: count }, (_, index) => `line ${index + 1}`);

test('a long output shows both its ends and how much is missing', () => {
	const linesOf = (count) =>
		redLines(result('red', 1, { ...ended, stderr: numbered(count).join('\r\n') })).slice(3);
	const shown = (lines) => ['    stderr:', ...lines.map((line) => `    ${line}`), ''];
	assert.deepEqual(linesOf(24), shown(numbered(24)));
	const all = numbered(30);
	assert.deepEqual(
		linesOf(30),
		shown([...all.slice(0, 12), '... 6 lines omitted ...', ...all.slice(18)])
	);
	assert.deepEqual(linesOf(25)[13], '    ... 1 lines omitted ...');
});

test('how the process ended is always said', () => {
	const said = (more) => redLines(result('red', 1, { ...ended, ...more }));
	assert.deepEqual(said({ stdout: ' \n' }), [
		'  ✗ the red',
		'    reproduce: run red',
		'    process: status=1 signal=none error=none'
	]);
	assert.equal(
		said({ status: null, signal: 'SIGTERM' })[2],
		'    process: status=none signal=SIGTERM error=none'
	);
	assert.equal(
		said({ status: null, errorCode: 'ENOENT' })[2],
		'    process: status=none signal=none error=ENOENT'
	);
});

test('the lines of a case that did not run and of a measured bound are found', () => {
	const text = 'SKIP one\r\nnoise SKIP\nBOUND two\nSKIP three';
	assert.deepEqual(markedLines(text, { skipped: 'SKIP', measured: 'BOUND' }), {
		skipped: ['SKIP one', 'SKIP three'],
		measured: ['BOUND two']
	});
});

const RULE = '-'.repeat(50);

test('a green run names its slowest checks and what did not run', () => {
	const results = [
		result('quick', 1.5),
		result('partial', 3, { skipped: ['SKIP a', 'SKIP b'] }),
		result('slow', 20, { skipped: ['SKIP c'] })
	];
	assert.deepEqual(summaryLines(results, { noun: 'check', advice: 'more with --full' }), [
		'',
		'Slowest checks (child wall time):',
		'  20.000 ms — the slow',
		'    reproduce: run slow',
		'  3.000 ms — the partial',
		'    reproduce: run partial',
		'  1.500 ms — the quick',
		'    reproduce: run quick',
		'',
		RULE,
		'3 case(s) in 2 check(s) were NOT EXECUTED on this host:',
		'  - the partial (run partial)',
		'  - the slow (run slow)',
		'',
		'✅  All 3 check(s) passed.',
		'more with --full',
		''
	]);
	assert.deepEqual(summaryLines(results.slice(0, 1), { noun: 'check' }).slice(5), [
		RULE,
		'✅  All 1 check(s) passed.',
		''
	]);
	assert.deepEqual(
		results.map(({ durationMs }) => durationMs),
		[1.5, 3, 20],
		'the results keep their order'
	);
});

test('a red run lists every red, and ten slowest checks at most', () => {
	const results = Array.from({ length: 12 }, (_, index) =>
		result(`check${index}`, index, { isGreen: index > 1 })
	);
	const lines = summaryLines(results, { noun: 'check', advice: 'never said' });
	assert.equal(lines.filter((line) => line.includes(' ms — ')).length, 10);
	assert.deepEqual(lines.slice(lines.indexOf(RULE) + 1), [
		'❌  2/12 check(s) FAILED:',
		'',
		'  ✗ the check0',
		'    reproduce: run check0',
		'  ✗ the check1',
		'    reproduce: run check1'
	]);
});
