// tools/test/tools-codegen/t-z/terminal-chords.test.cjs

/**
 * ==============================================================================
 * MODULE: Terminal Chords Generation
 * DESCRIPTION:
 * The chord tables codegen-terminal-chords.cjs accepts and refuses, and the
 * exact Lua and AutoHotkey it writes from a fixture table in a throwaway tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const toml = require('smol-toml');
const { chordsOf } = require('../../../codegen/actions/codegen-terminal-chords.cjs');
const { makeTree } = require('../helpers/script-tree-catalogue.cjs');

// ==========================================
// ==========================================
// ======= 1/ Fixture =======================
// ==========================================
// ==========================================

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-terminal-chords.cjs`;
const SOURCE = `${repoPath('{ergoptia.shared}')}/shortcuts/data/actions/terminal_chords.toml`;
const LUA = `${repoPath('{ergoptia.linux}')}/_generated/terminal_chords.lua`;
const AHK = `${repoPath('{ergoptia.windows}')}/_generated/terminal_chords.ahk`;

const family = (apps, copy, paste, source = 'manual') => ({ source, apps, copy, paste });

const section = () => ({
	default: 'common',
	unnamed: 'ctrl+Insert',
	families: {
		common: family(['kitty', 'foot'], 'ctrl+shift+c', 'ctrl+shift+v'),
		odd: family(['xterm'], '', 'alt+shift+Insert')
	}
});

const flat = { copy: 'ctrl+shift+c', paste: 'ctrl+shift+v' };

/** The section after one change. */
const changed = (change) => {
	const value = section();
	change(value);
	return value;
};

// ==========================================
// ==========================================
// ======= 2/ Validation ====================
// ==========================================
// ==========================================

test('a section is flattened by application, with its default and unnamed chords', () => {
	assert.deepEqual(chordsOf(section(), 'linux'), {
		apps: { kitty: flat, foot: flat, xterm: { copy: '', paste: 'alt+shift+Insert' } },
		fallback: flat,
		unnamed: 'ctrl+Insert'
	});
});

for (const [slot, where] of [
	['copy', '[linux.families.common] copy'],
	['paste', '[linux.families.common] paste']
]) {
	test(`a ${slot} chord of Ctrl+C is refused`, () => {
		assert.throws(
			() =>
				chordsOf(
					changed((s) => (s.families.common[slot] = 'ctrl+c')),
					'linux'
				),
			{ message: `${where}: Ctrl+C interrupts the program` }
		);
	});
}

test('the unnamed chord cannot be Ctrl+C either', () => {
	assert.throws(
		() =>
			chordsOf(
				changed((s) => (s.unnamed = 'ctrl+c')),
				'windows'
			),
		{
			message: '[windows] unnamed: Ctrl+C interrupts the program'
		}
	);
});

for (const chord of [
	'c',
	'ctrl+',
	'ctrl+C',
	'ctrl+1',
	'ctrl+ab',
	'win+v',
	'Ctrl+v',
	'ctrl-v',
	'xctrl+v',
	'ctrl+insert',
	'ctrl+Insertx',
	5,
	['ctrl+v']
]) {
	test(`${JSON.stringify(chord)} is no chord`, () => {
		assert.throws(
			() =>
				chordsOf(
					changed((s) => (s.unnamed = chord)),
					'linux'
				),
			{
				message: `[linux] unnamed: "${chord}" is no chord of modifiers and one key`
			}
		);
	});
}

test('a family names its source', () => {
	assert.throws(
		() =>
			chordsOf(
				changed((s) => delete s.families.odd.source),
				'linux'
			),
		{
			message: '[linux.families.odd] names no source'
		}
	);
});

test('an application is listed once and in lowercase', () => {
	for (const app of ['Kitty', 'kitty']) {
		assert.throws(
			() =>
				chordsOf(
					changed((s) => s.families.odd.apps.push(app)),
					'linux'
				),
			{
				message: `[linux.families.odd]: "${app}" is listed twice or not lowercase`
			}
		);
	}
});

test('the default names a declared family', () => {
	assert.throws(
		() =>
			chordsOf(
				changed((s) => (s.default = 'gone')),
				'linux'
			),
		{
			message: '[linux] default names no family'
		}
	);
});

// ==========================================
// ==========================================
// ======= 3/ Generated files ===============
// ==========================================
// ==========================================

function load(t) {
	const repo = makeTree(t, {
		copy: [SCRIPT],
		files: {
			[SOURCE]: toml.stringify({ linux: section(), windows: section() }),
			[`${repoPath('{ergoptia.linux}')}/_generated/.keep`]: '',
			[`${repoPath('{ergoptia.windows}')}/_generated/.keep`]: ''
		}
	});
	return repo;
}

test('each operating system is read from its own section', (t) => {
	const repo = load(t);
	const windows = section();
	windows.unnamed = 'ctrl+shift+x';
	repo.write(SOURCE, toml.stringify({ linux: section(), windows }));
	const chords = require(repo.path(SCRIPT)).readChords();
	assert.equal(chords.linux.unnamed, 'ctrl+Insert');
	assert.equal(chords.windows.unnamed, 'ctrl+shift+x');
});

test('a refused chord is reported under its operating system', (t) => {
	for (const os of ['linux', 'windows']) {
		const repo = load(t);
		const tables = { linux: section(), windows: section() };
		tables[os].unnamed = 'ctrl+c';
		repo.write(SOURCE, toml.stringify(tables));
		assert.throws(() => require(repo.path(SCRIPT)).readChords(), {
			message: `[${os}] unnamed: Ctrl+C interrupts the program`
		});
	}
});

test('the command writes the Lua and AutoHotkey tables', (t) => {
	const repo = load(t);
	const run = repo.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, '[OK] terminal chords generated for Linux and Windows.\n');

	const rule = '='.repeat(78);
	const notice = 'AUTO-GENERATED from _shared/shortcuts/data/actions/terminal_chords.toml.';
	const refresh = 'DO NOT EDIT BY HAND — run `npm run codegen:terminal-chords` to refresh.';
	const pair = '{ copy = "ctrl+shift+c", paste = "ctrl+shift+v" }';
	assert.equal(
		repo.read(LUA),
		[
			'--- _generated/terminal_chords.lua',
			`--- ${notice}`,
			`--- ${refresh}`,
			'',
			`--- ${rule}`,
			'--- MODULE: Terminal Chords (Linux)',
			'--- DESCRIPTION:',
			'--- What Copy and Paste send to a terminal, by the last part of its application',
			'--- id, "" when it has no such chord. `fallback` is any other terminal\'s,',
			'--- `unnamed` the Copy of a window whose application is unknown.',
			`--- ${rule}`,
			'',
			'return {',
			'\tunnamed = "ctrl+Insert",',
			`\tfallback = ${pair},`,
			'\tapps = {',
			`\t\t["kitty"] = ${pair},`,
			`\t\t["foot"] = ${pair},`,
			'\t\t["xterm"] = { copy = "", paste = "alt+shift+Insert" },',
			'\t},',
			'}',
			''
		].join('\n')
	);

	const chord = (key) => `{ Key: "${key}", Mods: ["Ctrl", "Shift"] }`;
	const map = `Map("copy", ${chord('c')}, "paste", ${chord('v')})`;
	assert.equal(
		repo.read(AHK),
		[
			'\uFEFF; _generated/terminal_chords.ahk',
			`; ${notice}`,
			`; ${refresh}`,
			'#Requires AutoHotkey v2.0',
			'',
			`; ${rule}`,
			'; MODULE: Terminal Chords (Windows)',
			'; DESCRIPTION:',
			'; What Copy and Paste send to a terminal, by its lowercase process name.',
			"; `fallback` is any other terminal's, `unnamed` the Copy of a window whose",
			'; process is unknown.',
			`; ${rule}`,
			'',
			'; A function, not a global, so include order cannot matter.',
			'TerminalChordsData() {',
			'\treturn Map(',
			'\t\t"unnamed", { Key: "Insert", Mods: ["Ctrl"] },',
			`\t\t"fallback", ${map},`,
			'\t\t"apps", Map(',
			`\t\t\t"kitty", ${map},`,
			`\t\t\t"foot", ${map},`,
			'\t\t\t"xterm", Map("copy", "", "paste", { Key: "Insert", Mods: ["Alt", "Shift"] })',
			'\t\t)',
			'\t)',
			'}',
			''
		].join('\n')
	);
});
