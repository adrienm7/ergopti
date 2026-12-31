// tools/test/lib/declared-settings-check.cjs

/**
 * ==============================================================================
 * MODULE: Declared Settings Select The Tests That Spell Them
 * DESCRIPTION:
 * A default the settings manifest declares is spelled by the tests that write or
 * expect a user's file, wherever they sit. « Win+. » opened the emoji picker from
 * the start, and the one test that lists what a clear writes was red on the
 * Windows CI alone (2026-12-31).
 * ==============================================================================
 */

'use strict';

const repoPaths = require('#paths');
const { APP_ROOT: APP } = require('./change-features.cjs');
const { changedLines } = require('./diff-text.cjs');

const settings = repoPaths.rel('ergoptia.catalog', 'settings/manifest.toml');
const declared = (key) =>
	changedLines(
		[
			'--- a/manifest.toml',
			'+++ b/manifest.toml',
			'@@ -1,9 +1,9 @@',
			' [[features.layout.other]]',
			' default = "none"',
			` [[features.${key}]]`,
			' id = "secondary_period"',
			'-default = "none"',
			'+default = "emoji_picker"',
			' [[features.gestures.other]]',
			' default = "none"'
		].join('\n')
	);

/**
 * Plants a changed default and reads what the gates run for it.
 * @param {{check: (condition: boolean, message: string) => void, selectGates: Function,
 *   runnable: Object<string, number>}} suite The test's own check, the selection, and how
 *   many test files each driver has.
 */
function checkDeclaredSettings({ check, selectGates, runnable }) {
	check(
		declared('shortcuts.keyboard') ===
			' [[features.shortcuts.keyboard]]\n-default = "none"\n+default = "emoji_picker"',
		'a changed row comes with the heading of its own table alone'
	);
	const spelled = selectGates([settings], { changedText: () => declared('shortcuts.keyboard') });
	for (const [gate, driver, test] of [
		['ahk-suite', 'windows', `${APP}/windows/tests/unit/test_config_scope_manifest.ahk`],
		['hs', 'macos', `${APP}/macos/tests/unit/menu/ui/shortcuts/test_keyboard_group_scope.lua`]
	]) {
		const files = spelled.get(gate).files;
		check(files.includes(test), `a changed default runs ${test}, which spells its section`);
		check(files.length < runnable[driver] / 10, `${gate}: not the complete suite`);
	}
	const oneWord = selectGates([settings], { changedText: () => declared('layout') });
	check(
		oneWord.get('ahk-suite').files.length < runnable.windows / 10,
		'a section of one word selects the tests that write its heading, not every use of the word'
	);
}

module.exports = { checkDeclaredSettings };
