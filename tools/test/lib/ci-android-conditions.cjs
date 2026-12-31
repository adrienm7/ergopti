// tools/test/lib/ci-android-conditions.cjs

/**
 * ==============================================================================
 * MODULE: Conditions Of The Android Steps
 * DESCRIPTION:
 * The only steps of the jobs that build the Android app that set an `if`, each
 * with exactly its own, for test-ci-pipeline-wiring.cjs.
 * ==============================================================================
 */

'use strict';

// Only a release is signed, uploaded and said to have failed; the report is always kept.
const CONDITIONS = [
	['Require the signing key of a release', "inputs.release == 'true'"],
	['Open the signing key of a release', "inputs.release == 'true'"],
	// Kept also after a refused install: the next run resumes a slow mirror (2026-12-30).
	['Keep the coverage report and the pictures of the screens', 'always()'],
	['Sign the APK of the release', "inputs.release == 'true'"],
	['Sign the light APK of the release', "inputs.release == 'true'"],
	['Upload the light APK as a release asset', "inputs.release == 'true'"],
	['Keep the fonts of the emojis between runs', "inputs.release == 'true'"],
	[
		'Install Python for the fonts',
		"inputs.release == 'true' && steps.fonts.outputs.cache-hit != 'true'"
	],
	[
		'Make the fonts of the emojis',
		"inputs.release == 'true' && steps.fonts.outputs.cache-hit != 'true'"
	],
	['Upload the APK as a release asset', "inputs.release == 'true'"],
	['Keep the App Bundle for Google Play', "inputs.release == 'true'"],
	[
		'Say what the release misses',
		"failure() && inputs.release == 'true' && steps.key.outcome == 'success'"
	]
];

/**
 * The declared conditions of every job that builds the app.
 * @param {...string[]} jobs The workflow and the name of each job.
 * @returns {string[][]} The workflow, the job, the step and its condition.
 */
const androidStepConditions = (...jobs) =>
	jobs.flatMap((job) => CONDITIONS.map((condition) => [...job, ...condition]));

module.exports = { androidStepConditions };
