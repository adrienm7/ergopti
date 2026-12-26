// tools/ci/verdicts/ci-stage-status.cjs

/**
 * ==============================================================================
 * MODULE: CI Stage Status
 * DESCRIPTION:
 * Requires every job of the Windows or the Linux lane to have succeeded, before
 * the lane's verdict reads what each of them proved.
 *
 * FEATURES & RATIONALE:
 * 1. The jobs of a lane run side by side and the verdict needs each of them, so
 *    it reads their results straight from the scheduler. They used to run one
 *    stage after the other, although none took anything from the one before, and
 *    Windows then lasted 33 minutes instead of 17 (December 2026).
 * 2. A job of the lane that the verdict does not need, or one it needs that is no
 *    job of the lane, is refused: it would run and gate nothing.
 * 3. A job only a complete run makes must be skipped in the others, never red.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** The jobs of each lane, by stage. */
const JOBS = Object.freeze({
	windows: ['test-ahk', 'integration-ahk', 'e2e-ahk', 'package-windows', 'launch-windows'],
	linux: [
		'test-linux',
		'integration-linux',
		'integration-linux-distros',
		'e2e-linux',
		'package-linux',
		'install-linux'
	]
});
/** The jobs a dev push leaves to the complete run. */
const COMPLETE_ONLY_JOBS = Object.freeze(['integration-linux-distros']);

/**
 * Requires the result each job of a lane must have.
 * @param {string} platform windows or linux.
 * @param {string} raw The verdict's needs context, as JSON.
 * @param {string} isComplete 'true' in a complete run, 'false' otherwise.
 * @returns {Record<string, {result: string}>} The result of each job.
 */
function complete(platform, raw, isComplete) {
	assert.ok(Object.hasOwn(JOBS, platform), 'Unknown OS status lane');
	assert.ok(['true', 'false'].includes(isComplete), 'Unknown run level');
	const needs = JSON.parse(raw);
	const names = JOBS[platform];
	assert.deepEqual(
		Object.keys(needs).sort(),
		[...names].sort(),
		'The verdict must need every job of its lane'
	);
	// Every one that is wrong is named, so that a red lane tells its whole story.
	const wrong = names.flatMap((name) => {
		const isLeftOut = isComplete === 'false' && COMPLETE_ONLY_JOBS.includes(name);
		const wanted = isLeftOut ? 'skipped' : 'success';
		const { result } = needs[name];
		return result === wanted ? [] : [`${name} ended as ${result}, not ${wanted}`];
	});
	assert.deepEqual(wrong, [], wrong.join('; '));
	return Object.fromEntries(names.map((name) => [name, { result: needs[name].result }]));
}

function main() {
	const [command, platform] = process.argv.slice(2);
	assert.ok(process.argv.length === 4 && command === 'complete', 'Use complete and one OS');
	process.stdout.write(
		JSON.stringify(complete(platform, process.env.NEEDS, process.env.COMPLETE)) + '\n'
	);
}

module.exports = { JOBS, COMPLETE_ONLY_JOBS, complete };

if (require.main === module) {
	try {
		main();
	} catch (error) {
		console.error('::error::' + error.message);
		process.exitCode = 1;
	}
}
