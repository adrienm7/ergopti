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
const { LIST_MIN, findings, systemOf } = require('../lib/quality/system-folder-code.cjs');

/** A package folder for the planted cases, from the manifest. */
const FIXTURE = `${repoPaths.rel('packages')}/features/x`;
const BASELINE_REL = repoPaths.rel('tools.lint', 'baselines/adapter-only-folder-baseline.json');

/**
 * Counts what a system-folder file holds that belongs in the shared module.
 * @param {string} rel Repository-relative path.
 * @param {string} text Its content.
 * @returns {Record<string, number>}
 */
function count(rel, text) {
	if (!systemOf(rel)) return {};
	const found = findings(rel, text);
	const counts = {
		word_list: found.lists.filter((list) => list.length >= LIST_MIN).length,
		number_constant: found.constants.length,
		text: found.texts.length,
		regex: found.regexes.length
	};
	return Object.fromEntries(Object.entries(counts).filter(([, n]) => n > 0));
}

function selfTest() {
	const java = `${FIXTURE}/src/android/engine/A.java`;
	assert.equal(systemOf(java), 'android');
	assert.equal(
		systemOf(`${FIXTURE}/src/common/a.lua`),
		null,
		'a shared folder is not a system folder'
	);
	assert.equal(systemOf(`${FIXTURE}/tests/android/A.java`), null, 'tests are not production code');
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
	const { rises } = compare({ [java]: { text: 1 } }, {});
	assert.equal(rises.length, 1, 'a new text in a system folder fails');
}

runCli({
	name: 'adapter-only folders',
	baselineRel: BASELINE_REL,
	comment:
		"Data and rules left in system folders (windows, macos, linux, android and ios below a src folder), per file and kind. Counts may only go down: move a list, constant, text or regex to its module's catalogue or the shared core, then npm run test:adapter-only-folders -- --shrink. A value of the system's own API says so on its line: system-api: <reason>.",
	exemptGlobs: [],
	exemptFiles: [BASELINE_REL],
	count,
	selfTest,
	riseHint:
		"move it to the module's catalog/common (data) or the shared core (engine), generated into each system (skill shared-first), or mark a value of this system's own API with « system-api: <reason> » on its line"
});
