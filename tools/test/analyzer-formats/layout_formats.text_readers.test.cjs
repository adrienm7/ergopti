// tools/test/analyzer-formats/layout_formats.text_readers.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Formats Text Readers
 * DESCRIPTION:
 * What the XKB and Kalamine readers make of a file: its names, its keys, its
 * dead keys and what they report.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');
const row = (a = null, b = null, c = null, d = null) => [a, b, c, d];
const invalid = (detail) => ({ code: 'format_invalid', detail });
const xkbRows = {
	ISO: [
		[2, 'TLDE AE01 AE02 AE03 AE04 AE05 AE06 AE07 AE08 AE09 AE10 AE11 AE12'],
		[11, 'AD01 AD02 AD03 AD04 AD05 AD06 AD07 AD08 AD09 AD10 AD11 AD12'],
		[12, 'AC01 AC02 AC03 AC04 AC05 AC06 AC07 AC08 AC09 AC10 AC11 BKSL'],
		[9, 'LSGT AB01 AB02 AB03 AB04 AB05 AB06 AB07 AB08 AB09 AB10']
	],
	ANSI: [
		[2, 'TLDE AE01 AE02 AE03 AE04 AE05 AE06 AE07 AE08 AE09 AE10 AE11 AE12'],
		[11, 'AD01 AD02 AD03 AD04 AD05 AD06 AD07 AD08 AD09 AD10 AD11 AD12 BKSL'],
		[12, 'AC01 AC02 AC03 AC04 AC05 AC06 AC07 AC08 AC09 AC10 AC11'],
		[15, 'AB01 AB02 AB03 AB04 AB05 AB06 AB07 AB08 AB09 AB10']
	],
	ERGO: [
		[2, 'TLDE AE01 AE02 AE03 AE04 AE05 AE06 AE07 AE08 AE09 AE10 AE11 AE12'],
		[8, 'AD01 AD02 AD03 AD04 AD05 AD06 AD07 AD08 AD09 AD10 AD11 AD12'],
		[8, 'AC01 AC02 AC03 AC04 AC05 AC06 AC07 AC08 AC09 AC10 AC11 BKSL'],
		[2, 'LSGT AB01 AB02 AB03 AB04 AB05 AB06 AB07 AB08 AB09 AB10']
	]
};
/** A block drawing « line, column, character » marks on blank lines. */
const block = (marks) => {
	const lines = Array.from({ length: 13 }, () => Array(100).fill(' '));
	for (const [line, column, char] of marks) lines[line][column] = char;
	return `\n${lines.map((l) => l.join('')).join('\n')}`;
};

// ====================================
// ======= 1/ XKB symbols =============
// ====================================

/** Xkb symbols. */
function xkbSymbols() {
	const xkb = [
		'xkb_symbols   "first"{',
		'  include  "latin(basic)"',
		'  include "level3(ralt_switch)"',
		'  name[Group1]   =   "First one";',
		'  key   <AC01>   { [ a, A ] };',
		'  key <AC02>{[ s ]};',
		'  key <FK01> { [ F1 ] };',
		'  key <AC03> { type = "X" };',
		'  key <ZZZZ> { type = "X" };',
		'  }  ;',
		'xkb_symbols "second"   {',
		'  key <AC01> { [ b ] };',
		'};'
	].join('\n');
	const first = F.fromXkb(xkb);
	assert.equal(first.format, 'xkb');
	assert.equal(first.layout.name, 'First one');
	assert.equal(first.layout.id, 'first');
	assert.deepStrictEqual(first.layout.rows, { KeyA: row('a', 'A'), KeyS: row('s') });
	assert.deepStrictEqual(first.unmapped, [
		{ what: 'include', detail: 'latin(basic)' },
		{ what: 'include', detail: 'level3(ralt_switch)' },
		{ what: 'key', detail: 'FK01' }
	]);
	const second = F.fromXkb(xkb, 'second');
	assert.equal(second.layout.name, 'second');
	assert.deepStrictEqual(second.layout.rows, { KeyA: row('b') });
	assert.throws(() => F.fromXkb(xkb, 'third'), invalid('xkb_symbols third'));
	assert.throws(() => F.fromXkb('nothing here'), invalid('xkb_symbols'));
	const empty = F.fromXkb('xkb_symbols "e" {\n name[Group1]="" ;\n};');
	assert.equal(empty.layout.name, '');
}

/** Xkb brackets. */
function xkbBrackets() {
	// Which bracket of a key statement lists its levels.
	const body = (text) =>
		F.fromXkb(`xkb_symbols "a" {\n key <AC01> {${text}};\n};`).layout.rows.KeyA;
	for (const text of [
		'[ a ]',
		'symbols[Group1]= [ a ]',
		'symbols [ Group1 ]  =  [ a ]',
		' Symbols[group1]=[a]',
		'type[Group1]="FOUR", symbols[Group1]= [ a ], actions[Group1]= [ b ]',
		'type [Group1]="FOUR", [ a ]',
		'actions[Group1]= [ b ], [ a ]',
		'actions[Group1]=[b], symbols[Group1]=[a]'
	])
		assert.deepStrictEqual(body(text), row('a'), text);
	for (const text of [
		'type[Group1]="X"',
		'actions[Group1]= [ b ]',
		'x symbols[Group1]= [ b ]',
		'symbols[Group1]= = [ b ]',
		'symbols[Group2]= [ b ]'
	])
		assert.equal(body(text), undefined, text);
	for (const sym of ['1scircumflex', 'scircumflex1'])
		assert.deepStrictEqual(F.fromXkb(`xkb_symbols "a" {\n key <AC01> {[ ${sym} ]};\n};`).unmapped, [
			{ what: 'keysym', detail: `AC01:${sym}` }
		]);

	// The accents a dead key composes, and what it types alone, as X11 does.
	const accents = [
		['grave', 'a', 'à', '`'],
		['acute', 'a', 'á', "'"],
		['circumflex', 'a', 'â', '^'],
		['tilde', 'n', 'ñ', '~'],
		['macron', 'a', 'ā', '¯'],
		['breve', 'a', 'ă', '˘'],
		['abovedot', 'z', 'ż', '˙'],
		['diaeresis', 'u', 'ü', '"'],
		['abovering', 'a', 'å', '°'],
		['doubleacute', 'o', 'ő', '˝'],
		['doublegrave', 'a', 'ȁ'],
		['invertedbreve', 'a', 'ȃ'],
		['belowdot', 'a', 'ạ', '\u0323'],
		['belowcomma', 's', 'ș', ','],
		['cedilla', 'c', 'ç', '¸'],
		['ogonek', 'a', 'ą', '˛'],
		['caron', 'c', 'č', 'ˇ']
	];
	for (const [accent, letter, composed, alone] of accents) {
		const out = F.fromXkb(`xkb_symbols "a" {\n key <AC01> {[ ${letter}, dead_${accent} ]};\n};`);
		const rules = { [letter]: composed };
		if (alone) rules[' '] = alone;
		assert.deepStrictEqual(out.layout.dead, { [accent]: rules }, accent);
		assert.deepStrictEqual(out.unmapped, []);
	}
	// A dead key of no standard accent and no rules is reported.
	const greek = F.fromXkb('xkb_symbols "a" {\n key <AC01> {[ a, dead_greek ]};\n};');
	assert.deepStrictEqual(greek.layout.dead, { greek: {} });
	assert.deepStrictEqual(greek.unmapped, [{ what: 'dead_key_rules', detail: 'greek' }]);
}

// ====================================
// ======= 2/ Accent composition ======
// ====================================

/** Accent composition. */
function accentComposition() {
	const composing = {
		rows: { KeyA: ['a', 'aa', { dead: 'x' }, null], KeyB: ['b', 'e', '1', 'o'] },
		dead: { s: { e: 'kept', ' ': 'sp' } }
	};
	const rules = F.composeAccent(composing, 's', 'acute');
	assert.equal(rules, composing.dead.s);
	assert.deepStrictEqual(rules, { e: 'kept', ' ': 'sp', a: 'á', o: 'ó' });
	const none = { rows: { KeyA: ['a'] }, dead: {} };
	assert.deepStrictEqual(F.composeAccent(none, 'n', 'stroke'), {});
	assert.deepStrictEqual(none.dead, { n: {} });
}

// ====================================
// ======= 3/ Kalamine JSON ===========
// ====================================

/** Kalamine json. */
function kalamineJson() {
	// Kalamine's dead keys, « id:name ».
	const names = Object.fromEntries(
		[
			'**:odk *`:grave *‟:doublegrave *´:acute *”:doubleacute *^:circumflex *ˇ:caron',
			'*˘:breve *⁻:invertedbreve *~:tilde *¯:macron *¨:diaeresis *˚:abovering *¸:cedilla',
			'*,:belowcomma *˛:ogonek */:stroke *˙:abovedot *.:belowdot *µ:greek *¤:currency'
		]
			.join(' ')
			.split(' ')
			.map((word) => word.split(':'))
	);
	for (const [id, name] of Object.entries(names)) {
		const out = F.fromKalamineJson({ keymap: { KeyA: [id] }, deadkeys: { [id]: { z: 'Z' } } });
		assert.deepStrictEqual(out.layout.rows.KeyA, row({ dead: name }), id);
		assert.equal(out.layout.dead[name].z, 'Z', id);
		// Written back, the dead key is the same Kalamine character.
		const toml = F.toKalamineToml(out.layout).text;
		assert.ok(toml.includes(id), `${id} written`);
	}
	const json = F.fromKalamineJson({
		name: 'My Kalamine',
		keymap: {
			KeyA: ['a', 'A', '', 5, 'extra'],
			KeyB: ['**', '*', '*?x'],
			KeyC: 'not a list'
		},
		deadkeys: {
			'**': { a: 'à', '**': 'é', '*`': '*^', b: 7, '*': 'star', x: '*' }
		}
	});
	assert.equal(json.format, 'kalamine_json');
	assert.equal(json.layout.id, 'my_kalamine');
	assert.deepStrictEqual(json.layout.rows, {
		KeyA: row('a', 'A'),
		KeyB: row({ dead: 'odk' }, '*', { dead: 'dead_x' })
	});
	assert.deepStrictEqual(json.layout.dead.odk, {
		a: 'à',
		'dead:odk': 'é',
		'dead:grave': { dead: 'circumflex' },
		'*': 'star',
		x: '*'
	});
	assert.deepStrictEqual(
		json.unmapped.filter((entry) => entry.what === 'dead_key_rules').map((entry) => entry.detail),
		['dead_?x']
	);
	assert.equal(F.fromKalamineJson({ keymap: {} }).layout.name, 'Kalamine layout');
	for (const bad of [null, {}, { keymap: 'a' }])
		assert.throws(() => F.fromKalamineJson(bad), invalid('keymap'));
	for (const table of [null, 'abc'])
		assert.throws(
			() => F.fromKalamineJson({ keymap: {}, deadkeys: { '*^': table } }),
			invalid('deadkeys *^')
		);
}

// ====================================
// ======= 4/ Kalamine TOML ===========
// ====================================

/** Kalamine boards. */
function kalamineBoards() {
	for (const [geometry, rows] of Object.entries(xkbRows)) {
		const marks = [];
		const expected = {};
		let next = 0x4e00;
		rows.forEach(([offset, keys], r) => {
			keys.split(' ').forEach((name, k) => {
				const at = offset + 6 * k;
				const chars = [0, 1, 2, 3].map(() => String.fromCodePoint(next++));
				marks.push(
					[2 + 3 * r, at, chars[0]],
					[1 + 3 * r, at, chars[1]],
					[2 + 3 * r, at + 2, chars[2]],
					[1 + 3 * r, at + 2, chars[3]]
				);
				expected[F.XKB_KEYS[name]] = chars;
			});
		});
		expected.Space = row(' ');
		const out = F.fromKalamineToml({ geometry: geometry.toLowerCase(), full: block(marks) });
		assert.deepStrictEqual(out.layout.rows, expected, geometry);
	}
}

/** Kalamine blocks. */
function kalamineBlocks() {
	// Without a geometry the board is ISO; an unknown one is refused.
	const isoQ = F.fromKalamineToml({ full: block([[5, 11, 'q']]) });
	assert.deepStrictEqual(isoQ.layout.rows.KeyQ, row('q'));
	assert.equal(isoQ.format, 'kalamine_toml');
	assert.equal(isoQ.layout.name, 'Kalamine layout');
	assert.equal(F.fromKalamineToml({ name: 'N N' }).layout.id, 'n_n');
	assert.throws(() => F.fromKalamineToml({ geometry: 'jis' }), {
		code: 'format_unsupported_board',
		detail: 'JIS'
	});
	// Blank levels: the base takes the Shift's lower case, the AltGr Shift its upper.
	const blanks = F.fromKalamineToml({
		full: block([
			[4, 11, 'Q'],
			[5, 19, 'é'],
			[4, 23, 'E'],
			[5, 25, '1'],
			[5, 29, 'x'],
			[4, 31, 'y']
		])
	});
	assert.deepStrictEqual(blanks.layout.rows.KeyQ, row('q', 'Q'));
	assert.deepStrictEqual(blanks.layout.rows.KeyW, row(null, null, 'é', 'É'));
	assert.deepStrictEqual(blanks.layout.rows.KeyE, row('e', 'E', '1'));
	assert.deepStrictEqual(blanks.layout.rows.KeyR, row('x', null, null, 'y'));
	// A dead base under a blank Shift keeps both as they are.
	const deadBase = F.fromKalamineToml({
		full: block([
			[5, 10, '*'],
			[5, 11, '^'],
			[5, 16, '*'],
			[5, 17, '?']
		])
	});
	assert.deepStrictEqual(deadBase.layout.rows.KeyQ, row({ dead: 'circumflex' }));
	assert.deepStrictEqual(deadBase.layout.rows.KeyW, row({ dead: 'dead' }));
	assert.deepStrictEqual(deadBase.unmapped, [{ what: 'dead_key_rules', detail: 'dead_?' }]);

	// The base block with its 1dk column, the altgr block, the space bar.
	const two = F.fromKalamineToml({
		base: block([
			[5, 11, 'a'],
			[5, 13, 'à'],
			[4, 13, 'À'],
			[5, 16, '*'],
			[5, 17, '*'],
			[5, 19, 'b']
		]),
		altgr: block([
			[5, 13, '('],
			[4, 13, ')'],
			[5, 11, 'z']
		]),
		spacebar: { shift: 'S', altgr: 'G', altgr_shift: 'H', '1dk': 'D' }
	});
	assert.deepStrictEqual(two.layout.rows.KeyQ, row('a', null, '(', ')'));
	assert.deepStrictEqual(two.layout.rows.Space, row(' ', 'S', 'G', 'H'));
	assert.deepStrictEqual(two.layout.dead, { odk: { a: 'à', ' ': 'D' } });
	// A 1dk key alone still makes its table, typing an apostrophe after a space.
	const lone = F.fromKalamineToml({
		full: block([
			[5, 16, '*'],
			[5, 17, '*']
		]),
		spacebar: { shift: 1, altgr: 2, altgr_shift: 3 }
	});
	assert.deepStrictEqual(lone.layout.dead, { odk: { ' ': "'" } });
	assert.deepStrictEqual(lone.layout.rows.Space, row(' '));
	assert.deepStrictEqual(lone.unmapped, []);
	assert.deepStrictEqual(F.fromKalamineToml({}).layout.dead, {});
}

module.exports = async () => {
	xkbSymbols();
	xkbBrackets();
	accentComposition();
	kalamineJson();
	kalamineBoards();
	kalamineBlocks();
};
