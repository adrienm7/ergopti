// tools/test/web-layout-editor-mutation/test-mutation-layout-try-typing.cjs

/**
 * ==============================================================================
 * MODULE: Layout Trial Typing
 * DESCRIPTION:
 * What the « Essayer » page does with each key of its text area: what it
 * types, which keys it leaves to the browser, and the level and dead key it
 * shows meanwhile.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadTryPage } = require('../ui-pages/support/mutation-layout-try-page.cjs');

const level = (name) => `Ergopti | layout_try.level.${name}`;
const SHIFT = { shiftKey: true };
const pressedKeys = (page) => Object.keys(page.board().options.keys);

test('a key of the layout types its character instead of the system’s', () => {
	const page = loadTryPage();
	assert.equal(page.down('KeyQ'), true);
	page.down('KeyE', SHIFT);
	page.down('KeyD', { altKey: true });
	assert.equal(page.field().value, 'èO€');
	page.field().selectionStart = 0;
	page.field().selectionEnd = 2;
	page.down('KeyE');
	assert.equal(page.field().value, 'o€');
	assert.equal(page.field().selectionStart, 1);
});

test('AltGr of the system, Alt and Caps Lock reach their levels', () => {
	const page = loadTryPage();
	page.down('KeyQ', { altGraph: true });
	page.down('KeyE', { altKey: true, ctrlKey: true, ...SHIFT });
	page.down('KeyQ', { capsLock: true });
	assert.equal(page.field().value, '“ŒÈ');
});

test('a key the layout does not hold is the browser’s', () => {
	const page = loadTryPage();
	const before = page.drawings.length;
	assert.equal(page.down('Enter'), false);
	assert.equal(page.down('Backspace'), false);
	assert.equal(page.field().value, '');
	assert.equal(page.drawings.length, before);
});

test('a key pressed while an input method composes is left alone', () => {
	const page = loadTryPage();
	assert.equal(page.down('KeyQ', { isComposing: true }), false);
	assert.equal(page.down('AltRight', { isComposing: true }), false);
	assert.equal(page.field().value, '');
	page.down('KeyQ');
	assert.equal(page.field().value, 'è');
});

test('Tab leaves the field, Ctrl and Cmd chords stay the browser’s', () => {
	const page = loadTryPage();
	for (const [code, fields] of [
		['Tab', {}],
		['Tab', SHIFT],
		['Tab', { ctrlKey: true }],
		['KeyQ', { ctrlKey: true }],
		['KeyQ', { metaKey: true }]
	]) {
		assert.equal(page.down(code, fields), false, `${code} ${JSON.stringify(fields)}`);
		assert.equal(page.field().value, '');
	}
	// Tab held with AltGr types the layout's own character.
	assert.equal(page.down('Tab', { altKey: true }), true);
	assert.equal(page.down('Tab', { altKey: true, ctrlKey: true }), true);
	assert.equal(page.field().value, 'VV');
});

test('a dead key waits, is said, then takes the next letter', () => {
	const page = loadTryPage();
	assert.equal(page.down('Backslash'), true);
	assert.equal(page.field().value, '');
	assert.equal(page.status(), 'dead ^');
	page.down('KeyD');
	assert.equal(page.field().value, 'ê');
	assert.equal(page.status(), '');
});

test('a dead key waiting erases nothing of the selection', () => {
	const page = loadTryPage();
	page.down('KeyQ');
	page.field().selectionStart = 0;
	page.down('Backslash');
	assert.equal(page.field().value, 'è');
});

test('a dead key without a character of its own is shown on a circle', () => {
	const page = loadTryPage();
	page.down('BracketRight');
	assert.equal(page.status(), 'dead ◌');
});

test('Backspace forgets a waiting dead key, other keys of the browser do not', () => {
	const page = loadTryPage();
	page.down('Backslash');
	assert.equal(page.down('Enter'), false);
	assert.equal(page.status(), 'dead ^');
	assert.equal(page.down('Backspace'), true);
	assert.equal(page.status(), '');
	page.down('KeyD');
	assert.equal(page.field().value, 'e');
});

test('the keyboard shows the level held and marks the last key typed', () => {
	const page = loadTryPage();
	assert.equal(page.title(), level('base'));
	assert.equal(page.board().options.name, 'Ergopti');
	assert.equal(page.board().options.single, 'base');
	assert.equal(page.board().geometry.id, 'iso');
	assert.equal(page.drawings.at(-1).container, page.el('lt-board'));
	assert.deepEqual(pressedKeys(page), []);
	page.down('KeyQ', SHIFT);
	assert.equal(page.title(), level('shift'));
	assert.equal(page.board().options.single, 'shift');
	assert.equal(page.board().options.keys.KeyQ.classes.join(), 'lt-pressed');
	page.down('KeyE', { altGraph: true });
	assert.equal(page.board().options.single, 'option');
	assert.deepEqual(pressedKeys(page), ['KeyE']);
	// A key the drawn board does not have is typed but not marked.
	page.down('Numpad1');
	assert.deepEqual(pressedKeys(page), []);
});

test('the model of a layout is built once', () => {
	const page = loadTryPage();
	const { model } = page.board();
	page.down('KeyQ');
	assert.equal(page.board().model, model);
	assert.equal(model.name, 'Ergopti');
});

test('every modifier key changes the level shown, none of them types', () => {
	for (const code of [
		'ShiftLeft',
		'ShiftRight',
		'ControlLeft',
		'ControlRight',
		'AltLeft',
		'AltRight',
		'MetaLeft',
		'MetaRight',
		'CapsLock'
	]) {
		const page = loadTryPage();
		const prevented = page.down(code, SHIFT);
		// Alt would otherwise open the browser's menu.
		assert.equal(prevented, code === 'AltLeft' || code === 'AltRight', code);
		assert.equal(
			page.title(),
			level(code === 'AltRight' ? 'shift_altgr' : 'shift'),
			`${code} shows its level`
		);
		page.up(code);
		assert.equal(page.title(), level('base'), `${code} released`);
		assert.equal(page.field().value, '');
	}
});

test('Right Alt is AltGr while it is held, on a layout without AltGr too', () => {
	const page = loadTryPage();
	page.down('AltRight');
	assert.equal(page.title(), level('altgr'));
	page.down('KeyQ');
	assert.equal(page.field().value, '“');
	page.up('KeyQ');
	page.up('AltRight');
	page.down('KeyQ');
	assert.equal(page.field().value, '“è');
});

test('the keyboard is redrawn only when the level held changes', () => {
	const page = loadTryPage();
	const before = page.drawings.length;
	page.down('ControlLeft');
	page.up('ControlLeft');
	assert.equal(page.drawings.length, before);
	page.down('ShiftLeft', SHIFT);
	page.down('ShiftLeft', SHIFT);
	assert.equal(page.drawings.length, before + 1);
	// Releasing another key says nothing about the modifiers.
	page.up('KeyQ');
	assert.equal(page.drawings.length, before + 1);
});

test('leaving the field releases every modifier', () => {
	const page = loadTryPage();
	page.down('AltRight', SHIFT);
	assert.equal(page.title(), level('shift_altgr'));
	page.field().dispatch('blur');
	assert.equal(page.title(), level('base'));
	page.down('KeyQ');
	assert.equal(page.field().value, 'è');
	// The release is remembered: the same modifiers held again redraw.
	page.field().dispatch('blur');
	const before = page.drawings.length;
	page.down('ShiftLeft', SHIFT);
	assert.equal(page.drawings.length, before + 1);
});

test('Clear empties the field, forgets the dead key and returns to the field', () => {
	const page = loadTryPage();
	page.down('KeyQ');
	page.down('Backslash');
	page.el('lt-clear').click();
	assert.equal(page.field().value, '');
	assert.equal(page.status(), '');
	assert.equal(page.document.activeElement, page.field());
});
