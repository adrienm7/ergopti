// tools/test/ui-pages/pages/keyboards-editor-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboards Editor Keys Behaviour
 * DESCRIPTION:
 * How the editor names a key and a shortcut, reads a key pressed or a HID
 * number typed, and finds what a keyboard sets.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { test } = require('node:test');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const context = vm.createContext(withMutant({}));
vm.runInContext(fs.readFileSync(shared('ui', 'keyboards_editor', 'keys.js'), 'utf8'), context);
const Keys = vm.runInContext('KeyboardsEditorKeys', context);
const plain = (value) => JSON.parse(JSON.stringify(value));

/** A key event: its code and the modifiers its flags say. */
const press = (code, flags = {}, extra = {}) => ({
	type: 'keydown',
	code,
	repeat: false,
	getModifierState: (name) => name === 'AltGraph' && Boolean(flags.altGraph),
	...flags,
	...extra
});

test('the four modifiers are spelled in the order of the file, by each system', () => {
	assert.deepEqual(plain(Keys.MODIFIERS), [
		{ id: 'ctrl', flag: 'ctrlKey' },
		{ id: 'alt', flag: 'altKey' },
		{ id: 'shift', flag: 'shiftKey' },
		{ id: 'super', flag: 'metaKey' }
	]);
	assert.deepEqual(plain(Keys.NAMES), {
		linux: { ctrl: 'ctrl', alt: 'alt', shift: 'shift', super: 'super' },
		windows: { ctrl: 'ctrl', alt: 'alt', shift: 'shift', super: 'win' },
		macos: { ctrl: 'ctrl', alt: 'option', shift: 'shift', super: 'cmd' }
	});
	assert.ok(Object.isFrozen(Keys.MODIFIERS) && Object.isFrozen(Keys.MODIFIERS[0]));
	assert.ok(Object.isFrozen(Keys.NAMES) && Object.isFrozen(Keys.NAMES.macos));
	assert.equal(Keys.nameOf('KeyA', ['super', 'shift', 'ctrl', 'alt']), 'ctrl_alt_shift_super_KeyA');
	assert.equal(Keys.nameOf('KeyA', []), 'KeyA');
});

test('a name is taken apart into its key and its modifiers', () => {
	for (const [name, code, held] of [
		['KeyA', 'KeyA', []],
		['ctrl_shift_KeyA', 'KeyA', ['ctrl', 'shift']],
		['usage_000c_0184', 'usage_000c_0184', []],
		['ctrl_usage_0007_00f0', 'usage_0007_00f0', ['ctrl']]
	])
		assert.deepEqual(plain(Keys.parse(name)), { code, held }, name);
});

test('a key with no code is shown by its HID number', () => {
	assert.equal(Keys.numberOf('usage_000c_0184'), '0C:0184');
	assert.equal(Keys.numberOf('usage_0007_00f0'), '07:00F0');
	assert.equal(Keys.numberOf('KeyA'), null);
	assert.equal(Keys.numberOf('usage_000c_01840'), null, 'five digits are no usage');
});

test('a HID number typed names a key of the keyboard or consumer page only', () => {
	for (const text of [
		'0C:0184',
		' 0c 0184 ',
		'0x0C 0x0184',
		'c0184',
		'0x0c0184',
		'000c/0184',
		'c:184',
		'0C : 0184'
	])
		assert.equal(Keys.fromNumber(text), 'usage_000c_0184', text);
	assert.equal(Keys.fromNumber('7:4'), 'usage_0007_0004');
	for (const text of [
		'',
		'x',
		'01:0184',
		'0C:0000',
		'0184',
		'z0C:0184',
		'0C:0184z',
		'zc0184',
		'c0184z'
	])
		assert.equal(Keys.fromNumber(text), null, text);
});

test('a modifier key is told from the others', () => {
	for (const code of ['ShiftLeft', 'ControlRight', 'AltLeft', 'MetaRight'])
		assert.equal(Keys.isModifier(code), true, code);
	for (const code of ['KeyA', 'Shift', 'xShiftLeft', 'AltLeftx'])
		assert.equal(Keys.isModifier(code), false, code);
});

test('a character key has a bare keycap where the layout could not be read', () => {
	for (const code of [
		'KeyA',
		'Digit4',
		'IntlBackslash',
		'BracketLeft',
		'Backquote',
		'Backslash',
		'Minus',
		'Equal',
		'Semicolon',
		'Quote',
		'Comma',
		'Period',
		'Slash'
	]) {
		assert.equal(Keys.typesCharacter(code), true, code);
		assert.equal(Keys.capOf(code, code), '\u00A0', code);
	}
	for (const code of ['Enter', 'xKeyA', 'KeyAx', 'Digit44', 'Key', 'Intl', 'Bracket'])
		assert.equal(Keys.typesCharacter(code), false, code);
	assert.equal(Keys.capOf('KeyA', 'Q'), 'Q', 'the layout names it');
	assert.equal(Keys.capOf('Enter', 'Enter'), 'Enter', 'a key that types nothing keeps its name');
});

test('a key struck with modifiers names a shortcut', () => {
	assert.deepEqual(plain(Keys.read(press('KeyA'), null)), { name: 'KeyA', lone: null });
	assert.deepEqual(
		plain(Keys.read(press('KeyA', { metaKey: true, ctrlKey: true, altKey: false }), 'ControlLeft')),
		{ name: 'ctrl_super_KeyA', lone: null }
	);
	assert.equal(
		Keys.read(press('KeyA', { altGraph: true, ctrlKey: true, altKey: true }), null).name,
		'KeyA',
		'AltGr makes no shortcut'
	);
});

test('a modifier names itself once it comes back up with nothing struck', () => {
	const down = Keys.read(press('ShiftLeft', { shiftKey: true }), null);
	assert.deepEqual(plain(down), { name: null, lone: 'ShiftLeft' });
	const second = Keys.read(press('ControlLeft', { ctrlKey: true }), 'ShiftLeft');
	assert.deepEqual(plain(second), { name: null, lone: 'ShiftLeft' }, 'the first one stays');
	const up = (code, lone) => plain(Keys.read(press(code, {}, { type: 'keyup' }), lone));
	assert.deepEqual(up('ShiftLeft', 'ShiftLeft'), { name: 'ShiftLeft', lone: null });
	assert.deepEqual(up('KeyA', 'ShiftLeft'), { name: null, lone: null });
});

test('a repeat and an event without a code name nothing and change nothing', () => {
	for (const event of [
		press('KeyA', {}, { repeat: true }),
		press(''),
		press(undefined),
		press('keyA'),
		press('Key A'),
		press(' KeyA')
	])
		assert.deepEqual(plain(Keys.read(event, 'AltLeft')), { name: null, lone: 'AltLeft' });
});

const KEYBOARD = {
	keys: [{ code: 'KeyA', tap: 'copy', label: 'Copy', native: false }],
	chords: [{ name: 'ctrl_KeyA', action: 'paste', label: 'Paste' }]
};

test('the setting of a key or a shortcut is found, with every setting listed', () => {
	const key = { code: 'KeyA', tap: 'copy', label: 'Copy', native: false, name: 'KeyA' };
	const chord = { name: 'ctrl_KeyA', tap: 'paste', label: 'Paste', native: false };
	assert.deepEqual(plain(Keys.settingOf(KEYBOARD, 'KeyA')), key);
	assert.deepEqual(plain(Keys.settingOf(KEYBOARD, 'ctrl_KeyA')), chord);
	assert.equal(Keys.settingOf(KEYBOARD, 'KeyB'), null);
	assert.equal(Keys.settingOf(KEYBOARD, 'alt_KeyA'), null);
	assert.deepEqual(plain(Keys.settings(KEYBOARD)), [key, chord]);
});
