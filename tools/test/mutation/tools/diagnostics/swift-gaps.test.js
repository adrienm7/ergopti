// tools/test/mutation/tools/diagnostics/swift-gaps.test.js

/**
 * ==============================================================================
 * MODULE: Swift XCTest Judge Refusal Tests
 * DESCRIPTION: Transcripts, summaries and arguments the archive outcomes and
 * the verdict of swift_xctest_evidence.cjs must not take for a passing run.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { EXPIRY, SOURCE, STABLE_ID, fakeQualification } = require('./lib/fake-qualification.cjs');

const FAKE = require.resolve('./lib/fake-qualification.cjs');
fakeQualification({ owned: null });
const swift = h.fresh('swift_xctest_evidence.cjs');

const BREW = `-[${h.MODULE}Tests.HomebrewArchiveAcceptanceTests testRealBrewZIPInstallXZUpgradeAndRefusalsPreserveInstalledState]`;
const SPARKLE = `-[${h.MODULE}Tests.SparkleArchiveUpdateAcceptanceTests testActualSparkleTarXZUpdateRefusesWrongKeyPreservesOldAppAndRetriesThroughRelaunch]`;
const OTHERS = Array.from({ length: 10 }, (_, index) => `other${index}`);

const start = (name) => `Test Case '${name}' started.`;
const end = (name, result = 'passed') => `Test Case '${name}' ${result} (0.5 seconds).`;
const ran = (name, result) => [start(name), end(name, result)];
const count = (tests, failures = 0, skipped = '') =>
	`Executed ${tests} tests, with ${skipped}${failures} failures (0 unexpected) in 1 s`;
const root = (frames, summary, verdict = 'passed') => [
	"Test Suite 'All tests' started at x",
	...frames,
	`Test Suite 'All tests' ${verdict} at x`,
	summary
];
const outcomes = (lines, script = 0, tee = 0) =>
	swift.archiveOutcomes(h.text(lines), script, tee).map((receipt) => receipt.outcome);
const BOTH = [...ran(BREW), ...ran(SPARKLE)];
const PASS = ['PASS', 'PASS'];
const UNAVAILABLE = ['UNAVAILABLE', 'UNAVAILABLE'];

test('a summary of ten or more cases is read in each of its counts', () => {
	const many = OTHERS.flatMap((name) => ran(name));
	assert.deepEqual(outcomes(root([...BOTH, ...many], count(12))), PASS);
	const skipped = OTHERS.flatMap((name) => ran(name, 'skipped'));
	assert.deepEqual(
		outcomes(root([...BOTH, ...skipped], count(12, 0, '10 tests skipped and '))),
		PASS
	);
	const failed = OTHERS.flatMap((name) => ran(name, 'failed'));
	assert.deepEqual(outcomes(root([...BOTH, ...failed], count(12, 10), 'failed'), 1), PASS);
});

test('only whole frames and summaries are read', () => {
	assert.deepEqual(outcomes(root(BOTH, `x ${count(2)}`)), UNAVAILABLE);
	for (const [at, line] of [
		[0, `${start(BREW)} x`],
		[1, `${end(BREW)} x`]
	]) {
		const frames = [...BOTH];
		frames[at] = line;
		assert.deepEqual(outcomes(root(frames, count(2))), UNAVAILABLE, line);
	}
	// A line that only quotes the root verdict ends nothing.
	const quoted = [`note: All tests' passed at x`, ...BOTH];
	assert.deepEqual(outcomes(root(quoted, count(2))), PASS);
});

test('a case that ends before it starts is refused', () => {
	const frames = [start(BREW), end(SPARKLE), start(SPARKLE), end(BREW)];
	assert.deepEqual(outcomes(root(frames, count(2))), UNAVAILABLE);
});

test('failed cases the summary does not count are refused', () => {
	assert.deepEqual(
		outcomes(root([...ran(BREW, 'failed'), ...ran(SPARKLE)], count(2))),
		UNAVAILABLE
	);
	const two = [...ran(BREW, 'failed'), ...ran(SPARKLE, 'failed')];
	assert.deepEqual(outcomes(root(two, count(2, 1), 'failed'), 1), UNAVAILABLE);
});

test('a run of no case and a failed capture report nothing', () => {
	assert.deepEqual(outcomes(root([], count(0))), UNAVAILABLE);
	assert.deepEqual(outcomes(root(BOTH, count(2)), 0, 3), UNAVAILABLE);
});

test('a verdict needs every started case to end, and keeps an unnamed error', () => {
	const judge = (lines) => swift.evaluate(h.text(lines), 0, 0, '/repo');
	const half = judge(root([start(BREW), ...ran(SPARKLE)], count(2)));
	assert.equal(half.complete, false);
	const unnamed = judge([...root(BOTH, count(2)), 'error: ']);
	assert.deepEqual(unnamed.failures, [{ message: 'An error was reported without a message.' }]);
	const failed = root(BOTH, count(2));
	failed[5] = "Test Suite 'All tests' failed at x after Test Suite 'All tests' passed at y";
	assert.equal(judge(failed).complete, false);
});

const admitted = (mode, methods = { P: ['testP'], Q: ['testQ'] }) => ({
	mode,
	profile_id: STABLE_ID,
	expires_at: EXPIRY,
	artifact: { methods, path: 'x/B.swift', name: 'testB' }
});

test('a deferred PAC receipt separates the classes it skips', () => {
	const receipt = { ...admitted('deferred'), profile_id: 'auto', artifact: {} };
	const info = swift.pacQualification(receipt, { GITHUB_SHA: SOURCE }, new Date(0));
	const pattern = swift.pacSkipPattern(info, null);
	assert.match(pattern, /\[\.\]\(\?:\(\?:\w+(\|\w+)+\)\//);
});

test('the command line reads a receipt given alone, and only in its own shapes', (t) => {
	const directory = h.tmp(t);
	h.patch(t, process.env, { GITHUB_SHA: SOURCE });
	const pacFile = h.write(directory, 'pac', JSON.stringify(admitted('deferred')));
	const log = h.write(directory, 'log', h.text(root(BOTH, count(2))));
	const output = directory + '/v.json';
	swift.main([log, '0', '0', output, '--pac-qualification-receipt', pacFile], () => {});
	assert.equal(JSON.parse(fs.readFileSync(output, 'utf8')).qualification.status, 'deferred');
	const extra = h.cli(
		'swift_xctest_evidence.cjs',
		['--pac-skip-pattern', pacFile, '--brew-qualification-receipt'],
		{ preload: [FAKE], env: { DIAG_FAKE_QUALIFICATION: '{"owned":null}', GITHUB_SHA: SOURCE } }
	);
	assert.notEqual(extra.status, 0);
	// It is judged as a verdict call of the wrong shape, not answered with a pattern.
	assert.match(extra.stdout, /could not be judged/);
});
