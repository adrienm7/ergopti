// tools/test/mutation/tools/build/phone_system_layouts.test.js

/**
 * ==============================================================================
 * MODULE: Layouts Given To Android Tests
 * DESCRIPTION:
 * Runs make-system-layouts.cjs ({ergoptia.android}/tools) on small layouts: the key
 * code of each place, the sign of each level, and the list Android reads.
 *
 * ROOT CAUSE ENCODED:
 * Android refuses a whole map for one wrong word and says it in a log nobody reads: the
 * user picks the layout and keeps writing with the one before. A key with the code of
 * another makes a shortcut close what it should have copied.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const [ANDROID, SHARED] = ['ergoptia.android', 'ergoptia.shared'];
const SCRIPT = toolOf('android', 'make-system-layouts.cjs');
const { exports: Layouts } = load(SCRIPT, { fakes: { fs } });

/** One layout as Android reads it: the code of each place, then the lines of each key by its code. */
function mapped(rows, more = {}) {
	const text = Layouts.keyCharacterMap({ id: 'one', rows, ...more }, (place) => place);
	const codes = [...text.matchAll(/^map key (\S+) (.*)$/gm)].map(([, place, code]) => [
		place,
		code
	]);
	const keys = [...text.matchAll(/^key (.*) \{\n([^]*?)\n\}$/gm)].map(([, code, lines]) => [
		code,
		lines.split('\n').map((line) => line.trim())
	]);
	return { text, codes: Object.fromEntries(codes), keys: Object.fromEntries(keys) };
}

test('a key takes the code of the sign it writes, whatever its place', () => {
	const signs = {
		...{ '`': 'GRAVE', '-': 'MINUS', '=': 'EQUALS', '[': 'LEFT_BRACKET', ']': 'RIGHT_BRACKET' },
		...{ '\\': 'BACKSLASH', ';': 'SEMICOLON', "'": 'APOSTROPHE', ',': 'COMMA', '.': 'PERIOD' },
		...{ '/': 'SLASH', '+': 'PLUS', '@': 'AT', '#': 'POUND', '*': 'STAR', a: 'A', 7: '7' }
	};
	for (const [sign, code] of Object.entries(signs))
		assert.deepEqual(mapped({ KeyQ: [sign] }).codes, { KeyQ: code });
});

test('a key without such a sign takes the code of its place', () => {
	const places = {
		...{ Backquote: 'GRAVE', Minus: 'MINUS', Equal: 'EQUALS', BracketLeft: 'LEFT_BRACKET' },
		...{ BracketRight: 'RIGHT_BRACKET', Backslash: 'BACKSLASH', Semicolon: 'SEMICOLON' },
		...{ Quote: 'APOSTROPHE', IntlBackslash: 'PLUS', Comma: 'COMMA', Period: 'PERIOD' },
		...{ Slash: 'SLASH', Space: 'SPACE', KeyQ: 'Q', Digit4: '4' }
	};
	const rows = Object.fromEntries(Object.keys(places).map((place) => [place, ['é']]));
	assert.deepEqual(mapped(rows).codes, places);
	assert.deepEqual(mapped({ KeyQ: ['é'], Enter: ['a'] }).codes, { KeyQ: 'Q' }, 'no other key');
});

test('a digit behind Shift gives its code, after the signs and before the places', () => {
	const { codes } = mapped({ Digit1: ['&', '7'], Digit7: ['è', '1'], Digit8: ['_', '9'] });
	assert.deepEqual(codes, { Digit1: '7', Digit7: '1', Digit8: '9' });
	assert.deepEqual(mapped({ Digit1: ['é', '?'] }).codes, { Digit1: '1' }, 'no other sign does');
});

test('two keys that write the same letter keep two codes', () => {
	assert.deepEqual(mapped({ KeyA: ['b'], KeyB: ['b'] }).codes, { KeyA: 'B', KeyB: 'GRAVE' });
	const signs = [
		...['Backquote', 'Minus', 'Equal', 'BracketLeft', 'BracketRight', 'Backslash', 'Semicolon'],
		...['Quote', 'IntlBackslash', 'Comma', 'Period', 'Slash', 'Space']
	];
	const rows = Object.fromEntries(signs.map((place) => [place, ['é']]));
	// The codes of signs are all taken: a letter is left.
	const { codes } = mapped({ KeyA: ['b'], KeyB: ['b'], ...rows });
	assert.deepEqual([codes.KeyA, codes.KeyB], ['B', 'A']);
});

test('each level is said by its name, and the lock of capitals follows Shift on letters', () => {
	const { keys, text } = mapped({ KeyA: ['a', 'A', 'æ', 'Æ'], KeyB: ['b', 'B', null, '1'] });
	assert.deepEqual(keys.A, [
		...["label: 'A'", "base: 'a'", "shift, capslock: 'A'", "ralt: '\\u00e6'"],
		"shift+ralt, capslock+ralt: '\\u00c6'"
	]);
	assert.deepEqual(keys.B, [
		...["label: 'B'", "base: 'b'", "shift, capslock: 'B'", 'ralt: none', "shift+ralt: '1'"]
	]);
	assert.ok(
		text.startsWith('# Generated from one by make-system-layouts.cjs\ntype OVERLAY\n\nmap')
	);
	// A letter over a sign is no capital of it.
	assert.equal(mapped({ KeyC: [';', 'C'] }).keys.SEMICOLON[2], "shift: 'C'");
});

test('a label is the capital of the key, or its letter when the capital is two', () => {
	const label = (levels) => Object.values(mapped({ KeyA: levels }).keys)[0][0];
	assert.equal(label(['à', '1']), "label: '\\u00c0'");
	assert.equal(label(['ß', 'ẞ']), "label: '\\u00df'");
	assert.equal(label([null, 'x']), "label: 'X'");
});

test('a sign the file itself uses is written by its number', () => {
	const base = (sign) => Object.values(mapped({ KeyA: [sign] }).keys)[0][1];
	assert.equal(base("'"), "base: '\\u0027'");
	assert.equal(base('\\'), "base: '\\u005c'");
	assert.equal(base('"'), "base: '\"'");
});

test('a sign with its space keeps the sign, and a space alone stays', () => {
	const base = (sign) => Object.values(mapped({ Space: [sign] }).keys)[0][1];
	for (const sign of [';', '\u202f;', '\u00a0;', ' ;', '; ']) assert.equal(base(sign), "base: ';'");
	assert.equal(base(' '), "base: ' '");
	assert.equal(base(' \u00a0'), "base: ' '");
	assert.equal(base('\u00a0'), "base: '\\u00a0'");
	assert.equal(base('ab'), 'base: none');
});

test('a dead key is the mark most of its letters get', () => {
	const [grave, acute] = ['\\u0300', '\\u0301'];
	const base = (table) =>
		Object.values(mapped({ KeyA: [{ dead: 'x' }] }, { dead: { x: table } }).keys)[0][1];
	assert.equal(base({ a: 'à', e: 'é', i: 'í' }), `base: '${acute}'`, 'the most, not the first');
	assert.equal(
		base({ a: 'à', e: 'è', i: 'ì', o: 'ó', u: 'ú' }),
		`base: '${grave}'`,
		'three of five'
	);
	assert.equal(base({ a: 'à', e: 'è', o: 'ó', u: 'ú' }), 'base: none', 'half is not most');
	assert.equal(base({ a: 'ab', e: 'é' }), `base: '${acute}'`, 'two letters are no accent');
	// A letter of the Todhri script takes two units, and its mark still ends it.
	assert.equal(base({ '\u{105d2}': '\u{105c9}' }), "base: '\\u0307'");
	// Neither the accent of another letter nor one of two accents is what this key adds.
	for (const letter of ['α', 'é', 'ấ']) assert.equal(base({ a: letter }), 'base: none', letter);
});

test('a layout that lacks one letter of its language is refused', () => {
	const row = ([...signs]) => signs.map((sign, i) => [`Key${i}`, [sign]]);
	const all = row('éèêëàâçùûîïô');
	assert.doesNotThrow(() => mapped(Object.fromEntries(all), { language: 'fr' }));
	assert.throws(() => mapped(Object.fromEntries(all.slice(0, -1)), { language: 'fr' }), {
		message: 'one cannot write ô as a layout of Android'
	});
	const dead = { KeyO: ['o'], KeyX: [{ dead: 'circ' }] };
	assert.doesNotThrow(() =>
		mapped(
			{ ...Object.fromEntries(all.slice(0, -1)), ...dead },
			{ language: 'fr', dead: { circ: { o: 'ô' } } }
		)
	);
});

test('Android gets one map for each layout of the list, and their names', (t) => {
	const box = sandbox(t);
	const rows = { KeyA: ['a'] };
	box.plant(`${ANDROID}/data/system-layouts.json`, { layouts: ['two', 'one'] });
	box.plant(`${SHARED}/layouts/data/keycodes/physical_keys.json`, {
		keys: { KeyA: { evdev: 30 } }
	});
	const layouts = [
		{ id: 'one', name: 'One', language: 'de', rows },
		{ id: 'other', name: 'Other', language: 'de', rows },
		{ id: 'two', name: 'T & <"o">', language: 'es', rows }
	];
	box.plant(
		`${SHARED}/ui/layout_analysis/_generated/analysis_data.js`,
		`const LAYOUT_ANALYSIS_DATA = ${JSON.stringify({ layouts })};`
	);
	const { exports } = load(SCRIPT, { fakes: { fs, '#paths': box.paths } });
	const made = exports.files();
	const list = 'xml/keyboard_layouts.xml';
	assert.deepEqual([...made.keys()], ['raw/layout_two.kcm', 'raw/layout_one.kcm', list]);
	assert.match(made.get('raw/layout_two.kcm'), /^# Generated from two [^]*\nmap key 30 A\n/);
	const line = (id, name, language) =>
		`\t<keyboard-layout android:name="${id}" android:label="${name}" android:keyboardLayout="@raw/layout_${id}" android:keyboardLocale="${language}" android:keyboardLayoutType="extended"/>\n`;
	assert.equal(
		made.get(list),
		`<keyboard-layouts xmlns:android="http://schemas.android.com/apk/res/android">\n${line('two', 'T &#38; &#60;&#34;o&#34;>', 'es')}${line('one', 'One', 'de')}</keyboard-layouts>\n`
	);
	assert.throws(() => exports.files(layouts.slice(0, 1)), {
		message: 'system-layouts.json: no layout two'
	});
});
