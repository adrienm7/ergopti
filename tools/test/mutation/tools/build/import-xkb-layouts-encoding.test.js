// tools/test/mutation/tools/build/import-xkb-layouts-encoding.test.js

/**
 * ==============================================================================
 * MODULE: XKB Layout Encoding Tests
 * DESCRIPTION:
 * What encode() makes of small XKB files and Compose trees of the test's own:
 * the merge of includes and keys, the levels of each shape, the keys that hold
 * a modifier and the dead keys' rules.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadBuildTool, tableFs } from './lib/load-build-tool.cjs';

const { encode } = loadBuildTool('import-xkb-layouts.cjs', { fs: tableFs({}) }).exports;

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

// ======================================
// ======= 1/ Keys and statements =======
// ======================================

test('a key types its first symbol list, however it is stated', () => {
	for (const body of [
		'[a,b]',
		' [ a, b ] ',
		'  [  a  ,  b  ]',
		' { [ a, b ] ',
		'{[a, b]',
		'  {  [a, b]',
		' symbols[Group1]= [ a, b ]',
		'symbols[Group1]=[a, b]',
		'  symbols  [  group1  ]  =  [ a, b ]',
		' type[Group1]="TWO", symbols[Group1] = [ a, b ]',
		' type= "TWO", [ a, b ], [ c, d ]',
		' actions[Group1]= [ NoAction() ], symbols[Group1]= [ a, b ]',
		'actions[Group1]=[NoAction()],symbols[Group1]=[a, b]',
		' xsymbols[Group1]= [ c ], [ a, b ]',
		' symbols[Group1]= "x" [ c ], [ a, b ]',
		' symbols[Group2]= [ c ], [ a, b ]'
	])
		assert.deepEqual(
			rowsOf(`key <AD01> {${body}${body.includes('{') ? '} ' : ''}};`),
			{ KeyQ: ['a', 'b', null, null] },
			body
		);
	for (const statement of ['key <AD01>{[a]}', 'key  <AD01>  { [ a ] }', 'key\n<AD01>\n{\n[a]\n}'])
		assert.deepEqual(rowsOf(`${statement};`), { KeyQ: ['a', null, null, null] });
});

test('a key without a symbol list types nothing and keeps what it had', () => {
	assert.deepEqual(
		rowsOf('key <AD01> { [ a ] };\nkey <AD01> { type[Group1]="TWO" };\nkey <AD02> { };'),
		{ KeyQ: ['a', null, null, null] }
	);
});

test('a later key goes over an earlier one, NoSymbol keeping what it had', () => {
	assert.deepEqual(
		rowsOf(`
			key <AD01> { [ a, b ] };
			key <AD01> { [ NoSymbol, c, d ] };
			key <AD02> { [ a, b, c ] };
			key <AD02> { [ e ] };
			key <AD03> { [ a, b ] };
			key <AD03> { [ VoidSymbol, NoSymbol ] };
			key <AD07> { [ NoSymbol, a ] };
			key <AD07> { [ NoSymbol, NoSymbol, b ] };`),
		{
			KeyQ: ['a', 'c', 'd', null],
			KeyW: ['e', 'b', 'c', null],
			KeyE: [null, 'b', null, null],
			KeyU: [null, 'a', 'b', null]
		}
	);
});

test('comments are no statement', () => {
	assert.deepEqual(
		rowsOf(`
			key <AD01> { [ a /* the first */, b // the second
			, c ] };
			/* key <AD01> { [ d ] };
			   key <AD02> { [ d ] }; */
			// key <AD01> { [ e ] };
			key <AD03> { [ a ] }; // key <AD07> { [ e ] };
			/* one */ key <AD08> { [ b ] }; /* two */`),
		{
			KeyQ: ['a', 'b', 'c', null],
			KeyE: ['a', null, null, null],
			KeyI: ['b', null, null, null]
		}
	);
});

test('a key off the measured board is left out, whatever it types', () => {
	assert.deepEqual(rowsOf('key <HNGL> { [ unknown1 ] };\nkey <FK01> { [ unknown2 ] };'), {});
	assert.deepEqual(
		rowsOf('key <AD01> { [ Return, VoidSymbol ] };\nkey <AD02> { [ NoSymbol ] };'),
		{}
	);
});

test('a keysym is a name, a Unicode one or a dead key', () => {
	assert.deepEqual(rowsOf('key <AD01> { [ dead_acute, U0259, U1F600, U10FFFF ] };'), {
		KeyQ: [{ dead: 'acute' }, 'ə', '😀', '\u{10ffff}']
	});
	for (const sym of ['nosuch', 'XU0041', 'U0041Z', 'U004', 'U0041000'])
		fails(() => rowsOf(`key <AD02> { [ ${sym} ] };`), `demo AD02 has the unknown keysym ${sym}`);
});

// ========================================
// ======= 2/ Sections and includes =======
// ========================================

test('a section ends at its own brace', () => {
	assert.deepEqual(rowsOf('key <AD01> { [ a ] };', section('key <AD02> { [ b ] };', 'later')), {
		KeyQ: ['a', null, null, null]
	});
	// Cut before the section's brace: its last character is taken for it.
	const cut = `xkb_symbols "demo" { ${ALTGR} key <AD01> { [ a ] }; key <AD02> { [ b ] }`;
	assert.deepEqual(encode(LAYOUT, context({ [DE]: cut })).rows, {
		KeyQ: ['a', null, null, null]
	});
	const tight = `xkb_symbols  "demo"{${ALTGR}key <AD01> { [ a ] };}`;
	const wide = `xkb_symbols\n"demo"\n  {${ALTGR}key <AD01> { [ a ] };}`;
	for (const text of [tight, wide])
		assert.deepEqual(encode(LAYOUT, context({ [DE]: text })).rows, {
			KeyQ: ['a', null, null, null]
		});
});

test('an include names a file and a section, joined by + or |', () => {
	const texts = {
		'symbols/latin':
			section('key <AD01> { [ a, b ] };', 'one') + section('key <AD02> { [ c ] };', 'two'),
		'symbols/it': section('key <AD03> { [ d ] };', 'basic')
	};
	assert.deepEqual(rowsOf('include "latin(one)"', '', texts), { KeyQ: ['a', 'b', null, null] });
	assert.deepEqual(
		rowsOf('include  "latin(two) + it"\nkey <AD02> { [ NoSymbol, e ] };', '', texts),
		{
			KeyW: ['c', 'e', null, null],
			KeyE: ['d', null, null, null]
		}
	);
	assert.deepEqual(rowsOf('include"latin(two)"', '', texts), {});
	assert.deepEqual(rowsOf('include "it(basic)|latin(one)"\ninclude "latin(two)"', '', texts), {
		KeyE: ['d', null, null, null],
		KeyQ: ['a', 'b', null, null],
		KeyW: ['c', null, null, null]
	});
});

test('each include name reads its file', () => {
	const names = {
		de: 'AD01',
		it: 'AD02',
		level3: 'AD03',
		level5: 'AD07',
		shift: 'AD08',
		latin: 'AC12',
		mine: 'LSGT',
		optimot: 'SPCE'
	};
	const files = {
		it: 'symbols/it',
		level3: 'symbols/level3',
		level5: 'symbols/level5',
		shift: 'symbols/shift',
		latin: 'symbols/latin',
		mine: 'mine_2.39',
		optimot: 'optimot/Optimot_Linux_ISO_18 [ISO].xkb'
	};
	const texts = {};
	for (const [name, file] of Object.entries(files))
		texts[file] = section(`key <${names[name]}> { [ a ] };`, 'x');
	const body = Object.keys(files)
		.map((name) => `include "${name}(x)"`)
		.concat('include "de(x)"')
		.join('\n');
	const rows = rowsOf(body, section('key <AD01> { [ a ] };', 'x'), texts);
	assert.deepEqual(Object.keys(rows).sort(), [
		'Backslash',
		'IntlBackslash',
		'KeyE',
		'KeyI',
		'KeyQ',
		'KeyU',
		'KeyW',
		'Space'
	]);
});

test('an include without a section reads the default one, else the first', () => {
	const key = (sym) => `key <AD01> { [ ${sym} ] };`;
	const included = (text) => rowsOf('include "it"', '', { 'symbols/it': text }).KeyQ[0];
	const [a, b, c] = ['a', 'b', 'c'].map((sym) => section(key(sym), sym));
	assert.equal(included(a + b), 'a');
	assert.equal(included(`${a}partial default alphanumeric_keys\n${b}`), 'b');
	assert.equal(included(`${a}default ${b}default ${c}`), 'b');
	assert.equal(included(`${a}mydefault ${b}default ${c}`), 'c');
	assert.equal(included(`${a}defaults ${b}default ${c}`), 'c');
	assert.equal(included(`${a}mydefault ${b}`), 'a');
});

test('an include or a section that is not there is refused', () => {
	const texts = { 'symbols/it': section('') };
	fails(() => rowsOf('include "us"'), 'no source for the include us');
	fails(() => rowsOf('include "it(nosuch)"', '', texts), 'it has no section nosuch');
	for (const part of ['it(', 'it(a)b', '(a)', '*it', 'it()'])
		fails(() => rowsOf(`include "${part}"`, '', texts), `unreadable include ${part}`);
	fails(
		() => encode({ ...LAYOUT, variant: 'other' }, context({ [DE]: section('') })),
		'de has no section other'
	);
});

// =========================
// ======= 3/ Shapes =======
// =========================

test('the neo shape keeps seven levels and states its modifiers', () => {
	const text = section(`
		key <AD01> { [ a, b, c, d, e, f, g, VoidSymbol, h ] };
		key <AD02> { [ a, VoidSymbol, c, Return, e, f, g, Return ] };
		key <AD03> { [ a ] };
		${NEO_MODIFIERS}`);
	const layout = { ...LAYOUT, shape: 'neo' };
	const ctx = context({ [DE]: text });
	assert.deepEqual(encode(layout, ctx), {
		rows: {
			KeyQ: ['a', 'b', 'c', 'd', 'e', 'f', 'g'],
			KeyW: ['a', null, 'c', null, 'e', 'f', 'g'],
			KeyE: ['a', null, null, null, null, null, null]
		},
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'mod3', hold: ['mod3'] },
			{ id: 'shift_mod3', shift: true, hold: ['mod3'] },
			{ id: 'mod4', hold: ['mod4'] },
			{ id: 'shift_mod4', shift: true, hold: ['mod4'] },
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
		},
		dead_rules: {}
	});
	assert.deepEqual(ctx.asked, ['XCompose']);
	fails(
		() => encode(layout, context({ [DE]: section('key <AD01> { [ a, b, c, d, e, f, g, h ] };') })),
		'demo AD01 types on level 8'
	);
});

test('a neo modifier is on one key of each hand', () => {
	const run = (keys) => () => encode({ ...LAYOUT, shape: 'neo' }, context({ [DE]: section(keys) }));
	const key = (name, sym) => `key <${name}> { [ ISO_Level${sym}_Shift ] };\n`;
	const mod4 = key('LSGT', 5) + key('RALT', 5);
	for (const mod3 of [
		'',
		key('CAPS', 3),
		key('BKSL', 3),
		key('CAPS', 3) + key('AD01', 3) + key('BKSL', 3),
		key('CAPS', 3) + key('AD07', 3) + key('BKSL', 3)
	])
		fails(run(mod3 + mod4), 'demo mod3 is not on one key of each hand');
	fails(run(key('CAPS', 3) + key('BKSL', 3)), 'demo mod4 is not on one key of each hand');
	fails(run(key('LFSH', 5)), 'demo holds mod4 on LFSH');
});

test('the altgr shape keeps four levels, the ones beyond holding shortcuts', () => {
	const ctx = context({
		[DE]: section(`key <AD01> { [ a, b, c, d, nosuch, f ] };\n${ALTGR}`)
	});
	assert.deepEqual(encode(LAYOUT, ctx), {
		rows: { KeyQ: ['a', 'b', 'c', 'd'] },
		dead_rules: {}
	});
	for (const keys of [
		'',
		'key <CAPS> { [ ISO_Level3_Shift ] };',
		`${ALTGR} key <CAPS> { [ ISO_Level3_Shift ] };`,
		`${ALTGR} key <CAPS> { [ ISO_Level5_Shift ] };`
	])
		fails(
			() => encode(LAYOUT, context({ [DE]: section(keys) })),
			'demo holds its third level off AltGr'
		);
});

test('the national shape adds the space bar and refuses a fifth level', () => {
	const layout = { ...LAYOUT, shape: 'national', compose: null };
	const run = (keys) => {
		const ctx = context({ [DE]: section(`${keys}\n${ALTGR}`) });
		return [encode(layout, ctx), ctx.asked];
	};
	assert.deepEqual(run('key <AD01> { [ a, b, c, d, Return ] };'), [
		{
			rows: { KeyQ: ['a', 'b', 'c', 'd'], Space: [' ', ' ', null, null] },
			dead_rules: {}
		},
		[null]
	]);
	fails(() => run('key <AD01> { [ a, b, c, d, e ] };'), 'demo AD01 types on level 5');
	fails(() => run('key <SPCE> { [ space ] };'), 'demo states its own space bar');
});

// ============================
// ======= 4/ Dead keys =======
// ============================

/** The dead-key rules of a four-level layout. */
const rulesOf = (keys, compose) =>
	encode(LAYOUT, context({ [DE]: section(`${keys}\n${ALTGR}`) }, compose)).dead_rules;

test('a rule reads what the layout types, by its keysym', () => {
	const keys = `
		key <AD01> { [ dead_ogonek, x ] };
		key <AD02> { [ a, U0259, plus, eacute ] };`;
	assert.deepEqual(
		rulesOf(keys, [
			['dead_ogonek a', 'ą'],
			['dead_ogonek x', ''],
			['dead_ogonek schwa', '1'],
			['dead_ogonek U00E9', '2'],
			['dead_ogonek KP_Add', '3'],
			['dead_ogonek b', 'not typed'],
			['dead_ogonek nosuch', 'unknown'],
			['dead_ogonek Return', 'types nothing'],
			['dead_ogonek dead_acute', 'no such dead key'],
			['dead_ogonek dead_ogonek', '˛'],
			['dead_horn a', 'no such dead key'],
			['a', 'no dead key']
		]),
		{ ogonek: { a: 'ą', ə: '1', 'dead:ogonek': '˛' } }
	);
	assert.deepEqual(rulesOf(keys, [['dead_ogonek', 'x']]), {}, 'a dead key alone has no rule');
	assert.deepEqual(rulesOf(keys, []), {});
});

test('a character another key of the same code replaced has no rule', () => {
	const keys = `
		key <AD01> { [ dead_ogonek ] };
		key <AC12> { [ a, e ] };
		key <BKSL> { [ b ] };`;
	assert.deepEqual(
		rulesOf(keys, [
			['dead_ogonek a', '1'],
			['dead_ogonek b', '2']
		]),
		{ ogonek: { b: '2' } }
	);
});

test('of two keysyms of one character, the one on the lower level decides', () => {
	const both = [
		['dead_ogonek plus', 'plus'],
		['dead_ogonek KP_Add', 'keypad']
	];
	const swapped = both.toReversed();
	const rule = (keys, compose) =>
		rulesOf(`key <AD01> { [ dead_ogonek ] };\n${keys}`, compose).ogonek['+'];
	const low = 'key <AD02> { [ plus, a, KP_Add ] };';
	const high = 'key <AD02> { [ KP_Add, a, plus ] };';
	assert.deepEqual([rule(low, both), rule(low, swapped)], ['plus', 'plus']);
	assert.deepEqual([rule(high, both), rule(high, swapped)], ['keypad', 'keypad']);
	const level = 'key <AD02> { [ plus ] };\nkey <AD03> { [ KP_Add ] };';
	assert.deepEqual([rule(level, both), rule(level, swapped)], ['plus', 'keypad'], 'the first');
	// The lowest level counts, whichever key comes first.
	for (const keys of [
		'key <AD02> { [ a, b, plus ] };\nkey <AD03> { [ plus, KP_Add ] };',
		'key <AD03> { [ plus, KP_Add ] };\nkey <AD07> { [ a, b, plus ] };'
	])
		assert.deepEqual([rule(keys, both), rule(keys, swapped)], ['plus', 'plus']);
});

test('a longer sequence enters a state of its own, when it leads somewhere', () => {
	const rules = rulesOf('key <AD01> { [ dead_ogonek, dead_acute, a, e ] };', [
		['dead_ogonek a e', '1'],
		['dead_ogonek dead_acute a', '2'],
		['dead_ogonek dead_acute e a', '3'],
		['dead_ogonek e b', 'not typed']
	]);
	assert.deepEqual(rules, {
		'ogonek>a': { e: '1' },
		'ogonek>acute>e': { a: '3' },
		'ogonek>acute': { a: '2', e: { dead: 'ogonek>acute>e' } },
		ogonek: { a: { dead: 'ogonek>a' }, 'dead:acute': { dead: 'ogonek>acute' } }
	});
	assert.deepEqual(Object.keys(rules), ['ogonek>a', 'ogonek>acute>e', 'ogonek>acute', 'ogonek']);
	assert.deepEqual(
		rulesOf('key <AD01> { [ dead_ogonek, e ] };', [['dead_ogonek e b', 'not typed']]),
		{}
	);
});

test('dead keys are listed by name', () => {
	const compose = [
		['dead_ogonek a', '1'],
		['dead_horn a', '2']
	];
	assert.deepEqual(Object.keys(rulesOf('key <AD01> { [ dead_ogonek, dead_horn, a ] };', compose)), [
		'horn',
		'ogonek'
	]);
});

test('what Unicode composes for a standard accent is left out', () => {
	const keys = `
		key <AD01> { [ dead_acute, dead_grave, space, a ] };
		key <AD02> { [ e, x, U00B4 ] };`;
	assert.deepEqual(
		rulesOf(keys, [
			['dead_acute a', 'á'],
			['dead_acute e', 'ę'],
			['dead_acute x', 'x\u0301'],
			['dead_acute space', '´'],
			['dead_acute U00B4', '´'],
			['dead_acute dead_acute', '´'],
			['dead_acute dead_grave a', 'á'],
			['dead_acute dead_grave e', 'è'],
			['dead_grave space', "'"],
			['dead_grave a', 'à']
		]),
		{
			'acute>grave': { a: 'á', e: 'è' },
			acute: {
				e: 'ę',
				x: 'x\u0301',
				'´': '´',
				'dead:acute': '´',
				'dead:grave': { dead: 'acute>grave' }
			},
			grave: { ' ': "'" }
		}
	);
	assert.deepEqual(
		rulesOf(keys, [
			['dead_acute a', 'á'],
			['dead_acute space', '´']
		]),
		{},
		'an accent left with no rule is not stated'
	);
	// Of an accent the readers do not know, every rule is kept.
	assert.deepEqual(rulesOf('key <AD01> { [ dead_horn, o ] };', [['dead_horn o', 'ơ']]), {
		horn: { o: 'ơ' }
	});
});
