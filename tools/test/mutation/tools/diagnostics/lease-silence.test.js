// tools/test/mutation/tools/diagnostics/lease-silence.test.js

/**
 * ==============================================================================
 * MODULE: Lease Silence Evidence Tests
 * DESCRIPTION: The one-case transcript judge, child status and epoch of
 * lease_silence_xctest_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { ROOT, BUNDLE } = require('./lib/envelope.cjs');
const { MODULE } = require('./lib/harness.cjs');
const h = require('./lib/harness.cjs');
const r = require('./lib/repo.cjs');
const lease = h.fresh('macos/xctest/lease_silence_xctest_evidence.cjs');

const SUITE = 'KarabinerLeaseWorkerTests';
const METHOD = 'testRealInnerSilenceExitZeroBecomesOuterFailureAfterReady';
const NAME = `-[${MODULE}Tests.${SUITE} ${METHOD}]`;
const count = (seconds = '17.752 (17.752)') =>
	`\t Executed 1 test, with 0 failures (0 unexpected) in ${seconds} seconds`;
const PASSING = (duration = '17.752') => [
	h.SUITE_LINE(ROOT, 'started'),
	h.SUITE_LINE(BUNDLE, 'started'),
	h.SUITE_LINE(SUITE, 'started'),
	`Test Case '${NAME}' started.`,
	`Test Case '${NAME}' passed (${duration} seconds).`,
	h.SUITE_LINE(SUITE, 'passed'),
	count(),
	h.SUITE_LINE(BUNDLE, 'passed'),
	count(),
	h.SUITE_LINE(ROOT, 'passed'),
	count()
];
const judge = (lines) => lease.evaluate(h.text(lines), 0, 0);
const errors = (lines) => judge(lines).errors;
const replaced = (at, line) => {
	const lines = PASSING();
	lines.splice(at, 1, line);
	return lines;
};

test('the frozen identities are exact', () => {
	assert.equal(lease.SUITE, SUITE);
	assert.equal(lease.METHOD, METHOD);
	assert.equal(lease.NAME, NAME);
	assert.equal(lease.FILTER, `(^|[.])${SUITE}[/.]${METHOD}$`);
});

test('one complete serial case yields the exact verdict', () => {
	const lines = PASSING();
	lines.splice(4, 0, '', '  ', 'narrative: error without colon', 'xerror: no', 'tests skippedx');
	assert.deepEqual(judge(lines), {
		schema: 1,
		scope: 'native-paired-lease-silence-only',
		complete: true,
		method: METHOD,
		observed: 1,
		case_duration_seconds: 17.752,
		script_status: 0,
		capture_status: 0,
		errors: [],
		native_karabiner_qualified: false,
		hammerspoon_scheduling_qualified: false,
		user_exit73_resolved: false,
		full_suite_qualified: false
	});
});

test('the native duration lies between the silence budget and one minute', () => {
	for (const good of ['17.5', '18', '60', '59.9999']) {
		assert.deepEqual(errors(PASSING(good)), [], good);
		assert.equal(judge(PASSING(good)).case_duration_seconds, Number(good));
	}
	for (const [bad, kept] of [
		['17.4999', 17.4999],
		['60.0001', null],
		['0', 0],
		['.5', null],
		['1e2', null]
	]) {
		const result = judge(PASSING(bad));
		assert(result.errors.includes('native-duration'), bad);
		assert.equal(result.case_duration_seconds, kept, bad);
	}
	const singular = replaced(4, `Test Case '${NAME}' passed (18 second).`);
	assert.deepEqual(errors(singular), []);
	for (const line of [
		`Test Case '${NAME}' passed (18 seconds). x`,
		`Test Case '${NAME}' passed (18 seconds)`,
		`Test Case '${NAME}' passed (18x seconds).`
	]) {
		const result = judge(replaced(4, line));
		assert.deepEqual(result.errors, ['native-duration', 'incomplete'], line);
		assert.equal(result.observed, 0);
		assert.equal(result.case_duration_seconds, null);
	}
});

test('each frame must be the expected one', () => {
	assert.deepEqual(errors(replaced(3, `Test Case '${NAME}' started. x`)), ['start']);
	assert.deepEqual(errors(replaced(0, h.SUITE_LINE('All tests', 'started'))), ['test-frame']);
	assert.deepEqual(errors(replaced(5, h.SUITE_LINE(SUITE, 'failed'))), ['test-frame']);
	assert.deepEqual(errors([...PASSING(), h.SUITE_LINE(ROOT, 'started')]), [
		'test-frame',
		'incomplete'
	]);
	const otherCase = replaced(4, "Test Case 'o' passed (18 seconds).");
	assert.deepEqual(errors(otherCase), ['test-frame', 'incomplete']);
	assert.equal(judge(otherCase).observed, 0);
	assert.deepEqual(errors(PASSING().slice(0, -1)), ['incomplete']);
	assert.deepEqual(errors([]), ['incomplete']);
	assert.equal(judge([]).observed, 0);
	for (const [label, lines] of h.corruptions(PASSING()))
		if (!/^swap [0-9]+ \t Executed/.test(label)) assert.notDeepEqual(errors(lines), [], label);
});

test('a summary is anchored and exact', () => {
	for (const good of ['17', '17.5', '17 (18)', '17.1 (18.25)'])
		assert.deepEqual(errors(replaced(6, count(good))), [], good);
	assert.deepEqual(errors(replaced(6, count().replace('1 test,', '1 tests,'))), []);
	for (const bad of [
		count() + ' x',
		' Executed 2 tests, with 0 failures (0 unexpected) in 1 seconds',
		count().replace('0 failures', '1 failures'),
		count().replace('0 unexpected', '1 unexpected'),
		count('x'),
		count('1 (x)')
	])
		assert.deepEqual(errors(replaced(6, bad)), ['summary'], bad);
	const lines = PASSING();
	lines.splice(5, 0, 'x ' + count().trim(), 'x Test Suite nonsense');
	assert.deepEqual(errors(lines), []);
});

test('native diagnostics and skips are refused', () => {
	for (const line of [
		'error: x',
		'fatal error: x',
		'/a.swift:1: error: x',
		'a: fatal error: x',
		'With 1 test skipped',
		'2 tests skipped'
	]) {
		const lines = PASSING();
		lines.splice(4, 0, line);
		assert.deepEqual(errors(lines), ['native-diagnostic'], line);
	}
});

test('pipeline statuses must be canonical and zero', () => {
	for (const [swift, capture] of [
		[1, 0],
		[0, 1],
		['255', 0]
	]) {
		const result = lease.evaluate(h.text(PASSING()), swift, capture);
		assert.deepEqual(result.errors, ['pipeline']);
		assert.equal(result.complete, false);
		assert.equal(result.script_status, Number(swift));
		assert.equal(result.capture_status, Number(capture));
	}
	for (const bad of [256, '01', -1, '', 'x1', '1x', '1000'])
		assert.throws(() => lease.evaluate('', bad, 0), {
			message: 'Lease silence pipeline status refused.'
		});
});

test('the direct Swift status is required besides the wrappers', () => {
	const good = h.text(PASSING());
	const direct = lease.evaluateDirect(good, 0, 0, 0);
	assert.equal(direct.complete, true);
	assert.equal(direct.swift_status, 0);
	assert.deepEqual(direct.errors, []);
	const failed = lease.evaluateDirect(good, 3, 0, 0);
	assert.equal(failed.complete, false);
	assert.equal(failed.swift_status, 3);
	assert.deepEqual(failed.errors, ['pipeline']);
	assert.deepEqual(lease.evaluateDirect(good, 3, 1, 0).errors, ['pipeline']);
	assert.deepEqual(lease.evaluateDirect(good, 0, 1, 0).errors, ['pipeline']);
});

test('the child status is one canonical line', () => {
	for (const [text, value] of [
		['0\n', 0],
		['1\n', 1],
		['10\n', 10],
		['255\n', 255]
	])
		assert.equal(lease.parseChildStatus(text), value);
	for (const bad of ['0', '01\n', ' 1\n', '1 \n', '1\n\n', 'x\n1\n', '1000\n', '-1\n', 1, null])
		assert.throws(() => lease.parseChildStatus(bad), {
			message: 'Lease silence direct child status refused.'
		});
	assert.throws(() => lease.parseChildStatus('256\n'), /pipeline status refused/);
	// An object that would stringify to a status is not text.
	assert.throws(() => lease.parseChildStatus({ toString: () => '1\n' }), /direct child status/);
});

test('the epoch is closed', () => {
	const good = [r.CANDIDATE, '1' + '0'.repeat(19), '999999', 'amd64'];
	assert.deepEqual(lease.context(...good), {
		candidate: good[0],
		run_id: good[1],
		run_attempt: good[2],
		architecture: 'amd64'
	});
	assert.equal(lease.context(r.CANDIDATE, '5', '1', 'arm64').architecture, 'arm64');
	for (const args of r.refusedEpochs())
		assert.throws(() => lease.context(...args), {
			message: 'Lease silence source epoch refused.'
		});
});

test('a repeated defect is named once', () => {
	const lines = replaced(6, ' Executed 2 tests');
	lines.splice(8, 1, ' Executed 3 tests');
	assert.deepEqual(errors(lines), ['summary']);
});

test('the duration comes only from a whole case frame', () => {
	const line = `Test Suite x Test Case '${NAME}' passed (18 seconds).`;
	const result = judge(replaced(4, line));
	assert.deepEqual(result.errors, ['test-frame', 'native-duration', 'incomplete']);
	assert.equal(result.case_duration_seconds, null);
});

test('a suite line that quotes a summary is not the summary', () => {
	const quoted = `Test Suite x ${count().trim()}`;
	assert.deepEqual(errors(replaced(6, quoted)), ['summary']);
});

test('a case longer than a minute reports no duration', () => {
	assert.equal(judge(PASSING('61')).case_duration_seconds, null);
});
