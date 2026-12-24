// tools/test/editor-package/composer-reader-parity.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Reader Parity Tests
 * DESCRIPTION:
 * Holds parseModel of composer_model.js to what the Windows (parser.ahk) and
 * shared Lua (keylayout.lua) readers do with the same .keylayout: repeated
 * elements, refused numbers, and the place an unreadable tag is reported at.
 *
 * FEATURES & RATIONALE:
 * 1. Every case is one the three readers must agree on, so a layout cannot
 *    type one thing in the editor and another in a driver.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Composer, refuses, keylayout, oneMap } = require('../lib/editor-mutation-composer.cjs');

// ===============================
// ======= 1/ Repeated ids =======
// ===============================

// A repeated action id keeps the first action whole: a state only the later one
// declares is not merged into it, and a first action without states stays empty.
{
	const { actions } = Composer.parseModel(
		keylayout({
			actions:
				'<action id="a"><when state="none" output="a"/></action>' +
				'<action id="a"><when state="none" output="b"/><when state="acute" output="á"/></action>' +
				'<action id="empty"/><action id="empty"><when state="none" output="late"/></action>' +
				'<action id="z"><when state="none" output="z"/></action>'
		})
	);
	assert.deepEqual(
		actions,
		new Map([
			['a', new Map([['none', { output: 'a', next: '' }]])],
			['empty', new Map()],
			['z', new Map([['none', { output: 'z', next: '' }]])]
		])
	);
}

// =================================
// ======= 2/ Reported lines =======
// =================================

// The line is the file's own, whatever comments come before or around the tag.
for (const [text, line] of [
	['<!-- one\ntwo\nthree -->\n<key a>', 4],
	['<!-- one\ntwo --><key a>', 2],
	['<!-- a\n --><!-- b\n -->\n<!-- c\n -->\n\n<key a>\n<!-- d\n -->', 7],
	['<k<!-- in\nside -->ey a>', 1],
	['\n<key a>\n<!-- later\n -->', 2],
	['<!-- one\ntwo -->\n<!-- never\nclosed', 3]
])
	refuses(
		() => Composer.parseModel(text),
		'keylayout_malformed_tag',
		`keylayout_malformed_tag: line ${line}`,
		text
	);

// ==========================
// ======= 3/ Numbers =======
// ==========================

/** Layouts with one numeric attribute spelled as given, by the code that refuses it. */
const NUMBERS = {
	keylayout_default_index: (spelled) =>
		keylayout({ modifiers: `<modifierMap id="m"${spelled('defaultIndex')}></modifierMap>` }),
	keylayout_map_index: (spelled) =>
		keylayout({
			modifiers: `<modifierMap id="m"><keyMapSelect${spelled('mapIndex')}/></modifierMap>`
		}),
	keylayout_key_map_index: (spelled) =>
		keylayout({ sets: `<keyMapSet id="s"><keyMap${spelled('index')}/></keyMapSet>` }),
	keylayout_base_index: (spelled) =>
		keylayout({ sets: `<keyMapSet id="s"><keyMap index="0"${spelled('baseIndex')}/></keyMapSet>` }),
	keylayout_key_code: (spelled) =>
		keylayout({ sets: oneMap(`<key${spelled('code')} output="a"/>`) })
};
/** The number each of those layouts reads back. */
const READ = {
	keylayout_default_index: (model) => model.defaultIndex,
	keylayout_map_index: (model) => model.selects[0].index,
	keylayout_key_map_index: (model) => [...model.keyMapSets.get('s').keys()][0],
	keylayout_base_index: (model) => model.bases.get('s').get(0)[1],
	keylayout_key_code: (model) => [...model.keyMapSets.get('s').get(0).keys()][0]
};
for (const [code, layout] of Object.entries(NUMBERS)) {
	const read = (value) => Composer.parseModel(layout((name) => ` ${name}="${value}"`));
	for (const value of [
		'',
		' ',
		'x',
		'1x',
		'1 2',
		'1.5',
		'0.0',
		'1e1',
		'0x',
		'0xG',
		'--1',
		'9007199254740993'
	])
		refuses(() => read(value), code, `${code}: ${value}`, `${code} "${value}"`);
	// The spellings of an integer both the Windows and the Lua reader take.
	for (const [value, number] of [
		['7', 7],
		['007', 7],
		[' 7\t', 7],
		['+7', 7],
		['-7', -7],
		['0x1F', 31],
		['-0X1f', -31]
	])
		assert.equal(READ[code](read(value)), number, `${code} "${value}"`);
}
// Only an absent defaultIndex has a value of its own; an absent baseIndex is no base.
const absent = () => '';
assert.equal(Composer.parseModel(NUMBERS.keylayout_default_index(absent)).defaultIndex, 0);
assert.equal(Composer.parseModel(NUMBERS.keylayout_base_index(absent)).bases.size, 0);
for (const code of ['keylayout_map_index', 'keylayout_key_map_index', 'keylayout_key_code'])
	refuses(() => Composer.parseModel(NUMBERS[code](absent)), code, code, `absent ${code}`);

console.log('editor-package composer-reader-parity: OK');
