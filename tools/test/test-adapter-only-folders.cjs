// tools/test/test-adapter-only-folders.cjs

/**
 * ==============================================================================
 * MODULE: Adapter-Only System Folders Ratchet
 * DESCRIPTION:
 * A system's folder (windows, macos, linux, android or ios below a `src`,
 * in the app and in every package) holds only that system's
 * adapters (skill shared-first). This gate counts, per production file of such
 * a folder, what belongs elsewhere:
 *   word_list        a literal list of five strings or more (words, keys, ids)
 *   number_constant  a named number constant (a default, a limit, a delay)
 *   text             a text of three words or more outside a log, throw or assert
 *   regex            a regular expression written as a string
 * and holds them to a baseline that may only go down. A value of the system's
 * own API (a virtual key, an Android flag) says so on its line:
 * `system-api: <reason>`.
 *
 * The app holds a copy of each package file where its mount puts it. The package
 * file is counted, the copy is not: moving a feature into its package adds nothing.
 *
 * ROOT CAUSE GUARDED:
 * Each system typed its own copy of shared rules, lists and defaults, so the
 * same behavior drifted between five languages (the shared-core plan),
 * and nothing an agent ran told it to put them in the shared module.
 *
 * USAGE: npm run test:adapter-only-folders [-- --shrink | --report | --self-test]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('../lib/repo-paths.cjs');
const { compare, runCli } = require('../lib/quality/literal-ratchet.cjs');
const { mountFiles } = require('../build/build-module-mounts.cjs');
const { LIST_MIN, findings, systemOf } = require('../lib/quality/system-folder-code.cjs');

/** A package folder for the planted cases, from the manifest. */
const FIXTURE = `${repoPaths.rel('packages')}/features/x`;
const BASELINE_REL = repoPaths.rel('tools.lint', 'baselines/adapter-only-folder-baseline.json');

/**
 * The app files that repeat a package file this gate counts already.
 * @param {{source: string, mount: string}[]} files Each mounted file and its source.
 * @returns {Set<string>} Repository-relative paths.
 */
function countedCopies(files) {
	return new Set(files.filter(({ source }) => systemOf(source)).map(({ mount }) => mount));
}

const COPIES = countedCopies(mountFiles());

/**
 * Counts what a system-folder file holds that belongs in the shared module.
 * @param {string} rel Repository-relative path.
 * @param {string} text Its content.
 * @returns {Record<string, number>}
 */
function count(rel, text) {
	if (!systemOf(rel) || COPIES.has(rel)) return {};
	const found = findings(rel, text);
	const counts = {
		word_list: found.lists.filter((list) => list.length >= LIST_MIN).length,
		number_constant: found.constants.length,
		text: found.texts.length,
		regex: found.regexes.length
	};
	return Object.fromEntries(Object.entries(counts).filter(([, n]) => n > 0));
}

/** The planted cases of the files an application repeats. */
function selfTestCopies() {
	const java = `${FIXTURE}/src/android/engine/A.java`;
	const copy = `${repoPaths.rel('ergoptia.android')}/A.java`;
	const plain = `${FIXTURE}/catalog/common/A.java`;
	assert.deepEqual(
		[...countedCopies([{ source: java, mount: copy }])],
		[copy],
		'the copy of a counted package file is not counted again'
	);
	assert.equal(
		countedCopies([{ source: plain, mount: copy }]).size,
		0,
		'a copy whose source no gate counts stays counted'
	);
	// The gate keeps its teeth where the code is: in the package's own adapter.
	const real = mountFiles().find(({ source, mount }) => systemOf(source) && systemOf(mount));
	const added = 'Title := "Supprimer le mot suivant"';
	assert.deepEqual(count(real.mount, added), {}, 'the copy says nothing twice');
	const inPackage = compare({ [real.source]: count(real.source, added) }, {});
	assert.equal(inPackage.rises.length, 1, "a new text in a package's adapter fails");
}

function selfTest() {
	selfTestCopies();
	const java = `${FIXTURE}/src/android/engine/A.java`;
	assert.equal(systemOf(java), 'android');
	assert.equal(
		systemOf(`${FIXTURE}/src/common/a.lua`),
		null,
		'a shared folder is not a system folder'
	);
	assert.equal(systemOf(`${FIXTURE}/tests/android/A.java`), null, 'tests are not production code');
	assert.equal(
		systemOf(`${FIXTURE}/src/macos/launcher/Tests/ATests.swift`),
		null,
		'the tests of a Swift package are not production code'
	);
	const swift = `${FIXTURE}/src/ios/engine/A.swift`;
	assert.deepEqual(
		count(swift, 'fatalError("no storyboard here")\nlet title = "Supprimer le mot suivant"'),
		{ text: 1 },
		'a stop of a Swift program is a developer message, the title beside it is a text'
	);
	assert.deepEqual(
		count(swift, 'let time = "\\(minutes / 60) h \\(minutes % 60) min"'),
		{},
		'the code a Swift text interpolates is no word of it'
	);
	assert.deepEqual(
		count(swift, 'let file = "words/never_\\(code).txt"'),
		{},
		'a name around an interpolation is no sentence'
	);
	assert.deepEqual(
		count(swift, 'let note = "\\(isOne ? "Supprimer le mot suivant" : "") \\(count)"'),
		{ text: 1 },
		'a text inside an interpolation still counts, once'
	);
	assert.deepEqual(
		count(
			`${FIXTURE}/src/windows/engine/a.ahk`,
			'LoggerInfo("Picker", "Opening the emoji picker.")\nTitle := "Supprimer le mot suivant"'
		),
		{ text: 1 },
		'a logger that carries its level in its name writes a developer message'
	);
	assert.deepEqual(
		count(
			`${FIXTURE}/src/windows/engine/a.ahk`,
			'Title := LoggerVolumeText("Supprimer le mot suivant")'
		),
		{ text: 1 },
		'a function of the logger that writes no message hides no text'
	);
	assert.deepEqual(
		count(
			`${FIXTURE}/src/windows/engine/a.ahk`,
			'Path := Folder . "\\data\\" . CurrentLocaleOfTheMenu() . ".txt"'
		),
		{},
		'a backslash ends no text of AutoHotkey early: what follows is code'
	);
	assert.deepEqual(
		count(
			java,
			[
				'static final int MAX_WORDS = 30;',
				'static final int KEY_A = 29; // system-api: Android KeyEvent.KEYCODE_A',
				'String[] W = { "le", "la", "les", "un", "une" };',
				'String label = "Supprimer le mot suivant";',
				'log("this line is a developer message");',
				'Pattern p = Pattern.compile("[a-z]+");',
				'// "a comment is not data at all", { "a", "b", "c", "d", "e" }'
			].join('\n')
		),
		{ word_list: 1, number_constant: 1, text: 1, regex: 1 }
	);
	const { rises } = compare({ [java]: { text: 1 } }, {});
	assert.equal(rises.length, 1, 'a new text in a system folder fails');
}

/** The functions of Windows that write a message, beside a dialog a person reads. */
function selfTestWindowsLogs() {
	const ahk = `${FIXTURE}/src/windows/engine/a.ahk`;
	assert.deepEqual(
		count(
			ahk,
			[
				'LoggerWarn("Reader", "The history file could not be read: {1}.", Reason)',
				'KLR_PrefetchDebug(Path, "The cache is refused because " . Reason)',
				'MsgBox("Supprimer le mot suivant")'
			].join('\n')
		),
		{ text: 1 },
		'the log functions of Windows hold a developer message, a dialog does not'
	);
}

runCli({
	name: 'adapter-only folders',
	baselineRel: BASELINE_REL,
	comment:
		"Data and rules left in system folders (windows, macos, linux, android and ios below a src folder), per file and kind. Counts may only go down: move a list, constant, text or regex to its module's catalogue or the shared core, then npm run test:adapter-only-folders -- --shrink. A value of the system's own API says so on its line: system-api: <reason>.",
	exemptGlobs: [],
	exemptFiles: [BASELINE_REL],
	count,
	selfTest: () => {
		selfTest();
		selfTestWindowsLogs();
	},
	riseHint:
		"move it to the module's catalog/common (data) or the shared core (engine), generated into each system (skill shared-first), or mark a value of this system's own API with « system-api: <reason> » on its line"
});
