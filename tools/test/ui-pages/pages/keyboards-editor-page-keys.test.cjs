// tools/test/ui-pages/pages/keyboards-editor-page-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboards Editor Page, Listening to a Key
 * DESCRIPTION:
 * How the page listens for a key: what it says, what ends it, and which key a
 * press or a lone modifier chooses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadPage, openPage } = require('../support/mutation-keyboards-editor-page.cjs');

const SET = {
	id: 'built_in',
	name: '',
	keys: [
		{
			code: 'KeyA',
			tap: 'copy',
			label: 'Copy',
			native: false,
			hold: { kind: 'layer', id: 'nav:one' }
		}
	],
	chords: [{ name: 'ctrl_KeyS', action: 'paste', label: 'Paste' }]
};
const USB = { id: 'usb1', name: 'Desk', connected: true, keys: [], chords: [] };

const messages = (page) => page.take();
const from = (action, rest) => ({ session: 's1', action, ...rest });

test('listening is said, heard by the host and left by Escape or a blur', () => {
	const page = openPage();
	const shown = () => [
		page.byId('press').getAttribute('aria-pressed'),
		page.byId('press').textContent
	];
	page.click('press');
	assert.deepEqual(shown(), ['true', 'shortcut_sequences.editor.recording']);
	assert.deepEqual(messages(page), [from('listen', { on: true })]);
	const tab = page.fire('press', 'keydown', { key: 'Tab' });
	assert.equal(tab.defaultPrevented, false);
	const escape = page.fire('press', 'keydown', { key: 'Escape' });
	assert.equal(escape.defaultPrevented && escape.stopped, true);
	assert.deepEqual(shown(), ['false', 'keyboards_editor.press']);
	assert.deepEqual(messages(page), [from('listen', { on: false })]);
	page.fire('press', 'blur');
	assert.deepEqual(messages(page), [], 'nothing was listening');
	page.click('press');
	page.fire('press', 'blur');
	assert.deepEqual(messages(page), [from('listen', { on: true }), from('listen', { on: false })]);
	page.click('press');
	page.click('press');
	assert.deepEqual(shown(), ['false', 'keyboards_editor.press']);
});

const keyEvent = (code, extra = {}) => ({
	key: code,
	code,
	type: 'keydown',
	repeat: false,
	getModifierState: () => false,
	...extra
});

test('a key pressed while listening is chosen, a lone modifier once released', () => {
	const page = openPage();
	const idle = page.fire('press', 'keydown', keyEvent('KeyS'));
	assert.equal(idle.defaultPrevented, false);
	page.click('press');
	page.fire('press', 'keydown', keyEvent('ShiftLeft'));
	assert.equal(page.byId('chosen').hidden, true);
	const up = keyEvent('ShiftLeft', { type: 'keyup' });
	page.fire('press', 'keyup', up);
	assert.equal(page.byId('chosen').hidden, false);
	assert.equal(page.byId('press').getAttribute('aria-pressed'), 'false');
	page.click('press');
	page.fire('press', 'keydown', keyEvent('KeyS', { ctrlKey: true }));
	assert.equal(page.byId('chosen-title').textContent.endsWith(' + S'), true);
});

test('a key the host heard is chosen only while listening', () => {
	const page = openPage();
	page.receive({ heard: 'KeyS' });
	assert.equal(page.byId('chosen').hidden, true);
	page.click('press');
	page.take();
	page.receive({ heard: 'ctrl_KeyS' });
	assert.equal(page.byId('chosen-title').textContent.endsWith(' + S'), true);
	assert.deepEqual(messages(page), [from('listen', { on: false })]);
});

test('each answer of the host is said in words, shown', () => {
	const page = openPage();
	for (const [notice, key] of [
		['saved', 'keepawake.library.saved'],
		['write_refused', 'shortcut_sequences.editor.write_refused'],
		['picker_refused', 'shortcut_sequences.editor.picker_refused']
	]) {
		page.receive({ notice });
		assert.deepEqual(page.status(), [key, 'status']);
	}
});

test('a redraw keeps the focus on its control, or hands it to what remains', () => {
	const page = openPage({ keyboards: [SET] });
	page.byId('set-KeyA').focus();
	page.receive({ keyboards: [SET] });
	assert.equal(page.document.focusedId, 'set-KeyA');
	page.byId('remove-KeyA').focus();
	page.receive({ keyboards: [{ ...SET, keys: [] }] });
	assert.equal(page.document.focusedId, 'set-ctrl_KeyS');
	page.byId('remove-ctrl_KeyS').focus();
	page.receive({ keyboards: [{ ...SET, keys: [], chords: [] }] });
	assert.equal(page.document.focusedId, 'press');
});

test('a new language redraws the page once there is a state', () => {
	const page = loadPage();
	const applied = () => {
		for (const listener of page.document.listeners['i18n:applied']) listener();
	};
	applied();
	assert.equal(page.drawings.length, 0);
	page.receive({ keyboards: [SET] });
	applied();
	assert.equal(page.drawings.length, 2);
});

test('Escape closes the window unless the page is listening or used it', () => {
	const page = openPage();
	const press = (extra) => {
		const event = { type: 'keydown', defaultPrevented: false, key: 'Escape', ...extra };
		for (const listener of page.document.listeners.keydown) listener(event);
		return messages(page);
	};
	assert.deepEqual(press(), [from('cancel')]);
	assert.deepEqual(press({ key: 'a' }), []);
	assert.deepEqual(press({ defaultPrevented: true }), []);
	page.click('press');
	page.take();
	assert.deepEqual(press(), []);
	page.fire('press', 'blur');
	page.take();
	page.click('close');
	assert.deepEqual(messages(page), [from('cancel')]);
});

test('the drawings offered are these, the most common first', () => {
	const forms = ['apple_iso', 'apple_ansi', 'iso', 'ansi', 'jis', 'abnt', 'ortho_4x12'];
	assert.deepEqual(
		openPage().options('form'),
		forms.map((form) => [form, `<${form}>`])
	);
});

test('a hold is named by its kind and its id together', () => {
	const holds = [
		{ kind: 'modifier', id: 'x', label: 'Modifier X' },
		{ kind: 'layer', id: 'x', label: 'Layer X' }
	];
	const keys = [{ code: 'KeyA', native: true, hold: { kind: 'layer', id: 'x' } }];
	const page = openPage({ holds, keyboards: [{ ...SET, keys, chords: [] }] });
	assert.equal(page.lines()[0][2], 'Layer X');
	assert.equal(page.byId('list-empty').hidden, true);
});

test('the same keyboards answered again keep the one chosen, and say nothing', () => {
	const page = openPage({ keyboards: [SET, USB] });
	page.change('keyboard', 'usb1');
	page.receive({ keyboards: [SET, USB] });
	assert.equal(page.byId('keyboard').value, 'usb1');
	assert.deepEqual(page.status(), ['', 'status']);
});

test('a redraw moves the focus only from a control that was redrawn', () => {
	const page = openPage({ keyboards: [SET] });
	page.receive({ keyboards: [SET] });
	assert.equal(page.document.focusedId, null, 'no control had it');
	page.byId('set-ctrl_KeyS').focus();
	page.receive({ keyboards: [SET] });
	assert.equal(page.document.focusedId, 'set-ctrl_KeyS');
	page.byId('forget').focus();
	page.receive({ keyboards: [SET] });
	assert.equal(page.document.focusedId, 'forget');
	page.byId('remove-ctrl_KeyS').focus();
	page.receive({ keyboards: [] });
	assert.notEqual(page.document.focusedId, 'press', 'no keyboard is left to go to');
});

test('a state with no answer to say leaves the status as it was', () => {
	const page = openPage({ keyboards: [SET] });
	page.click('set-KeyA');
	const said = page.status();
	page.receive({ keyboards: [SET] });
	assert.deepEqual(page.status(), said);
});
