// tools/dev/ahk/written-hotkeys.cjs

/**
 * ==============================================================================
 * MODULE: Written Hotkeys
 * DESCRIPTION:
 * Finds the hotkeys an AutoHotkey driver writes with `::`.
 *
 * FEATURES & RATIONALE:
 * 1. AutoHotkey takes the keyboard for them before it can judge their `#HotIf`: a
 *    key struck in between ends the driver.
 * 2. It follows the includes of the entry script as AutoHotkey does: a file the
 *    driver never reads has no hotkey, and one read twice has them once.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const KEY = String.raw`(?:sc[0-9a-f]{3}|vk[0-9a-f]{2}|\w+|[^\s\w:;"'(){}])`;
const HOTKEY = new RegExp(
	String.raw`^\s*([~*$<>^!+#]*${KEY}(?:\s*&\s*~?${KEY})?(?:\s+up)?)::`,
	'i'
);
const BLOCK_COMMENT = /^\s*\/\*[^]*?\*\//gm;
const INCLUDE = /^\s*#Include\s+(?:\*i\s+)?(\S.*?)(?:\s+;.*)?\s*$/i;
// What only the user's own computer or AutoHotkey's library holds.
const ELSEWHERE = /%LocalAppData%|^</i;

/** The path an `#Include` names, from the folder relative paths start at. */
const included = (target, { base, file, root }) =>
	path.resolve(
		base,
		target
			.replace(/%A_LineFile%/gi, file)
			.replace(/%A_ScriptDir%/gi, root)
			.replace(/\\/g, '/')
	);

/**
 * Walks a driver as AutoHotkey reads it.
 * @param {string} entry The entry script.
 * @returns {{file: string, names: string[]}[]} The files that write a hotkey, and their hotkeys.
 */
function writtenHotkeys(entry) {
	const root = path.dirname(path.resolve(entry));
	const seen = new Set();
	const found = [];
	const walk = (file) => {
		seen.add(file);
		let base = path.dirname(file);
		const names = [];
		for (const line of fs.readFileSync(file, 'utf8').replace(BLOCK_COMMENT, '').split('\n')) {
			// The byte order mark is a space to a regular expression.
			const hotkey = HOTKEY.exec(line);
			if (hotkey) names.push(hotkey[1].trim());
			const target = INCLUDE.exec(line)?.[1];
			if (!target || ELSEWHERE.test(target)) continue;
			const where = included(target, { base, file, root });
			if (!fs.existsSync(where)) continue;
			if (fs.statSync(where).isDirectory()) base = where;
			else if (!seen.has(where)) walk(where);
		}
		if (names.length > 0) found.push({ file, names });
	};
	walk(path.resolve(entry));
	return found;
}

module.exports = { writtenHotkeys };
