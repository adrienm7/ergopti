// {tools.codegen}/actions/codegen-terminal-chords.cjs

/**
 * ==============================================================================
 * MODULE: Terminal Chords Codegen
 * DESCRIPTION:
 * Emits, for Windows and Linux, the chords Copy, Cut and Paste send to a
 * terminal, from terminal_chords.toml beside the action catalogue.
 *
 * WHY GENERATED:
 * The drivers need them on the way to a keystroke, where neither may read a
 * file. Generating also refuses here, once, the one mistake that matters: a copy
 * chord that is Ctrl+C.
 *
 * USAGE:  node {tools.codegen}/actions/codegen-terminal-chords.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const toml = require('smol-toml');
const { shared } = require('../../lib/paths.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const SOURCE = shared('shortcuts/data/actions/terminal_chords.toml');
const OUTPUTS = {
	linux: repoPaths.abs('ergoptia.linux', '_generated/terminal_chords.lua'),
	windows: repoPaths.abs('ergoptia.windows', '_generated/terminal_chords.ahk')
};
const MODIFIERS = { ctrl: 'Ctrl', shift: 'Shift', alt: 'Alt' };
const CHORD = /^((?:(?:ctrl|shift|alt)\+)+)([a-z]|Insert)$/;

/** Splits « ctrl+shift+c »; "" is no chord. */
function parseChord(chord, where) {
	if (chord === '') return null;
	const match = typeof chord === 'string' ? chord.match(CHORD) : null;
	if (!match) throw new Error(`${where}: "${chord}" is no chord of modifiers and one key`);
	return { mods: match[1].slice(0, -1).split('+'), key: match[2] };
}

/** Checks one operating system's section and flattens it by application. */
function chordsOf(section, os) {
	const read = (value, where) => {
		if (value === 'ctrl+c') throw new Error(`${where}: Ctrl+C interrupts the program`);
		parseChord(value, where);
		return value;
	};
	const apps = {};
	for (const [id, family] of Object.entries(section.families)) {
		const where = `[${os}.families.${id}]`;
		if (!family.source) throw new Error(`${where} names no source`);
		const chords = {
			copy: read(family.copy, `${where} copy`),
			paste: read(family.paste, `${where} paste`)
		};
		for (const app of family.apps) {
			if (app !== app.toLowerCase() || apps[app])
				throw new Error(`${where}: "${app}" is listed twice or not lowercase`);
			apps[app] = chords;
		}
	}
	const fallback = section.families[section.default];
	if (!fallback) throw new Error(`[${os}] default names no family`);
	return {
		apps,
		fallback: { copy: fallback.copy, paste: fallback.paste },
		unnamed: read(section.unnamed, `[${os}] unnamed`)
	};
}

function readChords() {
	const document = toml.parse(fs.readFileSync(SOURCE, 'utf8'));
	return {
		linux: chordsOf(document.linux, 'linux'),
		windows: chordsOf(document.windows, 'windows')
	};
}

const NOTICE = 'AUTO-GENERATED from _shared/shortcuts/data/actions/terminal_chords.toml.';
const REFRESH = 'DO NOT EDIT BY HAND — run `npm run codegen:terminal-chords` to refresh.';
const RULE = '=='.repeat(39);

function lua({ apps, fallback, unnamed }) {
	const pair = ({ copy, paste }) => `{ copy = "${copy}", paste = "${paste}" }`;
	return [
		'--- _generated/terminal_chords.lua',
		`--- ${NOTICE}`,
		`--- ${REFRESH}`,
		'',
		`--- ${RULE}`,
		'--- MODULE: Terminal Chords (Linux)',
		'--- DESCRIPTION:',
		'--- What Copy and Paste send to a terminal, by the last part of its application',
		'--- id, "" when it has no such chord. `fallback` is any other terminal\'s,',
		'--- `unnamed` the Copy of a window whose application is unknown.',
		`--- ${RULE}`,
		'',
		'return {',
		`\tunnamed = "${unnamed}",`,
		`\tfallback = ${pair(fallback)},`,
		'\tapps = {',
		...Object.entries(apps).map(([app, chords]) => `\t\t["${app}"] = ${pair(chords)},`),
		'\t},',
		'}',
		''
	].join('\n');
}

function ahk({ apps, fallback, unnamed }) {
	const chord = (text) => {
		const parsed = parseChord(text, 'windows');
		if (!parsed) return '""';
		const mods = parsed.mods.map((mod) => `"${MODIFIERS[mod]}"`).join(', ');
		return `{ Key: "${parsed.key}", Mods: [${mods}] }`;
	};
	const pair = ({ copy, paste }) => `Map("copy", ${chord(copy)}, "paste", ${chord(paste)})`;
	return [
		'\uFEFF; _generated/terminal_chords.ahk',
		`; ${NOTICE}`,
		`; ${REFRESH}`,
		'#Requires AutoHotkey v2.0',
		'',
		`; ${RULE}`,
		'; MODULE: Terminal Chords (Windows)',
		'; DESCRIPTION:',
		'; What Copy and Paste send to a terminal, by its lowercase process name.',
		"; `fallback` is any other terminal's, `unnamed` the Copy of a window whose",
		'; process is unknown.',
		`; ${RULE}`,
		'',
		'; A function, not a global, so include order cannot matter.',
		'TerminalChordsData() {',
		'\treturn Map(',
		`\t\t"unnamed", ${chord(unnamed)},`,
		`\t\t"fallback", ${pair(fallback)},`,
		'\t\t"apps", Map(',
		Object.entries(apps)
			.map(([app, chords]) => `\t\t\t"${app}", ${pair(chords)}`)
			.join(',\n'),
		'\t\t)',
		'\t)',
		'}',
		''
	].join('\n');
}

if (require.main === module) {
	const chords = readChords();
	fs.writeFileSync(OUTPUTS.linux, lua(chords.linux), 'utf8');
	fs.writeFileSync(OUTPUTS.windows, ahk(chords.windows), 'utf8');
	console.log('[OK] terminal chords generated for Linux and Windows.');
}

module.exports = { chordsOf, readChords };
