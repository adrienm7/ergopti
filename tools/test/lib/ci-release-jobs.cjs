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
 * 2. It waits too for what the phones download: an application released without
 *    its words is broken. Those wait for every verdict before them.
 * 3. The packages of the phones come after those files, which the offline ones
 *    carry. A red one holds a stable release back; a prerelease goes on without it.
 * 4. All of them run for a release only, as Publish does; a status function in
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
	'computer-words',
	'phone-files',
	'phone-files-read',
	'macos-update',
	'language-files',
	'emoji-fonts',
	'android-apk',
	'ios-packages'
]);

/** What a job needs as the workflow writes it, one line each: these no longer fit on one. */
const listed = (ids) => `    needs:\n${ids.map((id) => `      - ${id}\n`).join('')}`;
const RELEASE_NEEDS_TEXT = listed(RELEASE_NEEDS);

/** What the two publications for the phones wait for: every verdict of the computers. */
const RELEASE_VERDICTS = Object.freeze([
	'publication-plan',
	'promo-film',
	'computer-words',
	'phone-files',
	'phone-files-read',
	'macos-update'
]);

/** What the packages of the phones wait for: the published files of the languages. */
const PACKAGE_NEEDS = Object.freeze(['publication-plan', 'language-files']);

/** When a red package, or the words of the computers, lets the release go on, and what its action is told. */
const PACKAGE_RULES = Object.freeze({
	goesOn: "${{ needs.publication-plan.outputs.prerelease == 'true' }}",
	required: "${{ needs.publication-plan.outputs.prerelease != 'true' }}"
});

/** What makes and reads the files of a prerelease; a stable release publishes its own further down. */
const PRERELEASE_ONLY = "needs.publication-plan.outputs.prerelease == 'true'";

/** The steps that make them, each with when the release goes on without it. */
const PACKAGE_STEPS = Object.freeze({
	'Test the Android keyboard and sign its APK': PACKAGE_RULES.goesOn,
	'Build and check the iOS packages': PACKAGE_RULES.goesOn,
	'Make the word files of the computers': PACKAGE_RULES.goesOn
});

/** The jobs only a release runs. */
const RELEASE_ONLY_JOBS = Object.freeze([...RELEASE_NEEDS.slice(1), 'release']);

/** The display names, rendered as 'Release / <name>' under ci.yml's Release caller. */
const RELEASE_JOB_NAMES = Object.freeze({
	'publication-plan': 'Verify all lanes and original plan',
	'promo-film': 'Render the promotional film',
	'computer-words': 'Words of the computers',
	'phone-files': 'Language files of a prerelease',
	'phone-files-read': 'Read them as ${{ matrix.phone }} does',
	'macos-update': 'Update the published applications',
	'language-files': 'Language files of the phones',
	'emoji-fonts': 'Emoji fonts of the phones',
	'android-apk': 'Android APK',
	'ios-packages': 'iOS packages',
	release: 'Publish'
});

const LANGUAGE_FILES_BOX = repoPaths.rel('github.workflows', 'publish-language-files.yml');
const EMOJI_FONTS_BOX = repoPaths.rel('github.workflows', 'publish-emoji-fonts.yml');
const ADMITTED = "steps.admit.outputs.publish == 'true'";
const CHANGED = `${ADMITTED} && steps.make.outputs.release != 'unchanged'`;
const ABSENT = "steps.look.outputs.publish == 'true'";

/** The steps a prerelease goes through without: nothing of the phones is published then. */
const PHONE_STEP_CONDITIONS = Object.freeze([
	[LANGUAGE_FILES_BOX, 'publish', 'Make the files that changed', ADMITTED],
	[LANGUAGE_FILES_BOX, 'publish', 'Sign their catalog', CHANGED],
	[LANGUAGE_FILES_BOX, 'publish', 'Create their release', CHANGED],
	[LANGUAGE_FILES_BOX, 'publish', 'Read them back, then move the catalog', CHANGED],
	[EMOJI_FONTS_BOX, 'publish', 'Look for the fonts already published', ADMITTED],
	[EMOJI_FONTS_BOX, 'publish', 'Install Python', ABSENT],
	[EMOJI_FONTS_BOX, 'publish', 'Make the fonts the app expects', ABSENT],
	[EMOJI_FONTS_BOX, 'publish', 'Create their release', ABSENT]
]);

/**
 * The conditional steps of the packages and of the words of the computers. Only a release is
 * signed, uploaded and said to have failed; the report of Android is always kept.
 * @param {string} entry The workflow of every change.
 * @param {string} release The workflow of a release.
 * @returns {string[][]} The workflow, the job, the step and its condition.
 */
function packageStepConditions(entry, release) {
	const android = [
		[entry, 'android'],
		[release, 'android-apk']
	].flatMap(([rel, job]) =>
		[
			['Require the signing key of a release', "inputs.release == 'true'"],
			['Open the signing key of a release', "inputs.release == 'true'"],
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
		].map(([name, condition]) => [rel, job, name, condition])
	);
	return [
		...android,
		[release, 'phone-files', 'Make and sign the files of the languages', PRERELEASE_ONLY],
		[release, 'phone-files-read', 'Read the files of the languages', PRERELEASE_ONLY],
		...['Set up Java', 'Install the Android build tools', 'Keep the libraries between runs'].map(
			(name) => [release, 'phone-files-read', name, "inputs.phone == 'android'"]
		),
		...[
			[entry, 'android'],
			[release, 'android-apk'],
			[release, 'ios-packages']
		].map((where) => [
			...where,
			'Bring the files of the languages of a prerelease',
			"inputs.prerelease_tag != ''"
		]),
		[release, 'computer-words', 'Say that the word files are missing', 'failure()'],
		[release, 'ios-packages', 'Keep a refused package, to read why', 'failure()'],
		[release, 'ios-packages', 'Say what the release misses', 'failure()']
	];
}

/** The workflows that publish what the phones download, each with the name of its one job. */
const PHONE_BOXES = Object.freeze({
	[LANGUAGE_FILES_BOX]: 'Make, sign, check and publish the files',
	[EMOJI_FONTS_BOX]: 'Make, check and publish the fonts'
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

/** The start of a publication for the phones, which follows every verdict. */
function afterVerdicts(id) {
	return `    name: '${RELEASE_JOB_NAMES[id]}'\n${listed(RELEASE_VERDICTS)}`;
}

/** The start of a job that makes the packages of a phone. */
function afterLanguageFiles(id) {
	return `    name: '${RELEASE_JOB_NAMES[id]}'\n    needs: [${PACKAGE_NEEDS.join(', ')}]\n`;
}

/**
 * Each release-only job with a status function in its condition, which the
 * pipeline wiring check must refuse.
 * @param {string} releaseIf The condition of a release-only job.
 * @returns {Array<[string, string, string]>} What is wrong, the valid text, the wrong text.
 */
function statusFunctionFixtures(releaseIf) {
	const starts = {
		// A list, one line each: they no longer fit on one.
		release: RELEASE_NEEDS_TEXT,
		'promo-film': afterPreflight('promo-film'),
		'computer-words': afterPreflight('computer-words'),
		'phone-files': afterPreflight('phone-files'),
		'phone-files-read': `    name: '${RELEASE_JOB_NAMES['phone-files-read']}'\n    needs: [publication-plan, phone-files]\n`,
		'macos-update': afterPreflight('macos-update'),
		'language-files': afterVerdicts('language-files'),
		'emoji-fonts': afterVerdicts('emoji-fonts'),
		'android-apk': afterLanguageFiles('android-apk'),
		'ios-packages': afterLanguageFiles('ios-packages')
	};
	return RELEASE_ONLY_JOBS.map((id) => [
		`a status function in the condition of ${id}`,
		`${starts[id]}    if: ${releaseIf}\n`,
		`${starts[id]}    if: \${{ always() && ${releaseIf} }}\n`
	]);
}

module.exports = {
	LANGUAGE_FILES_BOX,
	PACKAGE_NEEDS,
	PACKAGE_RULES,
	PACKAGE_STEPS,
	PHONE_BOXES,
	PHONE_STEP_CONDITIONS,
	RELEASE_JOB_NAMES,
	RELEASE_NEEDS,
	RELEASE_NEEDS_TEXT,
	RELEASE_ONLY_JOBS,
	UPDATE_PROOF_BOX,
	UPDATE_PROOF_JOB_NAMES,
	afterPreflight,
	packageStepConditions,
	statusFunctionFixtures
};
