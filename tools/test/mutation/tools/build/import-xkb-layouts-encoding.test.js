// tools/test/mutation/tools/build/import-xkb-layouts-encoding.test.js

/**
 * ==============================================================================
 * MODULE: XKB Layout Encoding Tests
 * DESCRIPTION:
 * What encode() makes of small XKB files of the test's own: the merge of
 * includes and keys, the levels of each shape and the keys that hold a modifier.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import {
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
} from './lib/xkb-encoding.cjs';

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
		...NEO_FIELDS,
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
