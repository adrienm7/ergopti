// tools/lib/features/user-feature-outputs.cjs

/**
 * ==============================================================================
 * MODULE: Outputs Of The User Features
 * DESCRIPTION:
 * The files codegen-user-features.cjs writes, and the longest text each file of a
 * store takes. The generator registry reads this list whenever anything asks for a
 * generated path, so it reads no feature and loads nothing of the app.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');

/** The app itself is not a module of the registry, and has features of its own. */
const APP_DIR = path.posix.dirname(repoPaths.rel('ergoptia.docs'));
/** What the feature pages of the site read. */
const MODEL = repoPaths.rel('site', 'content/data/_generated/user_features.json');
/** The guides of the features, that the same pages read. */
const GUIDES = path.posix.join(path.posix.dirname(MODEL), 'user_guides.json');
/** The texts of the stores, one folder per store. */
const STORE = path.posix.join(APP_DIR, 'store');
/** The user documentation, by language. */
const DOCUMENTS = Object.freeze({
	en: repoPaths.rel('ergoptia.docs', 'features.md'),
	fr: repoPaths.rel('ergoptia.docs', 'features.fr.md')
});
/** The longest text each field takes, in characters, by its file. */
const LIMITS = Object.freeze({
	// https://support.google.com/googleplay/android-developer/answer/9859152
	'google-play': {
		'title.txt': 30,
		'short_description.txt': 80,
		'full_description.txt': 4000,
		changelogs: 500
	},
	// https://developer.apple.com/help/app-store-connect/reference/app-information
	'app-store': {
		'name.txt': 30,
		'subtitle.txt': 30,
		'promotional_text.txt': 170,
		'description.txt': 4000,
		'keywords.txt': 100,
		'release_notes.txt': 4000
	}
});
/** The language folders both stores name alike. */
const FOLDERS = Object.freeze({ en: 'en-US', fr: 'fr-FR' });

/**
 * The version of the Android keyboard.
 * @returns {{name: string, code: number}} Its number, and the code Google Play names it by.
 */
const androidRelease = () =>
	JSON.parse(fs.readFileSync(repoPaths.abs('ergoptia.android', 'data', 'release.json'), 'utf8'));

/** The files of the stores: the note of a version is named after its code. */
const storeFiles = () =>
	Object.entries(LIMITS).flatMap(([store, limits]) =>
		Object.values(FOLDERS).flatMap((folder) =>
			Object.keys(limits).map((file) =>
				path.posix.join(
					store,
					folder,
					file === 'changelogs' ? `${file}/${androidRelease().code}.txt` : file
				)
			)
		)
	);

/**
 * Every file the generator writes.
 * @returns {string[]} Their repository paths.
 */
const outputPaths = () => [
	MODEL,
	GUIDES,
	...Object.values(DOCUMENTS),
	...storeFiles().map((file) => path.posix.join(STORE, file))
];

module.exports = Object.freeze({
	APP_DIR,
	DOCUMENTS,
	FOLDERS,
	GUIDES,
	LIMITS,
	MODEL,
	STORE,
	androidRelease,
	outputPaths
});
