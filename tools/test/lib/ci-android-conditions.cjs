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

/** Those of install-android-tools, in every job that installs the tools. */
const ARCHIVE_CONDITIONS = [
	// Kept also after a refused install: the next run resumes a slow mirror (2026-12-30).
	['Name the used Ubuntu archive set', '${{ !cancelled() }}'],
	[
		'Save the Ubuntu archive cache',
		"${{ !cancelled() && steps.used.outputs.count != '0' && steps.used.outputs.key != steps.cache.outputs.cache-matched-key }}"
	]
];
// Only a release is signed, uploaded and said to have failed; the report is always kept.
const CONDITIONS = [
	['Require the signing key of a release', "inputs.release == 'true'"],
	['Open the signing key of a release', "inputs.release == 'true'"],
	...ARCHIVE_CONDITIONS,
	['Keep the coverage report and the pictures of the screens', 'always()'],
	['Sign the APK of the release', "inputs.release == 'true'"],
	['Sign the offline APK of the release', "inputs.release == 'true'"],
	['Upload the offline APK as a release asset', "inputs.release == 'true'"],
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

module.exports = { ARCHIVE_CONDITIONS, androidStepConditions };
