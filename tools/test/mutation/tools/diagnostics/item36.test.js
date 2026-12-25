// tools/test/mutation/tools/diagnostics/item36.test.js

/**
 * ==============================================================================
 * MODULE: Item 36 Scoped Evidence Tests
 * DESCRIPTION: The serial transcript judge of item36_xctest_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { MODULE } = h;
const {
	evidence,
	ITEM36,
	NAMES,
	PASSING,
	errorsOf,
	index,
	edit,
	insert,
	A,
	B,
	STAGING,
	HOMEBREW,
	ROOT,
	BUNDLE,
	opening,
	closing,
	started,
	passed
} = require('./lib/item36.cjs');

test('the frozen inventory is exactly the reviewed one', () => {
	assert.deepEqual(evidence.METHODS, ITEM36);
	assert.deepEqual(evidence.NAMES, NAMES);
	assert.equal(NAMES.length, 24);
});

test('one complete serial Selected run is admitted', () => {
	const lines = PASSING();
	lines.splice(3, 0, '', '   ', 'free narrative text', ' error:none', 'x Test Case y', '  note');
	assert.deepEqual(evidence.evaluate(h.text(lines), 0, 0), {
		schema: 1,
		scope: 'item36-native-only',
		complete: true,
		full_package_qualified: false,
		script_status: 0,
		capture_status: 0,
		completed_methods: NAMES,
		errors: []
	});
	const long = h.run(ITEM36, { seconds: '12' }).map((line) => line.replace('(0.001)', '(9)'));
	assert.deepEqual(errorsOf(long), []);
});

test('pipeline statuses are canonical and must be zero', () => {
	for (const [script, tee] of [
		[1, 0],
		[0, 1],
		['255', 0],
		[10, 100]
	]) {
		const result = evidence.evaluate(h.text(PASSING()), script, tee);
		assert.deepEqual(result.errors, ['pipeline']);
		assert.equal(result.complete, false);
		assert.equal(result.script_status, Number(script));
		assert.equal(result.capture_status, Number(tee));
	}
	for (const bad of [256, '01', -1, '', '1.0', ' 1', '1 ', '1000', 'x1']) {
		const refusal = { message: 'Unadmitted item 36 pipeline status.' };
		assert.throws(() => evidence.evaluate('', bad, 0), refusal, String(bad));
		assert.throws(() => evidence.evaluate('', 0, bad), refusal, String(bad));
	}
});

test('each suite envelope rule rejects with its own label', () => {
	const has = (errors, label, why) => assert(errors.includes(label), why + ': ' + errors);
	const afterAll = (...added) => errorsOf([...PASSING(), ...added]);
	has(afterAll(opening(ROOT)), 'root', 'second root');
	has(insert(started(A), opening(ROOT)), 'root', 'root opened inside a suite');
	has(insert(passed(A), opening(ROOT)), 'root', 'root opened during a case');
	has(insert(opening(STAGING), opening(BUNDLE)), 'bundle', 'second bundle');
	has(errorsOf([opening(BUNDLE)]), 'bundle', 'bundle outside the root');
	has(errorsOf([opening(ROOT), opening(STAGING)]), 'suite', 'suite outside the bundle');
	has(errorsOf([opening(BUNDLE), opening(STAGING)]), 'suite', 'suite outside the root');
	has(insert(started(A), opening(HOMEBREW)), 'suite', 'nested suite');
	has(afterAll(opening(STAGING)), 'suite', 'suite after the root');
	has(
		errorsOf([opening(ROOT), opening(BUNDLE), started(A), opening(STAGING)]),
		'suite',
		'suite during a case'
	);
	has(insert(opening(STAGING), opening('OtherTests')), 'foreign-suite', 'foreign opening');
	has(insert(opening(STAGING), closing('OtherTests')), 'foreign-suite', 'foreign closing');
	has(
		edit(`'${STAGING}' passed`, () => closing(STAGING, 'failed')),
		'failed-suite',
		'failed'
	);
});

test('a suite cannot be reopened after it closed', () => {
	const errors = insert(closing(BUNDLE), opening(STAGING), closing(STAGING), h.COUNT_LINE(8));
	assert.deepEqual(errors, ['suite']);
});

test('closing rules are enforced for root, bundle and suite', () => {
	const open = [opening(ROOT), opening(BUNDLE)];
	const only = (lines, label) => assert(errorsOf(lines).includes(label), label + ' ' + lines);
	only([closing(ROOT)], 'root');
	only([...open, closing(ROOT)], 'root');
	only([closing(BUNDLE)], 'bundle');
	only([opening(ROOT), closing(BUNDLE)], 'bundle');
	only([...open, opening(STAGING), closing(BUNDLE)], 'bundle');
	only([...open, started(A), closing(BUNDLE)], 'bundle');
	// The root closes only once the bundle summary was read, with nothing open.
	const done = [...open, closing(BUNDLE), h.COUNT_LINE(24)];
	assert.deepEqual(errorsOf([...done, closing(ROOT), h.COUNT_LINE(24)]), ['incomplete']);
	only([...done, started(A), closing(ROOT)], 'root');
	only([opening(BUNDLE), closing(BUNDLE), h.COUNT_LINE(24), closing(ROOT)], 'root');
	only([...done, opening(STAGING), closing(ROOT)], 'root');
	// A suite closes only inside the root and between cases.
	const running = [...open, opening(STAGING)];
	only([...running, started(A), closing(STAGING)], 'suite');
	only([opening(STAGING), closing(STAGING)], 'suite');
	assert(!errorsOf([...running, closing(STAGING)]).includes('suite'));
});

test('case rules reject foreign, repeated, overlapping and misplaced starts', () => {
	const open = [opening(ROOT), opening(BUNDLE), opening(STAGING)];
	const labels = (...lines) => errorsOf(lines);
	assert.deepEqual(labels(...open, started(A)), ['incomplete']);
	assert.deepEqual(labels(started(A)), ['start', 'incomplete']);
	assert.deepEqual(labels(...open, started(A), started(B)), ['start', 'incomplete']);
	assert.deepEqual(labels(...open, started(`-[${MODULE}Tests.` + STAGING + ' testNew]')), [
		'start',
		'incomplete'
	]);
	assert.deepEqual(labels(...open, started(A), passed(A), started(A)), ['start', 'incomplete']);
	assert.deepEqual(labels(...open, started(NAMES[8])), ['start', 'incomplete']);
	assert.deepEqual(labels(...open, passed(A)), ['terminal', 'incomplete']);
	assert.deepEqual(labels(...open, started(A), passed(B)), ['terminal', 'incomplete']);
	assert.deepEqual(labels(passed(A)), ['terminal', 'incomplete']);
	for (const verdict of ['failed', 'skipped'])
		assert.deepEqual(
			edit(`${A}' passed`, (l) => l.replace('passed', verdict)),
			['failed-or-skipped-case']
		);
	assert.deepEqual(insert(closing(BUNDLE), passed(A)), ['terminal']);
});

test('a case finishing outside the root is refused', () => {
	assert.deepEqual(
		errorsOf([opening(ROOT), opening(BUNDLE), opening(STAGING), started(A)]).includes('terminal'),
		false
	);
	const lines = [...PASSING(), started(A), passed(A)];
	assert.deepEqual(errorsOf(lines), ['start', 'terminal']);
});

test('each summary must state its exact count without failures', () => {
	const summaries = PASSING()
		.map((line, at) => (line.includes('Executed') ? at : -1))
		.filter((at) => at >= 0);
	assert.equal(summaries.length, 5);
	for (const at of summaries) {
		const good = PASSING()[at];
		const total = Number(/Executed (\d+)/.exec(good)[1]);
		for (const bad of [
			good.replace(`Executed ${total}`, `Executed ${total + 1}`),
			good.replace(`Executed ${total}`, `Executed 0${total}`),
			good.replace('with 0 failures', 'with 1 failures'),
			good.replace('(0 unexpected)', '(1 unexpected)'),
			'noise ' + good.trim(),
			'other line'
		]) {
			const lines = PASSING();
			lines[at] = bad;
			assert(errorsOf(lines).includes('summary'), `${at} ${bad}`);
		}
		const spaced = PASSING();
		spaced.splice(at, 0, '', ' ');
		assert.deepEqual(errorsOf(spaced), []);
	}
});

test('a run missing its final summary is incomplete', () => {
	assert.deepEqual(errorsOf(PASSING().slice(0, -1)), ['incomplete']);
	assert.deepEqual(errorsOf([]), ['incomplete']);
});

test('a suite never run or a case never run is incomplete', () => {
	const without = { ...ITEM36 };
	delete without.HomebrewArchiveAcceptanceTests;
	assert.deepEqual(errorsOf(h.run(without)), ['summary', 'incomplete']);
	const short = {
		...ITEM36,
		ReleaseArchiveStagingTests: ITEM36.ReleaseArchiveStagingTests.slice(1)
	};
	assert.deepEqual(errorsOf(h.run(short)), ['summary', 'incomplete']);
});

test('stray frames, counts and diagnostics are refused', () => {
	for (const line of [
		'Test Suite nonsense',
		'Test Case nonsense',
		'  Executed 3 tests',
		'error: boom',
		'fatal error: boom',
		'/a.swift:1: error: boom',
		'x: fatal error: y'
	])
		assert.deepEqual(insert(opening(STAGING), line), ['unadmitted-test-frame'], line);
	for (const line of [
		` ${opening(ROOT)}`,
		`x ${started(A)}`,
		`${started(A)} x`,
		`x ${passed(A)}`,
		`x ${closing(ROOT)}`,
		'note Executed 3 tests',
		`${passed(A)} x`,
		'xerror: not a diagnostic'
	])
		assert.deepEqual(
			errorsOf([...PASSING(), line]),
			/^Test (Suite|Case) /.test(line) ? ['unadmitted-test-frame'] : [],
			line
		);
});

test('singular durations are terminal frames', () => {
	assert.deepEqual(
		edit(`${A}' passed`, () => `Test Case '${A}' passed (1 second).`),
		[]
	);
});

test('nothing may be opened over an open suite or case', () => {
	const has = (lines, label) => assert(errorsOf(lines).includes(label), label + ' ' + lines);
	has([opening(STAGING), opening(ROOT)], 'root');
	has([started(A), opening(ROOT)], 'root');
	has([opening(ROOT), opening(STAGING), opening(BUNDLE)], 'bundle');
	has([opening(ROOT), started(A), opening(BUNDLE)], 'bundle');
	has([opening(ROOT), opening(BUNDLE), opening(STAGING), opening(HOMEBREW)], 'suite');
});

test('nothing is admitted once the root closed early', () => {
	const early = [opening(ROOT), opening(BUNDLE), opening(STAGING)];
	const after = (running, line) =>
		errorsOf([...early, ...running, closing(ROOT), h.COUNT_LINE(24), line]);
	assert(after([], closing(BUNDLE)).includes('bundle'));
	assert(
		errorsOf([
			opening(ROOT),
			opening(BUNDLE),
			closing(ROOT),
			h.COUNT_LINE(24),
			closing(BUNDLE)
		]).includes('bundle')
	);
	assert(after([], closing(STAGING)).includes('suite'));
	assert(after([], started(A)).includes('start'));
	assert(after([started(A)], passed(A)).includes('terminal'));
});

test('each unfinished envelope alone makes the run incomplete', () => {
	assert.deepEqual(errorsOf(PASSING().slice(0, -2)), ['incomplete']);
	const noBundle = PASSING();
	noBundle.splice(index(noBundle, `'${BUNDLE}' passed`), 2);
	assert.deepEqual(errorsOf(noBundle), ['root', 'incomplete']);
	assert.deepEqual(errorsOf([...PASSING(), opening(STAGING)]), ['suite', 'incomplete']);
	assert.deepEqual(errorsOf([...PASSING(), started(A)]), ['start', 'incomplete']);
	assert.deepEqual(errorsOf([...PASSING(), closing(ROOT)]), ['root', 'incomplete']);
	assert.deepEqual(errorsOf([...PASSING(), opening(STAGING), closing(STAGING)]), [
		'suite',
		'incomplete'
	]);
});

test('only frozen names are reported as completed', () => {
	const result = evidence.evaluate(h.text([...PASSING(), passed('foreign')]), 0, 0);
	assert.deepEqual(result.completed_methods, NAMES);
});

test('every dropped, repeated or swapped frame is refused', () => {
	for (const [label, lines] of h.corruptions(PASSING()))
		assert.notDeepEqual(errorsOf(lines), [], label);
});
