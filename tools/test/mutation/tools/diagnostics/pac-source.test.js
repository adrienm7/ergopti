// tools/test/mutation/tools/diagnostics/pac-source.test.js

/**
 * ==============================================================================
 * MODULE: Native PAC Source Evidence Tests
 * DESCRIPTION: The ten-case transcript judge and serial envelope of
 * native_pac_source_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { envelope, ROOT, BUNDLE, open, close, start, pass } = require('./lib/envelope.cjs');
const h = require('./lib/harness.cjs');
const { pac, CLASS, METHODS, NAMES, PASSING, judge } = require('./lib/pac-source.cjs');
const [A, B] = NAMES;

test('the frozen inventory is exactly the reviewed one', () => {
	assert.deepEqual(pac.METHODS, { [CLASS]: METHODS });
	assert.deepEqual(pac.NAMES, NAMES);
});

test('one complete serial Selected run is admitted', () => {
	assert.deepEqual(judge(PASSING()), {
		schema: 1,
		cohort: 'native-pac-source',
		expected: 10,
		complete: true,
		observed: 10,
		swift_status: 0,
		capture_status: 0,
		errors: [],
		exit_status: 0
	});
	const spaced = PASSING().flatMap((line) => ['', ' ', line, 'narrative']);
	// Narrative between a closing frame and its count breaks the pair.
	assert.equal(judge(spaced).complete, false);
	assert.deepEqual(judge(PASSING().flatMap((line) => [line, '', '  '])).errors, []);
});

test('pipeline statuses decide the exit status', () => {
	const swift = judge(PASSING(), 3, 4);
	assert.deepEqual(swift.errors, ['incomplete-failed-or-skipped', 'pipeline-status']);
	assert.equal(swift.exit_status, 3);
	assert.equal(swift.swift_status, 3);
	assert.equal(swift.capture_status, 4);
	assert.equal(swift.complete, false);
	assert.equal(judge(PASSING(), 0, 4).exit_status, 4);
	assert.equal(judge([]).exit_status, 1);
});

test('the root must be the one Selected run', () => {
	const all = h.run({ [CLASS]: METHODS }, { root: 'All tests' });
	assert.deepEqual(judge(all).errors, ['selected-root', 'serial-native-cohort']);
	assert(judge([...PASSING(), open(ROOT)]).errors.includes('selected-root'));
	for (const verdict of ['passed', 'failed'])
		assert(judge([...PASSING(), close(ROOT, verdict)]).errors.includes('selected-root'));
	assert(judge([...PASSING(), open('All tests')]).errors.includes('selected-root'));
	for (const line of [' ' + open(ROOT), 'x ' + close(ROOT), ' ' + open('All tests')])
		assert(!judge([...PASSING(), line]).errors.includes('selected-root'), line);
});

test('the inventory requires each name exactly once', () => {
	const short = judge(h.run({ [CLASS]: METHODS.slice(1) }));
	assert(short.errors.includes('exact-ten-source-inventory'));
	assert.equal(short.observed, 9);
	const twice = judge(h.run({ [CLASS]: [...METHODS.slice(1), METHODS[1]] }));
	assert(twice.errors.includes('exact-ten-source-inventory'));
	const extra = judge(h.run({ [CLASS]: [...METHODS, 'testNew'] }));
	assert(extra.errors.includes('exact-ten-source-inventory'));
	assert.equal(extra.observed, 11);
});

test('the observed count saturates', () => {
	const lines = Array.from({ length: 65536 }, (_, i) => pass('n' + i));
	assert.equal(judge(lines).observed, 65535);
});

/** The transcript edits that the serial envelope alone must refuse. */
const serialRefused = (lines, why) =>
	assert(judge(lines).errors.includes('serial-native-cohort'), why);
const at = (lines, needle) => {
	const index = lines.findIndex((line) => line.includes(needle));
	assert(index >= 0, needle);
	return index;
};

test('every dropped, repeated or swapped frame breaks the serial cohort', () => {
	for (const [label, lines] of h.corruptions(PASSING()))
		assert.notDeepEqual(judge(lines).errors, [], label);
});

test('a suite closing with another verdict or during a case is refused', () => {
	for (const name of [ROOT, BUNDLE, CLASS]) {
		const lines = PASSING();
		lines[at(lines, `'${name}' passed`)] = close(name, 'failed');
		serialRefused(lines, name);
	}
});

test('frames the reader does not know are refused', () => {
	const insert = (needle, ...added) => {
		const lines = PASSING();
		lines.splice(at(lines, needle), 0, ...added);
		return lines;
	};
	for (const line of [
		'Test Suite nonsense',
		'Test Case nonsense',
		'Executed 1 test',
		'   Executed x',
		open('Other'),
		close('Other'),
		`${start(A)} x`,
		`${pass(A)} x`
	])
		serialRefused(insert(`'${CLASS}' passed`, line), line);
	for (const line of ['x Test Case y', 'x Executed 1', ' Test Suite y', 'narrative'])
		assert.deepEqual(judge(insert(`'${CLASS}' passed`, line)).errors, [], line);
});

test('every summary needs its exact count of clean tests', () => {
	const indexes = PASSING().flatMap((line, i) => (line.includes('Executed') ? [i] : []));
	assert.equal(indexes.length, 3);
	for (const i of indexes) {
		for (const [from, to] of [
			['Executed 10', 'Executed 9'],
			['Executed 10', 'Executed 11'],
			['with 0 failures', 'with 1 failure'],
			['(0 unexpected)', '(1 unexpected)'],
			['Executed', 'x Executed']
		]) {
			const lines = PASSING();
			lines[i] = lines[i].replace(from, to);
			serialRefused(lines, lines[i]);
		}
		const lines = PASSING();
		lines[i] = 'Executed 10 test, with 0 failure (0 unexpected) in 1';
		assert.deepEqual(judge(lines).errors, []);
	}
});

test('case durations and verdict words are exact', () => {
	for (const duration of ['1 second', '12 seconds', '1.5 seconds']) {
		const lines = PASSING();
		const i = at(lines, `${A}' passed`);
		lines[i] = lines[i].replace('0.001 seconds', duration);
		assert.deepEqual(judge(lines).errors, [], duration);
	}
});

/** The passing frames with the class opening in the head and its closing in the tail. */
function parts() {
	const { head, blocks, tail } = envelope({ [CLASS]: METHODS });
	const [block] = blocks;
	return {
		head: [...head, block[0]],
		cases: block.slice(1, -2),
		tail: [...block.slice(-2), ...tail]
	};
}

test('the envelope refuses reordered or foreign structure', () => {
	const { head, cases, tail } = parts();
	const good = [...head, ...cases, ...tail];
	assert.deepEqual(judge(good).errors, []);
	const variants = {
		'bundle before root': [open(BUNDLE), open(ROOT), open(CLASS), ...cases, ...tail],
		'suite before bundle': [open(ROOT), open(CLASS), open(BUNDLE), ...cases, ...tail],
		'suite before root': [open(CLASS), open(ROOT), open(BUNDLE), ...cases, ...tail],
		'root opened twice': [open(ROOT), ...good],
		'bundle opened twice': [open(ROOT), open(BUNDLE), open(BUNDLE), open(CLASS), ...cases, ...tail],
		'suite opened twice': [...head, open(CLASS), ...cases, ...tail],
		'suite reopened': [...head, ...cases, ...tail.slice(0, 2), open(CLASS), ...tail],
		'root reopened inside': [...head, open(ROOT), ...cases, ...tail],
		'bundle reopened inside': [...head, open(BUNDLE), ...cases, ...tail],
		'case before suite': [open(ROOT), open(BUNDLE), ...cases.slice(0, 2), open(CLASS), ...tail],
		'two cases running': [
			...head,
			start(A),
			start(B),
			pass(A),
			pass(B),
			...cases.slice(4),
			...tail
		],
		'case started twice': [...head, ...cases.slice(0, 2), ...cases, ...tail],
		'foreign case': [...head, ...cases, start(h.caseName(CLASS, 'testNew')), ...tail],
		'finish of another': [...head, start(A), pass(B), ...cases.slice(2), ...tail],
		'finish without start': [...head, pass(A), ...cases.slice(2), ...tail],
		'case outside the root': [...cases.slice(0, 2), ...head, ...cases.slice(2), ...tail],
		'case after the end': [...good, start(A), pass(A)],
		'suite opened after the end': [...good, open(CLASS)],
		'bundle closed before suite': [
			...head,
			...cases,
			...tail.slice(2, 4),
			...tail.slice(0, 2),
			...tail.slice(4)
		],
		'root closed before bundle': [
			...head,
			...cases,
			...tail.slice(0, 2),
			...tail.slice(4),
			...tail.slice(2, 4)
		],
		'root never closed': good.slice(0, -2),
		'root count missing': good.slice(0, -1),
		'extra suite closing': [...good, close(CLASS), h.COUNT_LINE(10)],
		'extra bundle closing': [...good, close(BUNDLE), h.COUNT_LINE(10)],
		'trailing suite left open': [...good, open('Other')]
	};
	for (const [label, lines] of Object.entries(variants)) serialRefused(lines, label);
});

test('a failed case is refused', () => {
	for (const verdict of ['failed', 'skipped']) {
		const lines = PASSING();
		const i = at(lines, `${A}' passed`);
		lines[i] = lines[i].replace(' passed ', ` ${verdict} `);
		assert.deepEqual(judge(lines).errors, ['incomplete-failed-or-skipped', 'serial-native-cohort']);
	}
});

test('the serial cohort alone refuses these envelopes', () => {
	const { head, cases, tail } = parts();
	const good = [...head, ...cases, ...tail];
	for (const [label, lines] of Object.entries({
		'suite closed during the last case': [
			...head,
			...cases.slice(0, -1),
			...tail.slice(0, 2),
			cases.at(-1),
			...tail.slice(2)
		],
		'second root closing': [...good, close(ROOT), h.COUNT_LINE(10)],
		'suite closing without a suite': [...good, close(CLASS)],
		'start over a running case': [...head, start(A), start(B), pass(B), ...cases.slice(4), ...tail],
		'case before its suite': [
			...head.slice(0, 2),
			...cases.slice(0, 2),
			head[2],
			...cases.slice(2),
			...tail
		],
		'a case never run': [...head, ...cases.slice(2), ...tail],
		'a start with trailing text': [...head, `${start(A)} x`, ...cases.slice(1), ...tail],
		'a finish with trailing text': [...head, start(A), `${pass(A)} x`, ...cases.slice(2), ...tail]
	}))
		serialRefused(lines, label);
	for (const line of [open('Other'), close('Other'), start(A), pass(A)])
		assert.deepEqual(judge([...head, ...cases, 'x ' + line, ...tail]).errors, [], line);
});

test('a missing root frame is not a Selected run', () => {
	for (const needle of [open(ROOT), close(ROOT)])
		assert(judge(PASSING().filter((line) => line !== needle)).errors.includes('selected-root'));
});

test('either failed status is a pipeline error', () => {
	assert(judge(PASSING(), 3, 0).errors.includes('pipeline-status'));
	assert(judge(PASSING(), 0, 3).errors.includes('pipeline-status'));
});
