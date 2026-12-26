// tools/ci/verdicts/unit-verdict.cjs

/**
 * ==============================================================================
 * MODULE: Unit Stage Verdict
 * DESCRIPTION:
 * Admits a native lane whose later stages the change impact plan left out: the
 * persisted plan must run the lane and leave those stages out, and the Unit
 * stage must have passed. A lane that lost its later stages without the plan's
 * word fails here instead of ending green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const PublicationPlan = require('../release/publication-plan.cjs');

const UNIT_JOBS = Object.freeze({ windows: 'test-ahk', macos: 'test-hs', linux: 'test-linux' });

/**
 * Checks a lane's Unit stage against the persisted plan.
 * @param {string} lane windows, macos or linux.
 * @param {object} record A read publication plan record.
 * @param {object} env GITHUB_SHA, GITHUB_RUN_ID and NEEDS.
 * @returns {string} The admitted decision, for the log.
 */
function verdict(lane, record, env) {
	assert.ok(Object.hasOwn(UNIT_JOBS, lane), 'Unknown lane: ' + lane);
	PublicationPlan.validate(record);
	assert.equal(record.context.source_sha, env.GITHUB_SHA, 'The plan belongs to another source.');
	assert.equal(record.context.run_id, env.GITHUB_RUN_ID, 'The plan belongs to another run.');
	assert.equal(record.plan['lane_' + lane], 'true', 'The plan does not run this lane.');
	assert.equal(
		record.plan['tail_' + lane],
		'false',
		'The plan runs the later stages of this lane.'
	);
	const needs = JSON.parse(env.NEEDS);
	assert.deepEqual(
		Object.keys(needs),
		[UNIT_JOBS[lane]],
		'The verdict needs the Unit stage alone.'
	);
	assert.equal(needs[UNIT_JOBS[lane]].result, 'success', 'The Unit stage did not succeed.');
	return (
		'Unit rows passed (' +
		record.plan['unit_rows_' + lane] +
		'); no change since the last proof reaches the later stages.'
	);
}

if (require.main === module) {
	try {
		const [lane, file, ...rest] = process.argv.slice(2);
		if (!file || rest.length > 0) throw new Error('Usage: unit-verdict.cjs <lane> <plan.json>');
		console.log(verdict(lane, PublicationPlan.read(file), process.env));
	} catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}

module.exports = { verdict };
