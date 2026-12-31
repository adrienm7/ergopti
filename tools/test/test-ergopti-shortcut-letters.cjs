// tools/test/test-ergopti-shortcut-letters.cjs

/**
 * ==============================================================================
 * MODULE: Ergopti Shortcut Letters Gate
 * DESCRIPTION:
 * Pins the one source of the letters an emulated Ergopti layout gives the
 * chords of its accented keys (common/layouts/data/ergopti_shortcut_letters.json,
 * maintainer decision of 2026-12-14) against the drivers and the layout files.
 *
 * FEATURES & RATIONALE:
 * 1. Same ids everywhere: the file, the Windows ACCENTED_SHORTCUT_LETTERS map
 *    and the Linux M.IDS list name the same five keys, so no driver reads a
 *    letter the file lacks.
 * 2. macOS agrees: every Ergopti .keylayout of the registry gives the key that
 *    types è, ê, é or à unshifted the same letter on its Command level, the
 *    chord macOS types natively. ★ is the one declared deviation: the file
 *    gives it s while the Ergopti+ .keylayout keeps j.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, shared } = require('../lib/paths.cjs');

const LETTERS_PATH = shared('layouts/data/ergopti_shortcut_letters.json');
const WINDOWS_PATH = path.join(
	REPO_ROOT,
	repoPath('{ergoptia.windows}/layouts/engine/accented_shortcuts.ahk')
);
const LINUX_PATH = path.join(
	REPO_ROOT,
	repoPath('{ergoptia.linux}/shortcuts/engine/accented_shortcuts.lua')
);
const REGISTRY_DIR = path.join(REPO_ROOT, repoPath('{layouts.registry}'));
const KEYLAYOUT_CHARS = { e_grave: 'è', e_circ: 'ê', e_acute: 'é', a_grave: 'à' };
// The ids whose letter deviates from the .keylayout Command level, and why.
const DEVIATIONS = { star: 'maintainer decisions of 2026-11-21 and 2026-12-14' };

const failures = [];
const fail = (message) => failures.push(message);

/**
 * Decodes the XML character references a .keylayout writes.
 * @param {string} text
 * @returns {string}
 */
function decode(text) {
	return text
		.replace(/&#x([0-9A-Fa-f]+);/g, (_, hex) => String.fromCodePoint(parseInt(hex, 16)))
		.replace(/&#(\d+);/g, (_, dec) => String.fromCodePoint(Number(dec)))
		.replace(/&quot;/g, '"')
		.replace(/&apos;/g, "'")
		.replace(/&lt;/g, '<')
		.replace(/&gt;/g, '>')
		.replace(/&amp;/g, '&');
}

/**
 * What each key code types from the neutral state on the base and Command
 * levels of one .keylayout.
 * @param {string} xml
 * @returns {{base: Map<number, string>, command: Map<number, string>}}
 */
function levels(xml) {
	const actions = new Map();
	for (const match of xml.matchAll(/<action id="([^"]*)">([\s\S]*?)<\/action>/g)) {
		const none = /<when state="none" output="([^"]*)"/.exec(match[2]);
		if (none) actions.set(decode(match[1]), decode(none[1]));
	}
	let commandIndex = null;
	for (const match of xml.matchAll(/<keyMapSelect mapIndex="(\d+)">([\s\S]*?)<\/keyMapSelect>/g)) {
		if (/<modifier keys="[^"]*\bcommand\b(?!\?)[^"]*"/.test(match[2])) commandIndex = match[1];
	}
	if (commandIndex === null) throw new Error('no keyMapSelect requires command');
	const read = (index) => {
		const block = new RegExp(`<keyMap index="${index}"[^>]*>([\\s\\S]*?)</keyMap>`).exec(xml);
		if (!block) throw new Error(`no keyMap ${index}`);
		const keys = new Map();
		for (const key of block[1].matchAll(
			/<key code="(\d+)"(?: output="([^"]*)")?(?: action="([^"]*)")?/g
		)) {
			const output = key[2] !== undefined ? decode(key[2]) : actions.get(decode(key[3] ?? ''));
			if (output !== undefined) keys.set(Number(key[1]), output);
		}
		return keys;
	};
	return { base: read(0), command: read(commandIndex) };
}

const file = JSON.parse(fs.readFileSync(LETTERS_PATH, 'utf8'));
const letters = file.letters ?? {};
const ids = Object.keys(letters).sort();
for (const [id, letter] of Object.entries(letters))
	if (!/^[a-z]$/.test(letter)) fail(`${id}: "${letter}" is not one letter a-z`);

const windows = fs.readFileSync(WINDOWS_PATH, 'utf8');
const windowsMap = /global ACCENTED_SHORTCUT_LETTERS := Map\(([\s\S]*?)\n\)/.exec(windows);
const windowsIds = windowsMap
	? [...windowsMap[1].matchAll(/"([a-z_]+)", "/g)].map((m) => m[1]).sort()
	: [];
if (windowsIds.join() !== ids.join())
	fail(`Windows ids ${windowsIds} differ from the file's ${ids}`);
const linux = fs.readFileSync(LINUX_PATH, 'utf8');
const linuxList = /M\.IDS = \{([^}]*)\}/.exec(linux);
const linuxIds = linuxList
	? [...linuxList[1].matchAll(/"([a-z_]+)"/g)].map((m) => m[1]).sort()
	: [];
if (linuxIds.join() !== ids.join()) fail(`Linux ids ${linuxIds} differ from the file's ${ids}`);
for (const id of ids)
	if (!KEYLAYOUT_CHARS[id] && !DEVIATIONS[id])
		fail(`${id} is neither checked against the .keylayout nor a declared deviation`);

let checked = 0;
for (const dir of fs.readdirSync(REGISTRY_DIR).filter((name) => name.startsWith('ergopti'))) {
	const files = fs
		.readdirSync(path.join(REGISTRY_DIR, dir))
		.filter((name) => name.endsWith('.keylayout'));
	for (const name of files) {
		const { base, command } = levels(fs.readFileSync(path.join(REGISTRY_DIR, dir, name), 'utf8'));
		for (const [id, char] of Object.entries(KEYLAYOUT_CHARS)) {
			const codes = [...base].filter(([, output]) => output === char).map(([code]) => code);
			if (codes.length === 0) fail(`${dir}/${name}: no key types ${char} unshifted`);
			for (const code of codes) {
				checked += 1;
				if (command.get(code) !== letters[id])
					fail(
						`${dir}/${name}: Cmd on ${char} (key ${code}) types "${command.get(code)}", the file says "${letters[id]}"`
					);
			}
		}
	}
}
if (checked === 0) fail('no Ergopti .keylayout was checked');

if (failures.length) {
	console.error(`Ergopti shortcut letters gate failed:\n  - ${failures.join('\n  - ')}`);
	process.exit(1);
}
console.log(
	`Ergopti shortcut letters gate: ${ids.length} letter(s), ${checked} .keylayout key(s) agree — OK`
);
