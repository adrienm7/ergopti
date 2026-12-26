// tools/test/lib/ci-release-jobs.cjs

/**
 * ==============================================================================
 * MODULE: Release Workflow Jobs
 * DESCRIPTION:
 * The jobs of the release workflow and of the macOS update proof it calls, as
 * the pipeline wiring check requires them: their names, what Publish waits for
 * and the condition each release job must keep.
 *
 * FEATURES & RATIONALE:
 * 1. Publish waits for the promotional film it publishes as an asset, and for
 *    the published macOS applications to have updated to this source.
 * 2. Those two run for a release only, as Publish does; a status function in
 *    their condition would let a release go out after a red one.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../../lib/repo-paths.cjs');

const UPDATE_PROOF_BOX = repoPaths.rel('github.workflows', 'macos-update-proof.yml');

/** What Publish needs, in the workflow's order. */
const RELEASE_NEEDS = Object.freeze([
	'publication-plan',
	'promo-film',
	'android-apk',
	'macos-update'
]);

/** The jobs only a release runs. */
const RELEASE_ONLY_JOBS = Object.freeze(['promo-film', 'android-apk', 'macos-update', 'release']);

/** The display names, rendered as 'Release / <name>' under ci.yml's Release caller. */
const RELEASE_JOB_NAMES = Object.freeze({
	'publication-plan': 'Verify all lanes and original plan',
	'promo-film': 'Render the promotional film',
	'android-apk': 'Android APK',
	'macos-update': 'Update the published applications',
	release: 'Publish'
});

const UPDATE_PROOF_JOB_NAMES = Object.freeze({
	build: 'Build the application to update to',
	update: 'Update a published application'
});

/**
 * The start of a release-only job that follows the publication preflight.
 * @param {string} id The job's id.
 * @returns {string}
 */
function afterPreflight(id) {
	return `    name: '${RELEASE_JOB_NAMES[id]}'\n    needs: [publication-plan]\n`;
}

/**
 * Each release-only job with a status function in its condition, which the
 * pipeline wiring check must refuse.
 * @param {string} releaseIf The condition of a release-only job.
 * @returns {Array<[string, string, string]>} What is wrong, the valid text, the wrong text.
 */
function statusFunctionFixtures(releaseIf) {
	const starts = {
		release: `    needs: [${RELEASE_NEEDS.join(', ')}]\n`,
		'promo-film': afterPreflight('promo-film'),
		'android-apk': afterPreflight('android-apk'),
		'macos-update': afterPreflight('macos-update')
	};
	return RELEASE_ONLY_JOBS.map((id) => [
		`a status function in the condition of ${id}`,
		`${starts[id]}    if: ${releaseIf}\n`,
		`${starts[id]}    if: \${{ always() && ${releaseIf} }}\n`
	]);
}

module.exports = {
	RELEASE_JOB_NAMES,
	RELEASE_NEEDS,
	RELEASE_ONLY_JOBS,
	UPDATE_PROOF_BOX,
	UPDATE_PROOF_JOB_NAMES,
	afterPreflight,
	statusFunctionFixtures
};
