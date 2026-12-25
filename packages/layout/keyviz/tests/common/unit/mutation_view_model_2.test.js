// packages/layout/keyviz/tests/common/unit/mutation_view_model_2.test.js

/**
 * The view model on hand-built layouts and boards, so that each rule shows on
 * its own: labels, which layer feeds a slot, remapped, hidden and filtered
 * keys, keycaps and merged legends, tap-hold pairs, latched modifiers, what a
 * key is called, and the refusal of a customization that would draw wrong.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildViewModel } from '../../../src/common/index.js';
import {
	text,
	dead,
	layout,
	board,
	A,
	PLAIN,
	AB,
	shown,
	one,
	legends,
	build,
	modifiers,
	refused,
	accepted
} from './mutation_view_model_helpers.js';

test('legends differing in kind, text or dead state are never merged', () => {
	const slots = (base, shift) => one({ base, shift }, {}).legends.map((entry) => entry.slot);
	assert.deepEqual(slots(text('^'), dead('s', '^')), ['base', 'shift']);
	assert.deepEqual(slots(text('1'), text('2')), ['base', 'shift']);
	assert.deepEqual(slots(dead('s', '^'), dead('t', '^')), ['base', 'shift']);
	assert.deepEqual(slots(dead('s', '^'), dead('s', '^')), ['single']);
	assert.deepEqual(slots(text('1'), undefined), ['base']);
	assert.deepEqual(slots(undefined, text('1')), ['shift']);
});

// ==============================
// ===== 7) Naming the keys =====
// ==============================

test('a key is named by each of its legends with its layer', () => {
	const key = one(
		{ base: dead('s', '^'), shift: text('1'), option: dead('t', '¨'), shift_option: text('%') },
		{}
	);
	assert.equal(key.name, 'dead key ^, Shift 1, AltGr dead key ¨, Shift AltGr %');
	const unnamed = buildViewModel(
		layout({ [A]: { m: text('1') } }, { combinations: { shift: 'm' } }),
		board({ id: A })
	).keys[0];
	assert.equal(unnamed.name, 'm 1', 'a layer with no word is said by its id');
	const merged = buildViewModel(
		layout({ [A]: { base: text('1'), m: text('1') } }, { combinations: { shift: 'm' } }),
		board({ id: A })
	).keys[0];
	assert.equal(merged.name, '1, m 1');
});

test('a key that types nothing or only symbols is named with a word', () => {
	assert.equal(one({}, {}).name, 'Key nothing');
	assert.equal(one({ base: text('$') }, {}).name, 'Key $');
	assert.equal(one({ base: text('7') }, {}).name, '7');
	assert.equal(one({ base: text('é') }, {}).name, 'é');
	const labels = { key: 'Touche', empty: 'vide' };
	assert.equal(one({}, { labels }).name, 'Touche vide');
});

test('a tap-hold pair draws and says hold then tap', () => {
	const key = one({ base: text('a') }, { keys: { [A]: { tap: 'enter', hold: 'control' } } });
	assert.deepEqual(key.legends, [
		{ slot: 'hold', kind: 'function', text: 'Ctrl', name: 'Control', legend: 'control' },
		{ slot: 'tap', kind: 'function', text: '↩︎', name: 'Enter', legend: 'enter' }
	]);
	assert.equal(key.name, 'hold Control, tap Enter');
	assert.ok(key.classes.includes('keyviz-tap-hold'));
	const held = one({ base: text('a') }, { keys: { [A]: { hold: 'shift' } } });
	assert.deepEqual(
		held.legends.map((entry) => entry.slot),
		['base', 'hold'],
		'a hold alone keeps the character the key types'
	);
	const tapped = one({ base: text('a') }, { keys: { [A]: { tap: 'enter' } } });
	assert.deepEqual(
		tapped.legends.map((entry) => entry.slot),
		['tap']
	);
	assert.ok(tapped.classes.includes('keyviz-tap-hold'));
});

test('a functional legend stands on a key that types nothing', () => {
	const geometry = board({ id: 'Tab', legend: 'tab' }, { id: A, legend: 'space' });
	const view = buildViewModel(PLAIN, geometry, { look: 'classic' });
	const tab = shown(view, 'Tab');
	assert.deepEqual(tab.legends, [
		{ slot: 'single', kind: 'function', text: '↹', name: 'Tab', legend: 'tab' }
	]);
	assert.equal(tab.name, 'Tab');
	assert.ok(tab.classes.includes('keyviz-function'));
	// A key that types characters keeps them, but stays named by its function.
	assert.deepEqual(legends(shown(view, A)), [
		['base', 'a'],
		['shift', 'A']
	]);
	assert.ok(shown(view, A).classes.includes('keyviz-function'));
	const own = one({ base: text('a') }, { keys: { [A]: { legend: 'meta' } }, look: 'classic' });
	assert.deepEqual(legends(own), [['single', 'Win']]);
	assert.ok(own.classes.includes('keyviz-function'));
	assert.ok(!one({ base: text('a') }, {}).classes.includes('keyviz-function'));
	for (const custom of [{ tap: 'enter' }, { hold: 'shift' }])
		assert.ok(one({}, { keys: { [A]: custom } }).classes.includes('keyviz-function'));
});

test('a modifier key latches its modifier and says whether it is held', () => {
	const geometry = modifiers(['ShiftLeft', 'shift'], ['CapsLock', 'caps_lock'], ['Tab', 'tab']);
	const view = buildViewModel(PLAIN, geometry, { layerState: { layer: 'shift', deadKey: null } });
	const [shift, caps, tab] = view.keys;
	assert.deepEqual([shift.modifier, shift.toggle, shift.active], ['shift', true, true]);
	assert.ok(shift.classes.includes('keyviz-pressed'));
	assert.deepEqual([caps.modifier, caps.toggle, caps.active], ['caps', true, false]);
	assert.ok(!caps.classes.includes('keyviz-pressed'));
	assert.deepEqual([tab.modifier, tab.toggle, tab.active], [null, undefined, undefined]);
	const still = buildViewModel(PLAIN, geometry);
	assert.deepEqual([still.keys[0].modifier, still.keys[0].toggle], ['shift', undefined]);
});

test('Control opens the Command layer only on a board with no Command key', () => {
	const windows = buildViewModel(PLAIN, modifiers(['ControlLeft', 'control']));
	assert.equal(windows.keys[0].modifier, 'command');
	const apple = buildViewModel(
		PLAIN,
		modifiers(['ControlLeft', 'control'], ['MetaLeft', 'command'])
	);
	assert.deepEqual(
		apple.keys.map((key) => key.modifier),
		[null, 'command']
	);
});

test('a held modifier of a tap-hold key is what it latches, a chord none', () => {
	const custom = (entry) => one({}, { keys: { [A]: entry } }, { legend: 'shift' }).modifier;
	assert.equal(custom({ tap: 'enter', hold: 'alt_graph' }), 'option');
	assert.equal(custom({ tap: 'shift' }), 'shift', 'the first legend drawn');
	assert.equal(custom({ tap: 'enter', hold: ['shift', 'command'] }), null);
	assert.equal(custom({ legend: 'layer' }), 'layer');
});

test('a key the page presses is a toggle, unless it latches or opens something', () => {
	const pressed = one({ base: text('a') }, { keys: { [A]: { pressed: true } } });
	assert.deepEqual([pressed.toggle, pressed.active], [true, true]);
	assert.ok(pressed.classes.includes('keyviz-pressed'));
	const released = one({ base: text('a') }, { keys: { [A]: { pressed: false } } });
	assert.deepEqual([released.toggle, released.active], [true, false]);
	assert.ok(!released.classes.includes('keyviz-pressed'));
	const untouched = one({ base: text('a') }, {});
	assert.equal(untouched.toggle, undefined);
	const deadKey = one({ base: dead('s', '^') }, { keys: { [A]: { pressed: true } } });
	assert.equal(deadKey.toggle, undefined);
	const modifier = one(
		{},
		{ layerState: { layer: 'all', deadKey: null }, keys: { [A]: { pressed: true } } },
		{ legend: 'shift' }
	);
	assert.equal(modifier.active, false, 'the layer state rules a modifier');
});

test('a figure, a badge, a tooltip, classes and a style reach the key, copied', () => {
	const custom = { classes: ['mine'], style: { '--a': '1' }, badge: '1', tooltip: 't' };
	const key = one({ base: text('a') }, { keys: { [A]: { ...custom, figure: true } } });
	assert.deepEqual(key.classes, ['mine']);
	assert.notEqual(key.style, custom.style);
	assert.deepEqual(key.style, custom.style);
	assert.equal(key.figure, true);
	assert.equal(key.badge, '1');
	assert.equal(key.tooltip, 't');
	const plain = one({ base: text('a') }, { keys: { [A]: { figure: false } } });
	assert.equal(plain.figure, undefined);
	assert.deepEqual(plain.classes, []);
	assert.deepEqual([plain.style, plain.badge, plain.tooltip], [null, null, null]);
	assert.deepEqual(plain.legends.length, 1);
	const blank = one({}, { keys: { [A]: { classes: ['mine'] } } });
	assert.deepEqual(custom.classes, ['mine'], 'the caller’s list is not appended to');
	assert.deepEqual(blank.classes, ['mine', 'keyviz-blank']);
});

test('the customize hook gets the view and what it was built from', () => {
	let seen;
	const options = {
		customize: (view, context) => {
			seen = context;
			return { ...view, name: 'Hooked' };
		}
	};
	assert.equal(build(options).name, 'Hooked');
	assert.equal(seen.model, PLAIN);
	assert.equal(seen.geometry, AB);
	assert.equal(seen.options, options);
});

test('a style holds CSS custom properties with values that stay in their declaration', () => {
	for (const style of [null, 'heat', 3, 0, ''])
		refused({ style }, /keyviz: keys\.KeyA\.style must be an object/);
	for (const name of ['color', 'x--a', '--A', '--1a', '--a b', '--a;', '--'])
		refused({ style: { [name]: '1' } }, /style names « .* », not a CSS custom property/);
	for (const name of ['--a', '--heat-2', '--a1']) accepted({ style: { [name]: '1' } });
	for (const char of [';', '{', '}', '<', '>', '"', '\\'])
		for (const value of [`${char}a`, `a${char}b`, `a${char}`])
			refused({ style: { '--a': value } }, /style gives --a the invalid value/);
	for (const value of [true, null, {}, Infinity, -Infinity, Number.NaN])
		refused({ style: { '--a': value } }, /invalid value/);
	for (const value of ['', 'red', '40%', 0, -1.5, 'var(--b)'])
		accepted({ style: { '--a': value } });
});

test('names, descriptions and tooltips are texts, captions one size, states booleans', () => {
	for (const field of ['name', 'description', 'tooltip'])
		for (const value of ['', 3, null])
			refused({ [field]: value }, new RegExp(`keys\\.KeyA\\.${field} must be a non-empty text`));
	accepted({ name: 'n', description: 'd', tooltip: 't', captionSize: 'word' });
	refused({ captionSize: 'big' }, /keys\.KeyA\.captionSize must be 'word'/);
	for (const field of ['pressed', 'figure'])
		for (const value of [1, 'true', null])
			refused({ [field]: value }, new RegExp(`keys\\.KeyA\\.${field} must be a boolean`));
});

test('a badge is one to three characters, counted as a reader sees them', () => {
	for (const badge of ['', 'abcd', 12, null])
		refused({ badge }, /keys\.KeyA\.badge must be a text of 1 to 3 characters/);
	for (const badge of ['a', 'abc', '🎹🎹🎹']) accepted({ badge });
});

test('an action says at least what it does, in non-empty known texts', () => {
	for (const action of [null, 'go', 1]) refused({ action }, /keys\.KeyA\.action must be an object/);
	refused(
		{ action: { words: 'w', colour: 'red' } },
		/action\.colour must be one of its non-empty texts/
	);
	refused({ action: { words: '' } }, /action\.words must be one of/);
	refused({ action: { words: 'w', sign: 3 } }, /action\.sign must be one of/);
	refused({ action: {} }, /keys\.KeyA\.action needs words or a name/);
	refused({ action: { sign: 's' } }, /needs words or a name/);
	refused({ action: { name: 'n' } }, /needs words or a sign/);
	accepted({ action: { words: 'w' } });
	accepted({ action: { sign: 's', name: 'n' } });
	accepted({ action: { sign: 's', words: 'w', name: 'n', corner: 'c', held: 'h' } });
});

test('a key dead only in an upper layer is no dead key to open', () => {
	const key = one({ shift: dead('grave', '`') }, {});
	assert.equal(key.deadState, null);
	assert.ok(key.classes.includes('keyviz-has-dead'));
});

test('a keycap shows the capital alone whatever order the slots are asked in', () => {
	const key = one(
		{ base: text('a'), shift: text('A') },
		{ keycap: true, slots: ['shift', 'base'] }
	);
	assert.deepEqual(legends(key), [['single', 'A']]);
});
