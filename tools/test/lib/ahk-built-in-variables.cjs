// tools/test/lib/ahk-built-in-variables.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey v2 Built-In Variables
 * DESCRIPTION:
 * Tells an assignment of a built-in variable from one of an invented `A_` name,
 * which AutoHotkey accepts as an ordinary variable without a word.
 * ==============================================================================
 */

'use strict';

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

module.exports = { inventedBuiltIns, threadCeiling };
