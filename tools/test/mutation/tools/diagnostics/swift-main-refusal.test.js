// tools/test/mutation/tools/diagnostics/swift-main-refusal.test.js

/**
 * ==============================================================================
 * MODULE: Swift XCTest Command Refusal Tests
 * DESCRIPTION: Runs swift_xctest_evidence.cjs cannot judge, and misordered
 * cases that must leave the native archive outcomes unavailable.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const swift = h.fresh('macos/xctest/swift_xctest_evidence.cjs');

const BREW = h.caseName(
	'HomebrewArchiveAcceptanceTests',
	'testRealBrewZIPInstallXZUpgradeAndRefusalsPreserveInstalledState'
);
const SPARKLE = h.caseName(
	'SparkleArchiveUpdateAcceptanceTests',
	'testActualSparkleTarXZUpdateRefusesWrongKeyPreservesOldAppAndRetriesThroughRelaunch'
);
const start = (name) => `Test Case '${name}' started.`;
const end = (name) => `Test Case '${name}' passed (0.5 seconds).`;
const OPENING = "Test Suite 'All tests' started at x";
const closing = (count) => [
	"Test Suite 'All tests' passed at x",
	`Executed ${count} tests, with 0 failures (0 unexpected) in 1 s`
];
const outcomes = (lines) =>
	swift.archiveOutcomes(h.text(lines), 0, 0).map((receipt) => receipt.outcome);
const UNAVAILABLE = ['UNAVAILABLE', 'UNAVAILABLE'];

test('a case started before the run leaves both archive cases unavailable', () => {
	const lines = [start(BREW), OPENING, end(BREW), start(SPARKLE), end(SPARKLE), ...closing(2)];
	assert.deepEqual(outcomes(lines), UNAVAILABLE);
});

test('a finished case started again and never ended is refused', () => {
	const other = h.caseName('OtherTests', 'testOther');
	const lines = [
		OPENING,
		start(BREW),
		end(BREW),
		start(SPARKLE),
		end(SPARKLE),
		start(BREW),
		start(other),
		end(other),
		...closing(3)
	];
	assert.deepEqual(outcomes(lines), UNAVAILABLE);
});

test('arguments that cannot be judged are reported with no pipeline status', () => {
	const logged = [];
	assert.equal(
		swift.main(['transcript', '0', '0'], (line) => logged.push(line)),
		1
	);
	const receipts = logged.slice(0, 2).map((line) => JSON.parse(line.slice(line.indexOf('{'))));
	for (const receipt of receipts) {
		assert.equal(receipt.outcome, 'UNAVAILABLE');
		assert.equal(receipt.script_status, 0);
		assert.equal(receipt.capture_status, 0);
	}
	assert.equal(logged.length, 3);
	assert.match(logged[2], /^::error title=Swift XCTest failure::Swift XCTest evidence could not/);
});

test('a root that ends twice stays refused when no second count follows', () => {
	const ran = [start(BREW), end(BREW), start(SPARKLE), end(SPARKLE)];
	const again = "Test Suite 'All tests' passed at y";
	assert.deepEqual(outcomes([OPENING, ...ran, ...closing(2), again, 'no count']), UNAVAILABLE);
});
