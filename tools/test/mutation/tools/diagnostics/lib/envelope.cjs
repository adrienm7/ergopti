// tools/test/mutation/tools/diagnostics/lib/envelope.cjs

/**
 * ==============================================================================
 * MODULE: Serial Envelope Frames
 * DESCRIPTION: Frame builders of one serial Selected run, shared by the strict envelope tests.
 * ==============================================================================
 */
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const h = require('./harness.cjs');

const ROOT = 'Selected tests';
const open = (name) => h.SUITE_LINE(name, 'started');
const close = (name, verdict = 'passed') => h.SUITE_LINE(name, verdict);
const start = (name) => `Test Case '${name}' started.`;
const pass = (name) => `Test Case '${name}' passed (0.1 seconds).`;

/**
 * The frames of a passing run, by part, so a test can reorder them.
 * @param {object} suites Suite name to method names.
 * @returns {{head: string[], blocks: string[][], cases: string[], tail: string[]}}
 */
function envelope(suites) {
	const total = Object.values(suites).reduce((sum, list) => sum + list.length, 0);
	const blocks = Object.entries(suites).map(([suite, methods]) => [
		open(suite),
		...methods.flatMap((m) => [start(h.caseName(suite, m)), pass(h.caseName(suite, m))]),
		close(suite),
		h.COUNT_LINE(methods.length)
	]);
	return {
		head: [open(ROOT), open(h.BUNDLE)],
		blocks,
		cases: blocks[0].slice(1, -2),
		tail: [close(h.BUNDLE), h.COUNT_LINE(total), close(ROOT), h.COUNT_LINE(total)]
	};
}

/**
 * Registers the rules both logger envelopes share.
 * @param {object} scope prefix, scope, total, suites (name to methods), judge(lines, swift,
 * capture) and refused(lines, why).
 */
function sharedEnvelopeTests({ prefix, scope, total, suites, judge, refused }) {
	const passing = () => h.run(suites);
	const firstSuite = Object.keys(suites)[0];

	test(`${prefix}one complete serial run yields the exact verdict`, () => {
		const verdict = {
			schema: 1,
			scope,
			expected: total,
			observed: total,
			complete: true,
			swift_status: 0,
			capture_status: 0,
			packaged_ollama_qualified: false,
			full_package_qualified: false,
			exit_status: 0
		};
		assert.deepEqual(judge(passing()), verdict);
		const noisy = passing().flatMap((line) => [line, '', '  ']);
		noisy.splice(3, 0, 'narrative', 'x Test Case y', ' Test Suite y', 'x Executed 1');
		assert.deepEqual(judge(noisy), verdict);
		// The suites may run in any order.
		assert.deepEqual(judge(h.run(Object.fromEntries(Object.entries(suites).reverse()))), verdict);
	});

	test(`${prefix}statuses decide the exit status`, () => {
		const swift = judge(passing(), 3, 4);
		assert.equal(swift.complete, false);
		assert.equal(swift.exit_status, 3);
		assert.equal(swift.swift_status, 3);
		assert.equal(swift.capture_status, 4);
		assert.equal(judge(passing(), 0, 4).exit_status, 4);
		assert.equal(judge(passing(), 0, 4).complete, false);
		assert.deepEqual([judge([]).exit_status, judge([]).observed], [1, 0]);
	});

	test(`${prefix}every dropped, repeated or swapped frame is refused`, () => {
		for (const [label, lines] of h.corruptions(passing())) refused(lines, label);
	});

	test(`${prefix}other roots, verdicts, durations and trailing text`, () => {
		refused(h.run(suites, { root: 'All tests' }), 'all tests root');
		refused(
			passing().map((line) => line.replace(firstSuite + "' s", "Other' s")),
			'foreign class'
		);
		for (const name of [ROOT, h.BUNDLE, firstSuite]) {
			const lines = passing();
			const i = lines.findIndex((line) => line.startsWith(`Test Suite '${name}' passed`));
			lines[i] = close(name, 'failed');
			refused(lines, 'failed ' + name);
		}
		const i = passing().findIndex((line) => line.includes("' passed ("));
		for (const [from, to] of [
			[' passed ', ' failed '],
			[' passed ', ' skipped '],
			['seconds).', 'seconds). x']
		]) {
			const lines = passing();
			lines[i] = lines[i].replace(from, to);
			refused(lines, to);
		}
		for (const duration of ['1 second', '12 seconds', '1.25 seconds']) {
			const lines = passing();
			lines[i] = lines[i].replace('0.001 seconds', duration);
			assert.equal(judge(lines).complete, true, duration);
		}
	});
}

module.exports = {
	sharedEnvelopeTests,
	ROOT,
	BUNDLE: h.BUNDLE,
	open,
	close,
	start,
	pass,
	envelope
};
