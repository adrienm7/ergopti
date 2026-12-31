// tools/test/ci_readers/false_greens_command.test.cjs

/**
 * ==============================================================================
 * MODULE: False-Green Command Tests
 * DESCRIPTION:
 * find-false-greens.cjs is a ratchet: without the counts it compares with, or without the
 * tests it scans, it was green. A damaged baseline, a count the baseline lacks, a mistyped
 * pattern and an empty tree are refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { COUNTS, run } = require('./support/false_greens_run.cjs');

const TAUTOLOGY = 'assert_true(true)\n';

test('a clean tree is within its baseline, and a new occurrence is over it', () => {
	const clean = run();
	assert.equal(clean.status, 0);
	assert.match(clean.output, /within baseline \(0 vs 0\)/);
	const over = run({ macos: TAUTOLOGY });
	assert.equal(over.status, 1);
	assert.match(over.output, /1 new occurrence\(s\) above baseline/);
	assert.match(over.output, /macos\/test_a\.lua:1/);
});

for (const [name, baseline, message] of [
	['is missing', null, /no such file/],
	['is damaged', '{"tautology": 0,', /JSON/],
	['is no object', 'null', /no count of tautology/],
	['lacks a count', JSON.stringify({ ...COUNTS, tautology: undefined }), /no count of tautology/],
	[
		'holds a count that is no number',
		JSON.stringify({ ...COUNTS, tautology: 'many' }),
		/no count of tautology/
	],
	[
		'holds a count below zero',
		JSON.stringify({ ...COUNTS, 'bare-try': -1 }),
		/no count of bare-try/
	]
])
	test(`a baseline that ${name} is refused, though nothing is over it`, () => {
		assert.throws(() => run({ baseline, macos: TAUTOLOGY }), message);
	});

test('an argument the command does not know is refused', () => {
	for (const argument of ['--pattern=tautologies', '--pattern=', '--lists', 'tautology'])
		assert.throws(() => run({ args: [argument], macos: TAUTOLOGY }), {
			message: `unknown argument ${argument}`
		});
});

test('one pattern is judged alone', () => {
	assert.equal(run({ args: ['--pattern=tautology'], macos: TAUTOLOGY }).status, 1);
	assert.equal(run({ args: ['--pattern=dead-test'], macos: TAUTOLOGY }).status, 0);
});

test('a tree without a test is refused', () => {
	assert.throws(() => run({ macos: null }), { message: /no test of macos in / });
});

test('the baseline is written with the counts of the scan', () => {
	const { status, written } = run({
		args: ['--update-baseline'],
		macos: TAUTOLOGY,
		baseline: JSON.stringify({ ...COUNTS, tautology: 2 })
	});
	assert.equal(status, 0);
	assert.equal(written, `${JSON.stringify({ ...COUNTS, tautology: 1 }, null, '\t')}\n`);
});

test('the same count is written again', () => {
	const baseline = JSON.stringify({ ...COUNTS, tautology: 1 });
	assert.equal(run({ args: ['--update-baseline'], macos: TAUTOLOGY, baseline }).status, 0);
});

test('a count that rises is said and not written', () => {
	const macos = `${TAUTOLOGY}it("a", function() end)\n`;
	assert.deepEqual(run({ args: ['--update-baseline'], macos }), {
		status: 1,
		output:
			'find-false-greens: a count only goes down, nothing written: tautology 0 -> 1, dead-test 0 -> 1',
		written: null
	});
	const alone = run({ args: ['--update-baseline'], macos: TAUTOLOGY });
	assert.equal(alone.status, 1, 'one count that rises is enough');
	assert.equal(alone.written, null);
});

test('no baseline is written over one that is missing', () => {
	assert.throws(() => run({ args: ['--update-baseline'], baseline: null }), {
		message: 'no such file'
	});
});
