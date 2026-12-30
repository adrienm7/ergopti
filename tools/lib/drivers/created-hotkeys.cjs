// tools/lib/drivers/created-hotkeys.cjs

/**
 * ==============================================================================
 * MODULE: Hotkeys The Windows Driver Creates, As Declarations
 * DESCRIPTION:
 * Shows the hotkeys an AutoHotkey file creates through CreatedHotkeys as AutoHotkey
 * reads a declaration: `#InputLevel`, `#HotIf criterion`, then `name:: code`.
 *
 * FEATURES & RATIONALE:
 * 1. A check about a hotkey states its key, its criterion and what it does. None of
 *    that changed when the script began to create them, so no check spells the calls.
 * 2. The AutoHotkey tests read the same view (_DriverHotkeysAsDeclared).
 * 3. A line it cannot read stops it: a hotkey never goes missing in silence.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { appPath } = require('../paths.cjs');

const CREATOR = path.join('platform', 'input', 'created_hotkeys.ahk');
const TABLE = /^\w+Hotkeys\(\) \{\n((?:(?!\}).*\n)*?)\}$/gm;
const GROUP = /^\tKeys := CreatedHotkeys\((.*?)(?:, (\d+))?\)$/;
const CREATION = /^\t+Keys\.Create\((?:"([^"]+)"|Name), (.*)\)(?: ;.*)?$/;
const NAMES = /^\tfor Name in \[/;
const LAMBDA = /^\((?:ThisHotkey|\*)\) => /;
const HOME_ROW = /^\tfor Code in \[/;

/** The input level a group takes when it names none, read from its class. */
function usualLevel() {
	const [, level] = /^\tstatic LEVEL := (\d+)/m.exec(
		fs.readFileSync(appPath('windows', CREATOR), 'utf8')
	);
	return level;
}

/** What a group asks, as `#HotIf` spells it. */
const criterionOf = (asked) => (/^\w+$/.test(asked) ? `${asked}()` : asked.replace(LAMBDA, ''));

/** One creation, as the declarations of its names. */
function declarationOf(names, handler, handlers) {
	const code = LAMBDA.test(handler) ? handler.replace(LAMBDA, '') : handlers.get(handler);
	if (code === undefined) throw new Error(`the hotkey ${names[0]} has no handler ${handler}`);
	return `${names.map((name) => `${name}::`).join('\n')} ${code === '0' ? 'return' : code}`;
}

/** The hotkeys of one creating function, in their order. */
function declarationsOf(body, handlers) {
	const shown = [];
	// A list of names ends on the line that closes it.
	const lines = body.replace(/\[(?: ;.*)?\n([^\]]*)\n\t\]/g, (_, rows) =>
		`[${rows}]`.replace(/\n/g, ' ')
	);
	let names = [];
	for (const line of lines.split('\n')) {
		const group = GROUP.exec(line);
		const creation = CREATION.exec(line);
		if (group) {
			if (shown.length > 0) shown.push('#HotIf');
			shown.push(`#InputLevel ${group[2] || usualLevel()}`);
			shown.push(`#HotIf ${criterionOf(group[1])}`.trimEnd());
		} else if (creation) {
			shown.push(declarationOf(creation[1] ? [creation[1]] : names, creation[2], handlers));
		} else if (NAMES.test(line)) names = [...line.matchAll(/"([^"]+)"/g)].map(([, name]) => name);
		else shown.push(line);
	}
	return [...shown, '#HotIf'].join('\n');
}

/**
 * @param {string} source One AutoHotkey file.
 * @returns {string} The same text, each creating function replaced by what it creates.
 */
function hotkeysAsDeclared(source) {
	if (!source.includes('CreatedHotkeys(')) return source;
	const text = source.replace(/\r/g, '');
	const handlers = new Map(
		[...text.matchAll(/^(\w+)\(ThisHotkey\) (\{(?: ;.*)?\n(?:(?!\}).*\n)*?\})$/gm)].map(
			([, name, body]) => [name, body]
		)
	);
	return text.replace(TABLE, (table, body) =>
		// The home row creates every key under every chord: no text spells them out.
		body.includes('CreatedHotkeys(') && !HOME_ROW.test(body.split('\n')[1])
			? declarationsOf(body, handlers)
			: table
	);
}

module.exports = { hotkeysAsDeclared };
