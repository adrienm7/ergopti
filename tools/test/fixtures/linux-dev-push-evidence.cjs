// tools/test/fixtures/linux-dev-push-evidence.cjs

/**
 * ==============================================================================
 * MODULE: Linux Evidence Of A Dev Push
 * DESCRIPTION:
 * The cases of a dev push, which leaves the other distributions and package
 * formats to the complete run: what it must deliver, and that only it may leave
 * the rest out. test-linux-ci-evidence.cjs owns the evidence and calls this file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** @param {Object} tools The caller's plan and evidence helpers. */
module.exports = function devPushEvidence(tools) {
	const { DISTRO_JOB, KEPT, plan, planFixtures, verifyWith, wholeFixtures } = tools;
	// What a dev push leaves to the complete run is admitted for that push alone.
	const PUSH = plan('full');
	verifyWith(planFixtures(), PUSH);
	assert.throws(
		() => verifyWith(planFixtures(), null),
		/integration-linux-distros concluded skipped/
	);
	assert.throws(() => verifyWith(wholeFixtures(), PUSH), /is left to the complete run/);
	for (const subject of KEPT) {
		const state = planFixtures();
		for (const doc of state.evidence) delete doc.subjects[subject];
		state.evidence = state.evidence.filter((doc) => Object.keys(doc.subjects).length);
		assert.throws(() => verifyWith(state, PUSH), new RegExp(`no evidence for ${subject}`));
	}
	for (const result of ['failure', 'cancelled', 'success']) {
		const state = planFixtures();
		state.needs[DISTRO_JOB].result = result;
		assert.throws(() => verifyWith(state, PUSH), /is left to the complete run/);
	}
	const manual = structuredClone(PUSH);
	manual.context.event = 'workflow_dispatch';
	manual.context.selection = 'linux';
	verifyWith(wholeFixtures(), manual);
	assert.throws(() => verifyWith(planFixtures(), manual), /concluded skipped/);
};
