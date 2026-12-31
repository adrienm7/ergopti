// tools/test/lib/ahk-built-in-variables.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey v2 Built-In Variables
 * DESCRIPTION:
 * Tells an assignment of a built-in variable from one of an invented `A_` name,
 * which AutoHotkey accepts as an ordinary variable without a word, and reads the thread
 * ceiling no variable sets.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

// The built-in variables a script may assign (AutoHotkey v2.0, « Variables and Expressions »).
const ASSIGNABLE = new Set(
	`A_AllowMainWindow A_Clipboard A_ControlDelay A_CoordModeCaret A_CoordModeMenu A_CoordModeMouse
	A_CoordModePixel A_CoordModeToolTip A_DefaultMouseSpeed A_DetectHiddenText A_DetectHiddenWindows
	A_FileEncoding A_HotkeyInterval A_HotkeyModifierTimeout A_IconFrozen A_IconHidden A_IconTip
	A_KeyDelay A_KeyDelayPlay A_KeyDuration A_KeyDurationPlay A_LastError A_ListLines
	A_MaxHotkeysPerInterval A_MenuMaskKey A_MouseDelay A_MouseDelayPlay A_RegView A_ScriptName
	A_SendLevel A_SendMode A_StoreCapsLockMode A_TitleMatchMode A_TitleMatchModeSpeed A_WinDelay
	A_WorkingDir`
		.toLowerCase()
		.split(/\s+/)
);

/**
 * The `A_` names a line assigns that AutoHotkey does not have.
 * @param {string} line A line without its strings and comment.
 * @returns {string[]}
 */
function inventedBuiltIns(line) {
	return [...line.matchAll(/(?<![\w.%])(A_\w+)\s*(?::|[-+*/.|&^]|\/\/|<<|>>>?|\?\?)=(?!=)/gi)]
		.map(([, name]) => name)
		.filter((name) => !ASSIGNABLE.has(name.toLowerCase()));
}

/**
 * The number of threads a script allows; AutoHotkey allows 10 when it names none, and
 * drops the callback that needs one more.
 * @param {string} source The script's text.
 * @returns {number}
 */
function threadCeiling(source) {
	return Number(/^#MaxThreads (\d+)$/m.exec(source)?.[1] ?? 10);
}

/**
 * What is wrong with the thread ceilings of the driver and of its test runners.
 * @param {string} entry The driver's entry point.
 * @param {string[]} runners The runners, below the entry point's folder.
 * @returns {string[]}
 */
function ceilingErrors(entry, runners) {
	const read = (file) => threadCeiling(fs.readFileSync(file, 'utf8'));
	const driver = read(entry);
	const raised = driver > threadCeiling('');
	return [
		...(raised ? [] : [`${path.basename(entry)}: the driver raises its ceiling with #MaxThreads`]),
		// A suite with fewer threads drops the letters the driver keeps (thread-ceiling).
		...runners
			.filter((runner) => read(path.join(path.dirname(entry), runner)) !== driver)
			.map((runner) => `${runner}: #MaxThreads differs from the driver's ${driver}`)
	];
}

module.exports = { ceilingErrors, inventedBuiltIns };
