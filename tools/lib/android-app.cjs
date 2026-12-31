// tools/lib/android-app.cjs

/**
 * ==============================================================================
 * MODULE: Android App Scope
 * DESCRIPTION:
 * Says which changes reach the Android keyboard and whether this host can build
 * it. CI's planner and the local gate ask here, so that both test the app for the
 * same files.
 *
 * FEATURES & RATIONALE:
 * 1. The app reads shared data at build time: layouts, hotstrings, words, boards.
 *    INPUTS names them; run-tests.cjs watches the build and fails on a file read
 *    outside them, so the list cannot fall behind.
 * 2. A host without the tools defers the gate with the command that installs them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { expand, rel } = require('./repo-paths.cjs');

/** The app's own folder. */
const APP = `${rel('ergoptia.android')}/`;

/** The exit code of a download the network refused (EX_TEMPFAIL): nothing was tested. */
const NETWORK_EXIT = 75;

/** The Ubuntu packages that build the app; its build-apk.cjs says what each does. */
const PACKAGES = Object.freeze([
	'aapt',
	'apksigner',
	'libandroid-23-java',
	'unzip',
	'zip',
	'zipalign'
]);
/** The programs they and a JDK put on PATH. */
const PROGRAMS = Object.freeze([
	'aapt',
	'apksigner',
	'unzip',
	'zip',
	'zipalign',
	'jar',
	'java',
	'javac'
]);

/** What the build reads outside its folder: a folder ends with a slash. */
const INPUTS = Object.freeze(
	[
		'manifest/paths.json',
		'manifest/platforms.json',
		'manifest/products.json',
		'{github}/actions/build-android/',
		'{github}/actions/install-android-tools/',
		'{site_img}/logo/logo_simple_square.svg',
		'{tools.build}/android.cjs',
		// The files of the languages: a build of the tests makes and signs its own.
		'{tools.build}/build-language-files.cjs',
		'{tools.build}/site-library-ranking.cjs',
		'{tools.build}/update-asset-signature.cjs',
		// What the phone must read of a drawn letter comes from them.
		'{tools.codegen}/touch-keyboard/braille-cases.cjs',
		'{tools.codegen}/touch-keyboard/braille-mixed.cjs',
		'{tools.codegen}/touch-keyboard/braille-words.cjs',
		'{tools.codegen}/touch-keyboard/pen-net.cjs',
		'{tools.codegen}/touch-keyboard/pen-shapes.cjs',
		// What no test runs, and the questions of the word engines that count as tests.
		'{tools}/coverage/phones/',
		'{tools.test}/lib/word-cases.cjs',
		'{tools.test}/lib/word-lines.cjs',
		'{tools.test}/lib/word-questions.cjs',
		'{tools.test}/lib/word-replay-lua.cjs',
		'{tools.lib}/android-app.cjs',
		'{tools.lib}/language-file-catalog.cjs',
		'{tools.lib}/language-file-contents.cjs',
		'{tools.lib}/language-file-keeper.cjs',
		'{tools.lib}/paths.cjs',
		'{tools.lib}/app-logo.cjs',
		'{tools.lib}/platform-stages.cjs',
		'{tools.lib}/product/products.cjs',
		// The words of each language, which the computers download from the release.
		'{tools.lib}/published-words.cjs',
		'{tools.lib}/repo-paths.cjs',
		// EngineCheck imports the layouts' own files, beside their analyzed form.
		'{layouts.registry}/',
		'{ergoptia.shared}/ui/layout_analysis/',
		'{packages}/features/hotstrings/tests/common/unit/automatic_space.cases.json',
		'{ergoptia.shared}/layouts/data/keycodes/physical_keys.json',
		'{ergoptia.shared}/keyboard/data/wrap_symbols/',
		'{ergoptia.shared}/tests/corpus/keylayout/edge_cases.json',
		// The statistics count as the computers do: the same cases, and the times below.
		'{ergoptia.shared}/tests/corpus/keystats/',
		'{ergoptia.shared}/tests/corpus/layouts/app_layout_vectors.json',
		'{packages}/services/metrics/tests/common/unit/live_wpm_produced_text_vectors.json',
		'{ergoptia.shared}/tests/corpus/text_case/vectors.json',
		// The times of the statistics, how long a workflow may wait, and what one may hold.
		'{ergoptia.shared}/core/timing/data/constants.toml',
		'{workflows}/catalog/common/steps.json',
		'{clipboard.package}/catalog/common/',
		// The key that signs the files of the languages, and the repository that publishes them.
		'{updater.package}/catalog/common/',
		'{packages}/features/dictionary/catalog/common/',
		'{packages}/features/dictionary/catalog/languages/',
		// The most times a line of a file of words may count.
		'{packages}/features/dictionary/src/common/engine/learned_share.lua',
		'{packages}/features/dictionary/src/android/engine/',
		'{packages}/features/dictionary/_generated/android/engine/',
		'{packages}/features/dictionary/tests/android/unit/',
		// It says where the files of a language are.
		'{packages}/features/dictionary/tests/android/integration/Measure.java',
		'{packages}/features/dictionary/tests/common/unit/learned_vectors.json',
		'{packages}/features/hotstrings/_generated/web/catalogue/',
		// The spaces of French, and the cases of the computers that the phones replay.
		'{ergoptia.shared}/hotstrings/data/typography.json',
		'{packages}/features/hotstrings/tests/common/unit/',
		'{packages}/features/hotstrings/src/web/',
		'{packages}/features/hotstrings/web/',
		'{packages}/features/touch-keyboard/catalog/common/',
		// The shortcuts struck in a row: their engine, its cases, and the words of the window of the computers.
		'{shortcuts}/_generated/android/engine/',
		'{shortcuts}/catalog/common/shortcut_sequences.json',
		'{actions}/catalog/common/modifier_chords.json',
		'{actions}/catalog/common/slot_roles.json',
		'{shortcuts}/src/android/engine/',
		'{shortcuts}/tests/common/unit/shortcuts/',
		'{packages}/features/keyboard/tests/common/unit/keyboard/multi_tap_vectors.json',
		'{workflows}/catalog/common/',
		'{workflows}/src/android/engine/',
		'{workflows}/tests/common/unit/',
		'{actions}/catalog/common/send_keys.json',
		'{ergoptia.shared}/tests/corpus/action_parameters/send_input_vectors.json',
		'{i18n.package}/locales/fr.json',
		'{ergoptia.shared}/core/timing/data/constants.toml',
		'{ergoptia.shared}/layouts/data/keycodes/key_names.json',
		'{tap_hold.package}/_generated/',
		'{tap_hold.package}/src/android/engine/',
		'{tap_hold.package}/src/web/',
		'{tap_hold.package}/tests/common/unit/tap_dance/',
		'{tap_hold.package}/tests/common/unit/tap_hold/',
		'{ergoptia.shared}/tests/corpus/home_row/vectors.json',
		'{tap_hold.package}/tests/web/unit/engine_cases.js',
		'{tap_hold.package}/tests/web/unit/fixture.js',
		'{packages}/features/touch-keyboard/tests/android/unit/',
		'{packages}/features/touch-keyboard/tests/common/unit/'
	].map(expand)
);

/**
 * What `jar` is told to join compiled classes: R8 and D8 read a jar, not a folder.
 * @param {string} folder The folder of the classes; the jar lands beside it, under its name.
 * @returns {string[]}
 */
function jarArguments(folder) {
	return ['--create', '--no-manifest', `--file=${folder}.jar`, '-C', folder, '.'];
}

/**
 * Whether a changed file can reach the app.
 * @param {string} file Repo-relative POSIX path.
 * @returns {boolean}
 */
function reaches(file) {
	if (/\.md$/.test(file)) return false;
	return (
		file.startsWith(APP) ||
		INPUTS.some((input) => (input.endsWith('/') ? file.startsWith(input) : file === input))
	);
}

/**
 * Why this host cannot build the app.
 * @param {string} [search] The folders of programs, PATH by default.
 * @returns {string} The reason with the command to run, or an empty text.
 */
function unavailable(search = process.env.PATH || '') {
	const folders = search.split(path.delimiter);
	const missing = PROGRAMS.filter(
		(name) => !folders.some((folder) => fs.existsSync(path.join(folder, name)))
	);
	return missing.length === 0
		? ''
		: `${missing.join(', ')} not installed; on Ubuntu: apt-get install ${PACKAGES.join(' ')} openjdk-21-jdk-headless`;
}

module.exports = Object.freeze({
	...{ APP, INPUTS, NETWORK_EXIT, PACKAGES },
	...{ jarArguments, reaches, unavailable }
});

if (require.main === module) {
	if (process.argv.length !== 3 || process.argv[2] !== 'packages')
		throw new Error('usage: android-app.cjs packages');
	console.log(PACKAGES.join(' '));
}
