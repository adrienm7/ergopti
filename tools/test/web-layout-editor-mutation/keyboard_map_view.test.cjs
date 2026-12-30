// tools/test/web-layout-editor-mutation/keyboard_map_view.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map View Test
 * DESCRIPTION:
 * How « My keyboard » sorts what the keys do: the kind each setting is, how many
 * keys a kind counts, and what each view lists, the script shortcuts included.
 *
 * ROOT CAUSE ENCODED:
 * A key whose tap and hold are counted twice, or a script shortcut filed under
 * no view, gives a wrong count or a setting nobody finds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { modules } = require('../lib/mutation-keyboard-map-page.cjs');

const page = modules();
const Model = page('KeyboardMapModel');
const View = page('KeyboardMapView');
const plain = (value) => JSON.parse(JSON.stringify(value));

/** What reads the map of some rows. */
const readerOf = (...rows) =>
	View.reader(Model.read({ schema: 1, os: 'linux', labels: { copy: 'Copy' }, rows }), {
		off: false
	});
const row = (family, keys, more = {}) => ({ family, keys, action: 'copy', on: true, ...more });

test('a tap-hold is a replaced key, a second press, a layer or a repeat', () => {
	const press = (more) => row('tap_hold', ['caps_lock'], more);
	const kinds = (...rows) => plain(readerOf(...rows).kindsOf('CapsLock'));
	const opens = { action: undefined, opens: 'nav', hold: true };
	assert.deepEqual(kinds(press()), ['remap']);
	assert.deepEqual(kinds(press({ hold: true })), ['press']);
	assert.deepEqual(kinds(press(), press({ hold: true })), ['press']);
	assert.deepEqual(kinds(press(opens)), ['layer']);
	assert.deepEqual(kinds(press({ taps: 2 })), ['repeat'], 'two taps are a repeat');
});

test('a key pressed two ways counts once, a combination each time', () => {
	const reader = readerOf(
		row('key', ['KeyA']),
		row('key', ['KeyA'], { taps: 2 }),
		row('tap_hold', ['caps_lock']),
		row('tap_hold', ['caps_lock'], { hold: true }),
		row('tap_hold', ['left_alt'], { taps: 2 }),
		row('tap_hold', ['left_alt'], { taps: 3 }),
		row('pair', ['CapsLock', 'KeyH']),
		row('pair', ['CapsLock', 'KeyH'], { hold: true })
	);
	assert.deepEqual(
		['remap', 'press', 'repeat', 'combination'].map((kind) => reader.countOf(kind)),
		[1, 1, 1, 2]
	);
});

test('a script shortcut is listed under the key it holds', () => {
	const reader = readerOf(
		row('shortcut', ['KeyC'], { modifiers: ['ctrl'] }),
		row('script', ['CapsLock', 'KeyC']),
		row('script', ['CapsLock', 'KeyV'])
	);
	assert.deepEqual(plain(reader.modifierSets()), ['CapsLock', 'ctrl'], 'the most used first');
	const [, script] = reader.entries;
	assert.equal(View.modifiersOf(script), 'CapsLock');
	assert.equal(View.viewOf(script), 'shortcuts');
	const listed = (modifiers) => reader.listed({ view: 'shortcuts', modifiers }).map(({ id }) => id);
	assert.deepEqual(plain(listed('CapsLock')), ['entry-2', 'entry-3']);
	assert.deepEqual(plain(listed('ctrl')), ['entry-1']);
});

test('a layer lists its own keys alone', () => {
	const key = (layer, code) => ({ family: 'layer', layer, keys: [code], binding: 'x', on: true });
	const reader = readerOf(key('nav', 'KeyH'), key('symbols', 'KeyJ'));
	const listed = reader.listed({ view: 'layers', layer: 'symbols' });
	assert.deepEqual(plain(listed.map(({ codes }) => codes)), [['KeyJ']]);
});

test('a character no key types alone is on no key', () => {
	const reader = readerOf(row('pair', ['CapsLock', 'char:§']));
	assert.equal(reader.of('CapsLock').length, 1);
	assert.equal(reader.of(null).length, 0);
	assert.deepEqual([...reader.numbersByKey().keys()], ['CapsLock']);
});
