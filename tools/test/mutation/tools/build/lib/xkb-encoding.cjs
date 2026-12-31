// tools/test/mutation/tools/build/lib/xkb-encoding.cjs

/**
 * ==============================================================================
 * MODULE: XKB Encoding Test World
 * DESCRIPTION:
 * The import context, sections and assertions of the XKB encoding suites, and the
 * fields of the neo shape.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadBuildTool, tableFs } = require('./load-build-tool.cjs');

const { encode } = loadBuildTool('imports/import-xkb-layouts.cjs', { fs: tableFs({}) }).exports;

const DE = 'symbols/de';
// Each hand holds Mod3 and Mod4 on one key.
const NEO_MODIFIERS = `
	key <CAPS> { [ ISO_Level3_Shift ] };
	key <BKSL> { [ ISO_Level3_Shift ] };
	key <LSGT> { [ ISO_Level5_Shift ] };
	key <RALT> { [ ISO_Level5_Shift ] };`;
const ALTGR = 'key <RALT> { [ ISO_Level3_Shift ] };';
const VALUES = { plus: 0x2b, KP_Add: 0xffab, equal: 0x3d, space: 0x20, eacute: 0xe9, less: 0x3c };

/** The keysyms the tests type: the letters, some signs and two function keys. */
function keysyms() {
	const table = new Map();
	for (const letter of 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789')
		table.set(letter, { value: letter.codePointAt(0), char: letter });
	const chars = { plus: '+', KP_Add: '+', equal: '=', space: ' ', eacute: 'é', less: '<' };
	for (const [name, char] of Object.entries(chars)) table.set(name, { value: VALUES[name], char });
	table.set('Return', { value: 0xff0d, char: null });
	table.set('schwa', { value: 0x1000259, char: 'ə' });
	return table;
}

/**
 * An import context on the test's files.
 * @param {Object<string, string>} texts Source path → text.
 * @param {Array} [compose] The Compose sequences: [keysym names, output].
 * @returns {object} The context; `asked` holds the Compose files asked for.
 */
function context(texts, compose = []) {
	const tree = new Map();
	for (const [names, output] of compose) {
		let level = tree;
		names.split(' ').forEach((name, at, all) => {
			if (at === all.length - 1) level.set(name, { output });
			else {
				if (!level.has(name)) level.set(name, { next: new Map() });
				level = level.get(name).next;
			}
		});
	}
	const standard = {
		KeyQ: 'l5',
		KeyW: 'l4',
		KeyE: 'l3',
		KeyU: 'r2',
		KeyI: 'r3',
		Space: 't',
		CapsLock: 'l5',
		IntlBackslash: 'l5',
		Backslash: 'r5',
		AltRight: 'r1'
	};
	const asked = [];
	return {
		asked,
		texts: new Map(Object.entries(texts)),
		model: { fingerings: { standard }, modifier_keys: { altgr: 'AltRight' } },
		codes: {
			AD01: 'KeyQ',
			AD02: 'KeyW',
			AD03: 'KeyE',
			AD07: 'KeyU',
			AD08: 'KeyI',
			AC12: 'Backslash',
			BKSL: 'Backslash',
			LSGT: 'IntlBackslash',
			SPCE: 'Space',
			HNGL: 'Lang1'
		},
		typing: new Set(Object.keys(standard)),
		keysyms: keysyms(),
		tree: (file) => {
			asked.push(file);
			return tree;
		},
		accents: { acute: '\u0301', grave: '\u0300', 'acute>grave': '\u0301' },
		alone: (accent) => ({ acute: '´', grave: '`' })[accent]
	};
}

/** The layout of the section « demo » of symbols/de. */
const LAYOUT = { id: 'demo', file: 'de', variant: 'demo', shape: 'altgr', compose: 'XCompose' };
const section = (body, name = 'demo') => `xkb_symbols "${name}" {\n${body}\n};\n`;

/**
 * The rows of a four-level layout, its AltGr key added.
 * @param {string} body The keys of its section.
 * @param {string} [others] Text after the section.
 * @param {object} [texts] Other source files.
 * @returns {object} Its rows.
 */
const rowsOf = (body, others = '', texts = {}) =>
	encode(LAYOUT, context({ [DE]: section(`${body}\n${ALTGR}`) + others, ...texts })).rows;

/** Asserts the whole message encode() fails with. */
const fails = (run, message) => assert.throws(run, { message: `import-xkb-layouts: ${message}` });

/** The levels and modifiers the neo shape states. */
const NEO_FIELDS = {
	levels: [
		{ id: 'base' },
		{ id: 'shift', shift: true },
		...['mod3', 'mod4'].flatMap((mod) => [
			{ id: mod, hold: [mod] },
			{ id: `shift_${mod}`, shift: true, hold: [mod] }
		]),
		{ id: 'mod3_mod4', hold: ['mod3', 'mod4'] }
	],
	modifiers: {
		mod3: {
			label: 'Mod3',
			for_left_hand: ['Backslash', 'CapsLock'],
			for_right_hand: ['CapsLock', 'Backslash']
		},
		mod4: {
			label: 'Mod4',
			for_left_hand: ['AltRight', 'IntlBackslash'],
			for_right_hand: ['IntlBackslash', 'AltRight']
		}
	}
};

module.exports = {
	NEO_FIELDS,
	encode,
	DE,
	NEO_MODIFIERS,
	ALTGR,
	context,
	LAYOUT,
	section,
	rowsOf,
	fails
};
