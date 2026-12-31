// tools/test/web-layout-editor-mutation/test-mutation-keyboard-map-words.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Words Behavior
 * DESCRIPTION:
 * How « My keyboard » (common/ui/keyboard_map/words.js) says a key, a keycap,
 * a layer, what an entry does, how it is asked and what a drawn key shows.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { STRINGS, modules } = require('../lib/mutation-keyboard-map-page.cjs');

const load = modules(
	{},
	{
		...STRINGS,
		'key_name.left_alt': 'Alt G',
		'layer_editor.key.ctrl': 'Ctrl'
	}
);
const words = load('KeyboardMapWords');
const model = load('KeyboardMapModel');
const keyNameLabel = load('keyNameLabel');
const actions = load('LAYER_EDITOR_DATA').actions;
const plain = (value) => JSON.parse(JSON.stringify(value));

const LAYOUT = {
	base: {
		KeyQ: 'a',
		KeyW: 'é',
		Minus: 'ß',
		Space: ' ',
		Quote: { dead: '^' },
		Slash: '/',
		KeyM: ' m ',
		Digit1: '&',
		KeyP: 'p'
	},
	shift: { KeyQ: 'B', KeyW: '2', Digit1: '1', KeyP: 'PH' }
};

const say = ({ os = 'windows', levels = LAYOUT, layers = {}, holders = {} } = {}) =>
	words.speaker({ os, levels, layers }, (layer) => holders[layer] || []);
const entriesOf = (rows) =>
	model.read({
		schema: model.SCHEMA,
		os: 'windows',
		labels: {
			backspace: 'Erase',
			copy: 'Copy',
			start: '\u2912 \u2191 Document start',
			back: '\u21a9'
		},
		rows: rows.map((row) => ({ on: true, ...row }))
	}).entries;
const entry = (row) => entriesOf([row])[0];

test('a text is the catalogue one, its names filled, a missing one the key', () => {
	assert.equal(words.t('nothing.here'), 'nothing.here');
	assert.equal(words.t('nothing.here', { x: 1 }), 'nothing.here');
	assert.equal(words.t('keyboard_map.key', { key: 'A' }), 'key A');
	const own = modules({}, { twice: '{a} and {a}', count: 3 })('KeyboardMapWords');
	assert.equal(own.t('twice', { a: 'x' }), 'x and x');
	assert.equal(own.t('count'), 'count');
	const none = modules({ _i18n_strings: undefined })('KeyboardMapWords');
	assert.equal(none.t('a.b'), 'a.b');
});

test('the word « Hold » is said without its break', () => {
	assert.equal(words.hold(), 'Ho\u00adld');
	assert.equal(words.whole('Ho\u00adl\u00add'), 'Hold');
});

test('the four levels of the layout have their names', () => {
	assert.deepEqual(plain(words.LEVEL_NAMES), {
		base: 'keyviz.layer.base',
		shift: 'keyviz.layer.shift',
		altgr: 'keyviz.layer.option',
		shift_altgr: 'keyviz.layer.shift_option'
	});
});

test('a keycap reads the capital Shift types, else the capital of the letter alone', () => {
	const { cap } = say();
	assert.equal(cap('KeyQ'), 'B', 'Shift types a capital there');
	assert.equal(cap('KeyW'), 'É', 'Shift types a digit: the letter capitalized');
	assert.equal(cap('KeyP'), 'P', 'Shift types two characters');
	assert.equal(cap('Minus'), 'ß', 'no capital of one letter');
	assert.equal(cap('Quote'), '^', 'a dead key reads its accent');
	assert.equal(cap('KeyM'), 'M', 'spaces around it are not read');
	assert.equal(cap('Space'), '');
	assert.equal(cap('F1'), '');
	assert.equal(say({ levels: {} }).cap('KeyQ'), '');
});

test('the dotted capital only when two keys would read I', () => {
	assert.equal(say({ levels: { base: { KeyI: 'i' } } }).cap('KeyI'), 'I');
	const turkish = say({ levels: { base: { KeyI: 'ı', Quote: 'i', KeyQ: 'a' } } });
	assert.equal(turkish.cap('Quote'), 'İ');
	assert.equal(turkish.cap('KeyI'), 'I');
	assert.equal(turkish.cap('KeyQ'), 'A', 'other letters keep theirs');
	const typed = entry({ family: 'chord', keys: ['char:i', 'char:z'], action: 'copy' });
	assert.equal(say({ levels: {} }).trigger(typed), 'I + Z', 'a layout the system does not tell');
});

test('a key is named by its character, else by its name on this system', () => {
	const windows = say();
	assert.equal(windows.keyName('KeyQ'), 'B');
	const named = {
		ShiftLeft: 'left_shift',
		ShiftRight: 'right_shift',
		ControlLeft: 'left_ctrl',
		ControlRight: 'right_ctrl',
		AltRight: 'alt_gr',
		CapsLock: 'caps_lock',
		Space: 'space',
		Enter: 'enter',
		IntlRo: 'ro',
		NonConvert: 'muhenkan'
	};
	for (const [code, id] of Object.entries(named))
		assert.equal(windows.keyName(code), keyNameLabel(id, 'windows'), code);
	assert.equal(windows.keyName('AltLeft'), 'Alt G', 'the catalogue name');
	assert.equal(windows.keyName('F1'), 'F1', 'a key without a name is its code');
	const meta = {
		windows: ['win', 'win'],
		macos: ['left_command', 'right_command'],
		linux: ['super', 'super']
	};
	for (const [os, [left, right]] of Object.entries(meta)) {
		assert.equal(say({ os }).keyName('MetaLeft'), keyNameLabel(left, os), os);
		assert.equal(say({ os }).keyName('MetaRight'), keyNameLabel(right, os), os);
	}
});

test('the short name is what the keycap prints', () => {
	assert.equal(say().shortName('KeyQ'), 'B');
	assert.equal(say({ os: 'macos' }).shortName('ShiftLeft'), 'layer_editor.key.shift');
	assert.equal(say({ os: 'macos' }).shortName('MetaLeft'), '\u2318');
	assert.equal(say({ levels: {} }).shortName('KeyQ'), 'KeyQ');
});

test('a modifier is named by its id or by its key', () => {
	const { modifierName } = say();
	assert.equal(modifierName('ctrl'), keyNameLabel('ctrl', 'windows'));
	assert.equal(modifierName('ShiftLeft'), keyNameLabel('left_shift', 'windows'));
});

test('a layer is a level, the name the user gave, the navigation one or its id', () => {
	const { layerName } = say({ layers: { fn: 'Functions' } });
	assert.equal(layerName('altgr'), 'keyviz.layer.option');
	assert.equal(layerName('fn'), 'Functions');
	assert.equal(layerName('nav'), 'keyviz.layer.layer');
	assert.equal(layerName('num'), 'num');
	assert.equal(say({ layers: { nav: 'Arrows' } }).layerName('nav'), 'Arrows');
});

test('an effect is the layer it opens, its label or its binding in words', () => {
	const { effect } = say();
	const row = { family: 'tap_hold', keys: ['caps_lock'] };
	assert.equal(effect(entry({ ...row, opens: 'nav', hold: true })), 'open keyviz.layer.layer');
	assert.equal(effect(entry({ ...row, action: 'copy' })), 'Copy');
	const bound = (binding) =>
		effect(entry({ family: 'layer', keys: ['KeyQ'], layer: 'nav', binding }));
	assert.equal(bound('keystroke:ctrl+KeyQ'), 'keys Ctrl+B');
	assert.equal(bound('repeat_count:3'), 'repeat 3');
	assert.equal(bound('nonsense'), 'invalid nonsense');
	assert.equal(bound('backspace'), 'sg_actions.backspace');
});

test('a sequence is one step after another, as many times as it takes', () => {
	const { trigger } = say();
	const steps = [
		{ modifiers: ['ctrl', 'shift'], key: 'KeyQ' },
		{ modifiers: [], key: 'char:é' },
		{ modifiers: ['shift'] }
	];
	const ctrl = keyNameLabel('ctrl', 'windows');
	const shift = keyNameLabel('shift', 'windows');
	const row = { family: 'sequence', steps, action: 'copy' };
	assert.equal(trigger(entry(row)), `${ctrl} + ${shift} + B, then É, then ${shift}`);
	const unnamed = entry({ ...row, steps: [{ key: 'char:z' }] });
	assert.equal(trigger(unnamed), 'Z', 'a character no key types alone is its capital');
	assert.equal(trigger(entry({ ...row, steps: [{}] })), 'shortcut_sequences.leader_unset');
	const taps = entry({
		family: 'taps',
		steps: [{ modifiers: ['shift'] }],
		taps: 2,
		action: 'copy'
	});
	assert.equal(trigger(taps), `${shift} x2`);
	const one = entry({ family: 'taps', steps: [{ modifiers: ['shift'] }], action: 'copy' });
	assert.equal(trigger(one), shift);
});

test('a setting kept to some programs says which', () => {
	const { scope } = say();
	const row = { family: 'key', keys: ['KeyQ'], action: 'copy', apps: ['a.exe', 'b.exe'] };
	assert.equal(
		scope(entry({ ...row, scope: 'only' })),
		'shortcut_sequences.editor.scope.only (a.exe, b.exe)'
	);
});

test('a written gesture is said as written', () => {
	const gesture = { family: 'gesture', keys: [], where: 'Three fingers up', action: 'copy' };
	assert.equal(say().trigger(entry(gesture)), 'Three fingers up');
});

test('keys pressed together, released, or as a script are joined', () => {
	const { trigger } = say();
	const pair = { keys: ['KeyQ', 'char:é'], action: 'copy' };
	assert.equal(trigger(entry({ ...pair, family: 'chord' })), 'B + É');
	assert.equal(trigger(entry({ ...pair, family: 'script' })), 'B + É');
	assert.equal(trigger(entry({ ...pair, family: 'release' })), 'B + É released');
	assert.equal(
		trigger(entry({ family: 'chord', keys: ['char:z', 'KeyQ'], action: 'copy' })),
		'Z + B'
	);
});

test('a key of a layer is asked with the key that holds it, when one does', () => {
	const bound = entry({ family: 'layer', keys: ['KeyW'], layer: 'nav', binding: 'copy' });
	assert.equal(say({ holders: { nav: ['AltLeft', 'KeyQ'] } }).trigger(bound), 'Alt G + É');
	assert.equal(say().trigger(bound), 'É');
});

test('a pair is one key then the other, its modifiers with the first, held or tapped', () => {
	const { trigger } = say();
	const ctrl = keyNameLabel('ctrl', 'windows');
	const row = { family: 'pair', keys: ['KeyQ', 'KeyW'], action: 'copy' };
	assert.equal(trigger(entry(row)), 'B, then É');
	assert.equal(trigger(entry({ ...row, modifiers: ['ctrl'], taps: 3 })), `${ctrl} + B, then É x3`);
	assert.equal(trigger(entry({ ...row, hold: true })), 'hold B, then É');
	assert.equal(
		trigger(entry({ family: 'tap_hold', keys: ['KeyQ'], action: 'copy', taps: 2, hold: true })),
		'hold B x2'
	);
});

test('a drawn key that opens a layer reads its short words and its whole name', () => {
	const { caption } = say({ layers: { fn: 'Functions' } });
	const row = { family: 'tap_hold', keys: ['KeyQ'], hold: true };
	assert.deepEqual(plain(caption(entry({ ...row, opens: 'nav' }))), {
		words: 'keyboard_map.nav_short',
		name: 'open keyviz.layer.layer'
	});
	assert.deepEqual(plain(caption(entry({ ...row, opens: 'fn' }))), {
		words: 'Functions',
		name: 'open Functions'
	});
});

test('an action of the layers shows its sign and short words, the label its whole name', () => {
	const { caption } = say();
	for (const row of [
		{ family: 'tap_hold', keys: ['KeyQ'], action: 'backspace' },
		{ family: 'layer', keys: ['KeyQ'], layer: 'nav', binding: 'backspace' }
	]) {
		const found = caption(entry(row));
		assert.equal(found.words, actions.backspace.short_key);
		assert.equal(found.name, actions.backspace.label_key);
	}
});

test('any other label shows its sign apart from its words', () => {
	const { caption } = say();
	const row = { family: 'tap_hold', keys: ['KeyQ'] };
	assert.deepEqual(plain(caption(entry({ ...row, action: 'start' }))), {
		sign: '\u2912\u2191',
		words: 'Document start',
		name: '\u2912 \u2191 Document start'
	});
	assert.deepEqual(plain(caption(entry({ ...row, action: 'back' }))), {
		sign: '\u21a9',
		words: '\u21a9',
		name: '\u21a9'
	});
});

test('a shortcut of a layer shows its keys', () => {
	const { caption } = say();
	const bound = entry({
		family: 'layer',
		keys: ['KeyW'],
		layer: 'nav',
		binding: 'keystroke:ctrl+KeyQ'
	});
	assert.deepEqual(plain(caption(bound)), {
		sign: '\u2328',
		words: 'Ctrl+B',
		name: 'keys Ctrl+B'
	});
});

test('a repeat count of a layer reads its short form as the sign', () => {
	const { caption } = say();
	const bound = entry({ family: 'layer', keys: ['KeyW'], layer: 'nav', binding: 'repeat_count:3' });
	assert.deepEqual(plain(caption(bound)), { sign: '\u00d73', words: 'repeat 3', name: 'repeat 3' });
});
