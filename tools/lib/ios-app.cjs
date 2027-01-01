// tools/lib/ios-app.cjs

/**
 * ==============================================================================
 * MODULE: iOS App Scope
 * DESCRIPTION:
 * Says which changes reach the iOS keyboard and whether this host can test it.
 * CI's planner and the local gate ask here, so that both test it for the same files.
 *
 * FEATURES & RATIONALE:
 * 1. The keyboard reads shared data at build time, most of it as the Android build
 *    prepares it: what reaches that build reaches this one, but for the sources and
 *    the tests of the Android app itself.
 * 2. Only its tests without a screen run for a change, on Linux in two minutes. A Mac
 *    builds the app for a commit that asks (ios-keyboard.yml).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Android = require('./android-app.cjs');
const { expand, rel } = require('./repo-paths.cjs');

/** The app's own folder. */
const APP = `${rel('ergoptia.ios')}/`;

/** What its build and its tests read outside it, beside what the Android build reads. */
const INPUTS = Object.freeze(
	[
		'{ergoptia.android}/tools/',
		'{dictionary.package}/Package.swift',
		'{dictionary.package}/src/ios/',
		'{dictionary.package}/tests/ios/',
		'{handwriting.package}/Package.swift',
		'{handwriting.package}/catalog/common/',
		'{handwriting.package}/src/ios/',
		'{handwriting.package}/tests/common/unit/',
		// The computers' engine is held to the same answers by the same check (test-word-context.cjs).
		'{dictionary.package}/src/common/engine/words/',
		'{dictionary.package}/_generated/common/engine/words/',
		'{dictionary.package}/tests/common/integration/replay_context_cases.lua',
		'{tools.test}/lib/word-replay-lua.cjs',
		'{tools.build}/ios.cjs',
		'{tools.lib}/ios-app.cjs',
		'{tools.lib}/ios-names.cjs',
		// It asks the Macs, and says when.
		'{github.workflows}/ios-keyboard.yml'
	].map(expand)
);

/**
 * Whether a changed file can reach the app.
 * @param {string} file Repo-relative POSIX path.
 * @returns {boolean}
 */
function reaches(file) {
	if (/\.md$/.test(file)) return false;
	const isOwn = [APP, ...INPUTS].some((input) =>
		input.endsWith('/') ? file.startsWith(input) : file === input
	);
	return isOwn || (!file.startsWith(Android.APP) && Android.reaches(file));
}

/**
 * Why this host cannot test the app.
 * @param {string} [search] The folders of programs, PATH by default.
 * @returns {string} The reason with where to find the tool, or an empty text.
 */
function unavailable(search = process.env.PATH || '') {
	const isFound = search
		.split(path.delimiter)
		.some((folder) => fs.existsSync(path.join(folder, 'swift')));
	return isFound ? '' : 'swift not installed; see https://www.swift.org/install/linux/';
}

module.exports = Object.freeze({ APP, INPUTS, reaches, unavailable });

if (require.main === module) {
	if (process.argv.length !== 3 || process.argv[2] !== 'reached')
		throw new Error('usage: git diff --name-only -z … | ios-app.cjs reached');
	const files = fs.readFileSync(0, 'utf8').split('\0').filter(Boolean);
	console.log(`ios=${files.some(reaches)}`);
}
