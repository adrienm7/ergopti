// tools/test/analyzer-formats/layout_formats.text_writers.test.cjs

/**
 * ==============================================================================
 * MODULE: Text Writers Behaviour
 * DESCRIPTION:
 * The Kalamine TOML, Oxeylyzer DOF, genkey and cmini files the writers give,
 * and every loss they name instead of dropping it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { createRequire } = require('node:module');
const { formats, plain } = require('./layout_formats.writers_fixtures.cjs');

const { parse: parseToml } = createRequire(path.join(__dirname, '../../../package.json'))(
	'smol-toml'
);
const F = formats();
const same = (actual, expected, what) => assert.deepStrictEqual(plain(actual), expected, what);
const lost = (what, detail) => ({ what, detail });
const row = (...cells) => cells.concat(Array(Math.max(0, 4 - cells.length)).fill(null));

const LEVELS = [
	{ id: 'base' },
	{ id: 'shift', shift: true },
	{ id: 'mod3', hold: ['mod3'] },
	{ id: 'shift_mod3', shift: true, hold: ['mod3'] },
	{ id: 'mod4', hold: ['mod4'] }
];
const MODIFIERS = {
	mod3: { label: 'Mod3' },
	mod4: { label: 'Mod4' },
	mod5: { label: 'Mod5' }
};
const neo = (rows) => ({ id: 'neo', levels: LEVELS, modifiers: MODIFIERS, rows, dead: {} });

// ===============================
// ======= 1/ Kalamine ===========
// ===============================

function kalamine() {
	const sent = {
		id: 'k',
		name: 'Ma "disposition"',
		rows: {
			Backquote: row('²', '³'),
			KeyQ: row('a', 'A', 'æ', 'Æ'),
			KeyP: row({ dead: 'odk' }, '1', { dead: 'grave' }, { dead: 'greek' }),
			Slash: row('!', '§'),
			IntlBackslash: row('<', '>'),
			Space: row(' '),
			IntlRo: row('r')
		},
		dead: {}
	};
	const { text, unmapped } = F.toKalamineToml(sent);
	same(unmapped, []);
	assert.ok(text.startsWith('name = "Ma \\"disposition\\""\ngeometry = "ISO"\n\nfull = \'\'\'\n┌'));
	assert.ok(text.endsWith("┛\n'''\n"), JSON.stringify(text.slice(-12)));
	const back = F.fromKalamineToml(parseToml(text)).layout;
	for (const code of ['Backquote', 'KeyQ', 'KeyP', 'Slash', 'IntlBackslash'])
		same(back.rows[code], sent.rows[code], code);
	assert.equal(back.rows.KeyW, undefined);
	assert.ok(F.toKalamineToml({ id: 'bare', rows: {} }).text.startsWith('name = "bare"\n'));
	// Several characters and a dead key Kalamine lacks are named, never cut.
	const losses = F.toKalamineToml({
		id: 'l',
		rows: { KeyQ: row('ab', { dead: 'mine' }, '😀') }
	});
	same(losses.unmapped, [lost('multi_character', 'ab'), lost('dead_key', 'mine')]);
	assert.ok(losses.text.includes('😀'));
	assert.ok(!losses.text.includes('ab') && !losses.text.includes('*'));
	// A fourth level of one's own is left out and named.
	same(F.toKalamineToml(neo({ KeyQ: [null, null, null, null, 'm'] })).unmapped, [
		lost('layer', 'Mod4')
	]);
}

// ===============================
// ======= 2/ DOF ================
// ===============================

const DOF_EMPTY = [
	'bsp ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ bsp',
	'tb ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ret',
	'cps ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~',
	'shft ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ shft',
	'~ ~ ~ ~ ~ ~ ~ ~'
];
const dofOf = (rows, extra) => {
	const out = F.toDof({ id: 'd', rows, ...extra });
	return { json: JSON.parse(out.text), text: out.text, unmapped: plain(out.unmapped) };
};
/** The token a layout writes on KeyQ's place, on one layer. */
const tokenOf = (layer) => layer[1].split(' ')[1];

function dof() {
	const empty = F.toDof({ id: 'd', rows: {} });
	assert.equal(empty.unmapped.length, 0);
	// The first row has no key on its left: the Backquote key is there.
	const board = DOF_EMPTY.slice();
	board[0] = '~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ ~ bsp';
	const expected = {
		name: 'd',
		board: 'iso',
		anchor: [0, 0],
		layers: { main: board, shift: board },
		fingering: 'traditional'
	};
	assert.equal(empty.text, `${JSON.stringify(expected, null, 4)}\n`);
	const angled = dofOf({}, { name: 'N', fingering: 'angle' }).json;
	same([angled.name, angled.fingering], ['N', 'angle']);
}

function dofTokens() {
	const cells = [
		['a', 'a'],
		[' ', 'spc'],
		['~', '\\~'],
		['*', '\\*'],
		['ab', 'ab'],
		['a#', 'a#'],
		['#', '#'],
		['@', '@'],
		['&', '&'],
		['x\\*', 'x\\*'],
		['\\a', '\\a'],
		['Tab', '#Tab'],
		['spc', '#spc'],
		['#x', '##x'],
		['@x', '#@x'],
		['&x', '#&x'],
		['\\~x', '#\\~x'],
		['\\*x', '#\\*x'],
		['\\#x', '#\\#x'],
		['\\@x', '#\\@x'],
		['\\&x', '#\\&x'],
		['😀', '😀']
	];
	for (const [cell, token] of cells) {
		const written = dofOf({ KeyQ: row(cell) });
		assert.equal(tokenOf(written.json.layers.main), token, JSON.stringify(cell));
		same(written.unmapped, [], JSON.stringify(cell));
	}
	// A dead key, or a space other than the space bar's, is named once.
	const bad = dofOf({
		KeyQ: row({ dead: 'acute' }, '\u00a0'),
		KeyW: row({ dead: 'acute' }, '\t'),
		KeyE: row('\n', 'x y')
	});
	assert.equal(tokenOf(bad.json.layers.main), '~');
	assert.equal(tokenOf(bad.json.layers.shift), '~');
	same(bad.unmapped, [
		lost('dead_key', 'acute'),
		lost('character', 'KeyE: U+000A'),
		lost('character', 'KeyQ: U+00A0'),
		lost('character', 'KeyW: U+0009'),
		lost('character', 'KeyE: U+0078')
	]);

	// A key the ISO board lacks is named with its characters.
	same(
		dofOf({
			IntlRo: row('a', { dead: 'x' }, 'b'),
			IntlYen: row({ dead: 'x' }),
			KeyA: row('k')
		}).unmapped,
		[lost('key', 'IntlRo (a b)')]
	);
}

function dofLayers() {
	// AltGr layers only when a key types there; a short row types nothing there.
	const two = dofOf({ KeyQ: ['a', 'A'] }).json.layers;
	same(Object.keys(two), ['main', 'shift']);
	const three = dofOf({ KeyQ: row('a', 'A', 'b'), KeyW: ['c'] }).json.layers;
	same(Object.keys(three), ['main', 'shift', 'altgr']);
	assert.equal(tokenOf(three.altgr), 'b');
	assert.equal(three.altgr[1].split(' ')[2], '~');
	same(Object.keys(dofOf({ KeyQ: row(null, null, null, 'd') }).json.layers), [
		'main',
		'shift',
		'shift_altgr'
	]);

	// Levels of their own: a layer each, and the keys that hold them named.
	const own = F.toDof(neo({ KeyQ: ['a', 'A', 'x', null, 'z'], KeyW: ['b'] }));
	const layers = JSON.parse(own.text).layers;
	same(Object.keys(layers), ['main', 'shift', 'mod3', 'mod4']);
	assert.equal(tokenOf(layers.mod3), 'x');
	assert.equal(tokenOf(layers.mod4), 'z');
	same(own.unmapped, [lost('level_keys', 'Mod3'), lost('level_keys', 'Mod4')]);
	const both = F.toDof(neo({ KeyQ: ['a', 'A', 'x', 'X', null] }));
	same(both.unmapped, [lost('level_keys', 'Mod3, Shift+Mod3')]);
	same(Object.keys(JSON.parse(both.text).layers), ['main', 'shift', 'mod3', 'shift_mod3']);
	same(F.toDof(neo({ KeyQ: ['a', 'A', null, null, null] })).unmapped, []);
}

// =====================================
// ======= 3/ Letter blocks ============
// =====================================

const TOP = [
	'KeyQ',
	'KeyW',
	'KeyE',
	'KeyR',
	'KeyT',
	'KeyY',
	'KeyU',
	'KeyI',
	'KeyO',
	'KeyP',
	'BracketLeft',
	'BracketRight'
];
const HOME = [
	'KeyA',
	'KeyS',
	'KeyD',
	'KeyF',
	'KeyG',
	'KeyH',
	'KeyJ',
	'KeyK',
	'KeyL',
	'Semicolon',
	'Quote',
	'Backslash'
];
const BOTTOM = ['KeyZ', 'KeyX', 'KeyC', 'KeyV', 'KeyB', 'KeyN', 'KeyM', 'Comma', 'Period', 'Slash'];
const blockRows = (codes, chars) =>
	Object.fromEntries(Array.from(chars, (char, i) => [codes[i], row(char, char.toUpperCase())]));
const qwerty = () => ({
	...blockRows(TOP, 'qwertyuiop'),
	...blockRows(HOME, 'asdfghjkl;'),
	...blockRows(BOTTOM, 'zxcvbnm,./')
});

function losses() {
	const written = F.toGenkey({
		id: 'b',
		rows: {
			KeyQ: row({ dead: 'acute' }, 'x'),
			KeyW: row('ab', 'AB'),
			KeyE: row('a b'),
			KeyR: row(' '),
			KeyT: row('t', 'T', 'é'),
			KeyY: row('t', 'T', null, 'è'),
			KeyU: ['u'],
			KeyI: row(null, 'I'),
			KeyO: row('o', 'x'),
			KeyP: row('p', { dead: 'd' }),
			BracketLeft: row('A', 'A'),
			BracketRight: row('~', '~'),
			KeyA: row('*', '*'),
			Digit1: row('1', '!', '¹')
		}
	});
	same(written.unmapped, [
		lost('dead_key', 'acute'),
		lost('multi_character', 'ab'),
		lost('multi_character', 'a b'),
		lost('character', 'KeyR:  '),
		lost('character', 'KeyY: t'),
		lost('layer', 'Shift'),
		lost('layer', 'AltGr'),
		lost('layer', 'Shift+AltGr'),
		lost('character', 'A'),
		lost('character', '~'),
		lost('character', '*')
	]);
	assert.equal(written.text.split('\n')[1], '~ ~ ~ ~ t ~ u ~ o p');
	assert.equal(written.text.split('\n')[2], '~ ~ ~ ~ ~ ~ ~ ~ ~ ~');
	// Shift holding the upper case of the base is no loss.
	same(F.toGenkey({ id: 'q', rows: qwerty() }).unmapped, []);
	// A Shift level holding anything but the upper case is named.
	same(F.toCmini({ id: 's', rows: { KeyQ: row('o', 'x') } }).unmapped, [lost('layer', 'Shift')]);
	// Levels of one's own are named by their labels.
	same(F.toCmini(neo({ KeyQ: ['q', 'Q', null, 'x', 'y'] })).unmapped, [
		lost('layer', 'Shift+Mod3'),
		lost('layer', 'Mod4')
	]);
	// A Shift character on a key with no base character is a loss too.
	same(F.toCmini({ id: 'c', rows: { KeyQ: row({ dead: 'd' }, 'D') } }).unmapped, [
		lost('dead_key', 'd'),
		lost('layer', 'Shift')
	]);
}

function genkey() {
	const text = F.toGenkey({ id: 'q', name: 'My \t  QWERTY', rows: qwerty() }).text;
	assert.equal(
		text,
		[
			'My QWERTY',
			'q w e r t y u i o p',
			'a s d f g h j k l ;',
			'z x c v b n m , . /',
			'0 1 2 3 3 4 4 5 6 7',
			'0 1 2 3 3 4 4 5 6 7',
			'0 1 2 3 3 4 4 5 6 7',
			''
		].join('\n')
	);
	// Keys past the tenth stay while one types, and the angle moves the bottom fingers.
	const rows = {
		...qwerty(),
		BracketRight: row(']'),
		Quote: row("'")
	};
	const wide = F.toGenkey({ id: 'w', rows, fingering: 'angle' }).text.split('\n');
	same(wide, [
		'w',
		'q w e r t y u i o p ~ ]',
		"a s d f g h j k l ; '",
		'z x c v b n m , . /',
		'0 1 2 3 3 4 4 5 6 7 7 7',
		'0 1 2 3 3 4 4 5 6 7 7',
		'1 2 3 3 3 4 4 5 6 7',
		''
	]);
}

function cmini() {
	const out = F.toCmini({ id: 'c', rows: qwerty() });
	const finger = {
		standard: ['LP', 'LR', 'LM', 'LI', 'LI', 'RI', 'RI', 'RM', 'RR', 'RP'],
		angle: ['LR', 'LM', 'LI', 'LI', 'LI', 'RI', 'RI', 'RM', 'RR', 'RP']
	};
	const keysOf = (bottom) => {
		const keys = {};
		['qwertyuiop', 'asdfghjkl;', 'zxcvbnm,./'].forEach((chars, r) =>
			Array.from(chars).forEach((char, col) => {
				keys[char] = { row: r, col, finger: (r === 2 ? bottom : finger.standard)[col] };
			})
		);
		return keys;
	};
	const json = (name, board, bottom) =>
		`${JSON.stringify({ name, user: 0, board, keys: keysOf(bottom) }, null, 4)}\n`;
	assert.equal(out.text, json('c', 'stagger', finger.standard));
	assert.equal(
		F.toCmini({ id: 'c', name: 'Angled', rows: qwerty(), fingering: 'angle' }).text,
		json('Angled', 'angle', finger.angle)
	);
	// The 11th and 12th keys of a row are the right pinky's.
	const wide = JSON.parse(
		F.toCmini({ id: 'w', rows: { BracketLeft: row('['), BracketRight: row(']') } }).text
	).keys;
	same(wide, {
		'[': { row: 0, col: 10, finger: 'RP' },
		']': { row: 0, col: 11, finger: 'RP' }
	});
}

// ===================================
// ======= 4/ CommonJS hosts ==========
// ===================================

function commonJs() {
	// A host that gives the script a CommonJS module finds it exported there.
	const host = { exports: {} };
	const published = formats({ module: host });
	assert.equal(host.exports, published);
}

module.exports = async () => {
	commonJs();
	kalamine();
	dof();
	dofTokens();
	dofLayers();
	losses();
	genkey();
	cmini();
};
