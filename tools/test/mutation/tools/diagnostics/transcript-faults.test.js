// tools/test/mutation/tools/diagnostics/transcript-faults.test.js

/**
 * ==============================================================================
 * MODULE: Serial Transcript Fault Tests
 * DESCRIPTION: Every serial XCTest judge admits its passing transcript and
 * refuses each single fault of it; no test runs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { SCOPES, REGRESSION } = require('./lib/scopes.cjs');
const { faults } = require('./lib/transcript-faults.cjs');
// Also installs the fake qualification the managed judge reads.
const managed = require('./lib/managed-pac.cjs');

const JUDGES = {
	'native_pac_source_evidence.cjs': (module) => module.METHODS,
	'managed_http_pac_xctest_evidence.cjs': () => managed.COHORT,
	'item36_xctest_evidence.cjs': (module) => module.METHODS,
	'native_daemon_log_xctest_evidence.cjs': () => ({
		[SCOPES.daemon.cls]: SCOPES.daemon.methods
	}),
	'native_logger_numeric_xctest_evidence.cjs': () => ({
		[SCOPES.numeric.cls]: SCOPES.numeric.methods
	}),
	'native_logger_regression_xctest_evidence.cjs': () => REGRESSION
};

for (const [file, suites] of Object.entries(JUDGES)) {
	const module = require(h.diagnostics(`macos/xctest/${file}`));
	const passing = h.run(suites(module));
	// The managed cohort also reports two argument shapes before the frames.
	const shapes = file.startsWith('managed_') ? managed.SHAPES : [];
	const complete = (lines) => module.evaluate(h.text([...shapes, ...lines]), 0, 0).complete;

	test(`${file}: the passing transcript is admitted`, () => {
		assert.equal(complete(passing), true);
	});

	// XCTest writes « 1 test » and « 0 failure » in the singular on some hosts.
	if (!file.startsWith('native_logger_') && !file.startsWith('native_daemon_'))
		test(`${file}: singular count words are read`, () => {
			const singular = passing.map((line) =>
				line.replace(' tests,', ' test,').replace(' failures ', ' failure ')
			);
			assert.notDeepEqual(singular, passing);
			assert.equal(complete(singular), true);
		});

	test(`${file}: each single fault is refused`, () => {
		for (const [fault, lines] of faults(passing)) assert.equal(complete(lines), false, fault);
	});
}

// The inventory is judged on its own, whatever else the frames already broke.
test('item 36 calls a transcript with a wrong case inventory incomplete', () => {
	const module = require(h.diagnostics('macos/xctest/item36_xctest_evidence.cjs'));
	const broken = new Map(faults(h.run(module.METHODS)));
	for (const fault of [
		'a suite never opened',
		'a foreign case started',
		'a foreign case ended',
		'an end naming a foreign case'
	])
		assert.ok(
			module.evaluate(h.text(broken.get(fault)), 0, 0).errors.includes('incomplete'),
			fault
		);
});
