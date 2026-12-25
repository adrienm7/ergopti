// tools/test/ui-pages/pages/keyboards-editor-page.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboards Editor Page Behaviour
 * DESCRIPTION:
 * What the page draws from the host's state, and every message it posts for a
 * gesture on the drawing, the list, the fields and the keyboard.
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
const AWAY = { id: 'usb2', name: '', connected: false, keys: [], chords: [] };

const messages = (page) => page.take();
const from = (action, rest) => ({ session: 's1', action, ...rest });

test('the page says it is ready, and posts nothing before the host answers', () => {
	const page = loadPage();
	assert.deepEqual(page.take(), ['ready']);
	page.click('press');
	assert.deepEqual(page.take(), []);
	page.click('close');
	assert.deepEqual(page.take(), [{ action: 'cancel', session: '' }]);
});

test('the four modifier boxes are made once, named by the system', () => {
	const page = openPage({ platform: 'macos' });
	const boxes = page.byId('modifiers').querySelectorAll('input');
	assert.deepEqual(
		boxes.map((box) => [box.id, box.type, box.parentNode.className]),
		['ctrl', 'alt', 'shift', 'super'].map((id) => [`modifier-${id}`, 'checkbox', 'check'])
	);
	assert.deepEqual(
		boxes.map((box) => box.labels[0].textContent),
		['ctrl', 'option', 'shift', 'cmd'].map((id) => page.window.keyNameLabel(id, 'macos'))
	);
});

test('the keyboards are listed by their name, the built-in one first chosen', () => {
	const page = openPage({ keyboards: [SET, USB, AWAY], connected: [] });
	assert.deepEqual(page.options('keyboard'), [
		['built_in', 'keyboards_editor.built_in'],
		['usb1', 'Desk'],
		['usb2', 'usb2 (away)']
	]);
	assert.equal(page.byId('keyboard').value, 'built_in');
	assert.deepEqual(
		['keyboards-empty', 'current', 'name-field', 'adding', 'none-connected', 'keys-section'].map(
			(id) => page.byId(id).hidden
		),
		[true, false, true, true, false, false]
	);
	assert.equal(page.byId('add').classList.contains('primary'), false);
	assert.deepEqual(page.options('form')[0], ['apple_iso', '<apple_iso>']);
	assert.equal(page.options('form').length, 7);
	assert.equal(page.byId('form').value, 'iso');
});

test('choosing another keyboard shows its name and forgets the key chosen', () => {
	const page = openPage({ keyboards: [SET, USB] });
	page.click('set-KeyA');
	page.change('keyboard', 'usb1');
	assert.equal(page.byId('keyboard').value, 'usb1');
	assert.equal(page.byId('name-field').hidden, false);
	assert.equal(page.byId('name').value, 'Desk');
	assert.equal(page.byId('chosen').hidden, true);
	assert.deepEqual(page.lines(), []);
	assert.equal(page.byId('list-empty').hidden, false);
	assert.equal(page.byId('columns').hidden, true);
});

test('with no keyboard yet, adding one is all there is to do', () => {
	const page = openPage({ keyboards: [], connected: [USB] });
	assert.deepEqual(
		['keyboards-empty', 'current', 'adding', 'none-connected', 'keys-section'].map(
			(id) => page.byId(id).hidden
		),
		[false, true, false, true, true]
	);
	assert.equal(page.byId('add').classList.contains('primary'), true);
	assert.equal(page.byId('name').value, '');
	assert.deepEqual(page.options('connected'), [['usb1', 'Desk']]);
	assert.equal(page.drawings.length, 0);
	page.click('add');
	assert.deepEqual(messages(page), [from('add', { keyboard: 'usb1' })]);
});

test('a keyboard just added is the one to set', () => {
	const page = openPage({ keyboards: [SET], connected: [USB] });
	page.click('set-KeyA');
	page.receive({ keyboards: [SET, USB] });
	assert.equal(page.byId('keyboard').value, 'usb1');
	assert.equal(page.byId('chosen').hidden, true);
});

test('the keyboard to add stays the one picked across states', () => {
	const other = { id: 'usb9', name: 'Other' };
	const page = openPage({ connected: [USB, other] });
	page.byId('connected').value = 'usb9';
	page.receive({ connected: [USB, other] });
	assert.equal(page.byId('connected').value, 'usb9');
});

test('a state of another session is left alone', () => {
	const page = openPage({ keyboards: [SET, USB] });
	page.receive({ session: 's2', keyboards: [] });
	assert.equal(page.options('keyboard').length, 2);
});

test('the list says every setting, its key first', () => {
	const page = openPage({ keyboards: [SET] });
	const ctrl = page.window.keyNameLabel('ctrl', 'linux');
	assert.deepEqual(page.lines(), [
		['Q', 'Copy', 'Navigation', '\u00D7'],
		[`${ctrl} + S`, 'Paste', '', '\u00D7']
	]);
	const [line] = page.byId('list').children;
	assert.deepEqual(
		line.children.map((cell) => [cell.tag, cell.className, cell.scope]),
		[
			['th', 'key', 'row'],
			['td', 'tap', undefined],
			['td', 'held', undefined],
			['td', 'remove', undefined]
		]
	);
	assert.equal(line.children[2].dataset.label, 'Hold: ');
	const pick = page.byId('set-KeyA');
	assert.equal(pick.type, 'button');
	assert.equal(pick.getAttribute('aria-label'), 'Q: Copy, Hold: Navigation');
	assert.equal(pick.getAttribute('aria-pressed'), 'false');
	const remove = page.byId('remove-KeyA');
	assert.equal(remove.getAttribute('aria-label'), 'keyboards_editor.clear: Q');
	assert.equal(remove.title, 'keyboards_editor.clear');
});

test('a plain key and a hold the host does not list are said too', () => {
	const keys = [
		{ code: 'KeyA', native: true, tap: 'x', label: 'X', hold: { kind: 'layer', id: 'gone' } },
		{ code: 'KeyS', native: false, tap: '', label: 'Y' }
	];
	const page = openPage({ keyboards: [{ ...SET, keys, chords: [] }] });
	assert.deepEqual(page.lines(), [
		['Q', 'keyboards_editor.plain', 'gone', '\u00D7'],
		['S', 'keyboards_editor.plain', '', '\u00D7']
	]);
});

test('a line, its key or a drawn key chooses the key and says what it does', () => {
	const page = openPage({ keyboards: [SET] });
	page.click('set-KeyA');
	assert.equal(page.byId('chosen').hidden, false);
	assert.equal(page.byId('chosen-title').textContent, 'Q');
	assert.equal(page.byId('chosen-tap').textContent, 'Copy, Hold: Navigation');
	assert.deepEqual(page.status(), ['Q, Copy, Hold: Navigation', 'status status-said']);
	assert.equal(page.byId('set-KeyA').getAttribute('aria-pressed'), 'true');
	assert.equal(page.byId('list').children[0].classList.contains('picked'), true);
	assert.equal(page.byId('list').children[1].classList.contains('picked'), false);
	assert.deepEqual(
		['modifier-note', 'hold-field', 'plain', 'clear'].map((id) => page.byId(id).hidden),
		[false, false, false, false]
	);
	assert.deepEqual(page.options('hold'), [
		['none', 'common.none'],
		['modifier:ctrl', 'Control'],
		['layer:nav:one', 'Navigation']
	]);
	assert.equal(page.byId('hold').value, 'layer:nav:one');
});

test('a shortcut chosen ticks its modifiers and offers no hold', () => {
	const page = openPage({ keyboards: [SET] });
	page.click('set-ctrl_KeyS');
	assert.equal(page.byId('modifier-ctrl').checked, true);
	assert.equal(page.byId('modifier-alt').checked, false);
	assert.deepEqual(
		['modifier-note', 'hold-field', 'plain', 'clear'].map((id) => page.byId(id).hidden),
		[true, true, true, false]
	);
	assert.equal(page.byId('chosen-tap').textContent, 'Paste');
});

test('a key with nothing set is general, and a plain one offers no plain', () => {
	const page = openPage();
	page.board().onKey({ key: { id: 'KeyA' } });
	assert.equal(page.byId('chosen-tap').textContent, 'keyboards_editor.general');
	assert.equal(page.byId('hold').value, 'none');
	assert.equal(page.byId('clear').hidden, true);
	assert.equal(page.byId('plain').hidden, false);
	const native = { ...SET, keys: [{ code: 'KeyA', native: true }], chords: [] };
	const other = openPage({ keyboards: [native] });
	other.click('set-KeyA');
	assert.equal(other.byId('plain').hidden, true);
});

test('the drawing holds what every key does under the modifiers ticked', () => {
	const page = openPage({ keyboards: [SET] });
	const board = page.board();
	assert.equal(board.layerKeys, false);
	assert.equal(board.focusKey, 'KeyA');
	assert.equal(board.options.name, 'keyboards_editor.built_in');
	assert.equal(board.options.single, 'base');
	assert.equal(board.geometry.form, 'iso');
	assert.deepEqual(board.geometry.options, { functionRow: true });
	assert.equal(page.drawings.at(-1).target.id, 'board');
	assert.deepEqual(Object.keys(page.keys()), ['KeyA', 'KeyS', 'ControlLeft']);
	assert.deepEqual(page.keys().KeyA, {
		classes: ['ke-set'],
		name: 'Q, Copy, Hold: Navigation',
		tooltip: 'Copy, Hold: Navigation',
		action: { words: 'Copy', name: 'Copy, Hold: Navigation', held: 'Navigation' }
	});
	assert.deepEqual(page.keys().KeyS, {
		classes: ['ke-quiet'],
		name: 'S, keyboards_editor.general',
		tooltip: 'S',
		caption: 'S',
		captionSize: 'word'
	});
	page.tick('modifier-ctrl', true);
	assert.deepEqual(page.keys().KeyS.action, { words: 'Paste', name: 'Paste' });
	assert.equal(page.keys().KeyA.action, undefined);
	assert.equal(page.keys().ControlLeft.caption, 'layer_editor.key.ctrl');
});

test('a native key shows its cap, and a setting with no label too', () => {
	const keys = [
		{ code: 'KeyA', native: true, label: 'ignored' },
		{ code: 'KeyS', native: false, tap: 'x', label: '' }
	];
	const page = openPage({ keyboards: [{ ...SET, keys, chords: [] }] });
	assert.equal(page.keys().KeyA.action.words, 'Q');
	assert.equal(page.keys().KeyS.action.words, 'S');
});

test('a key of a layout the driver could not read keeps a bare cap', () => {
	const page = openPage({ levels: { base: {} } });
	assert.equal(page.keys().KeyA.caption, '\u00A0');
});

test('choosing on the drawing rings the key, keeps the focus and refuses the undrawn', () => {
	const page = openPage({ keyboards: [SET] });
	page.board().onKey({ key: { id: 'logo' } });
	assert.equal(page.byId('chosen').hidden, true);
	page.board().onKey({ key: { id: 'KeyS' } });
	assert.equal(page.board().focusKey, 'KeyS');
	assert.deepEqual(page.keys().KeyS.classes, ['ke-quiet', 'ke-chosen']);
	assert.deepEqual(page.keys().KeyA.classes, ['ke-set']);
	page.tick('modifier-ctrl', true);
	assert.equal(page.byId('chosen-title').textContent.endsWith(' + S'), true);
	page.board().onKey({ key: { id: 'ControlLeft' } });
	assert.equal(
		page.byId('chosen-title').textContent,
		page.window.keyNameLabel('left_ctrl', 'linux'),
		'a modifier key is alone'
	);
});

test('a key the drawing does not have leaves the first one reachable', () => {
	const page = openPage();
	page.change('number', 'c0184');
	page.click('take-number');
	assert.equal(page.board().focusKey, 'KeyA');
	assert.equal(page.byId('chosen-title').textContent, 'number 0C:0184');
});

test('the form of the drawing follows the list, and stays across states', () => {
	const page = openPage();
	page.change('form', 'jis');
	assert.equal(page.board().geometry.form, 'jis');
	page.receive();
	assert.equal(page.byId('form').value, 'jis');
	assert.equal(page.board().geometry.form, 'jis');
});

test('a number that is of no key is said wrong, a good one chosen with Enter', () => {
	const page = openPage();
	const refused = () => [
		page.byId('number').getAttribute('aria-invalid'),
		page.byId('number-refused').hidden
	];
	page.change('number', '1234');
	page.click('take-number');
	assert.deepEqual(refused(), ['true', false]);
	assert.equal(page.byId('chosen').hidden, true);
	page.change('number', 'c0184');
	page.fire('number', 'keydown', { key: 'a' });
	assert.equal(page.byId('chosen').hidden, true);
	page.fire('number', 'keydown', { key: 'Enter' });
	assert.deepEqual(refused(), ['false', true]);
	assert.equal(page.byId('chosen').hidden, false);
});

test('each change of the chosen key is posted to its keyboard', () => {
	const page = openPage({ keyboards: [SET] });
	page.click('set-KeyA');
	const key = { keyboard: 'built_in', key: 'KeyA' };
	page.click('choose');
	page.click('plain');
	page.click('clear');
	page.change('hold', 'layer:nav:one');
	page.change('hold', 'none');
	assert.deepEqual(messages(page), [
		from('assign', key),
		from('native', key),
		from('clear', key),
		from('hold', { ...key, kind: 'layer', id: 'nav:one' }),
		from('hold', { ...key, kind: 'none', id: '' })
	]);
});

test('a line removes its own setting without choosing it', () => {
	const page = openPage({ keyboards: [SET] });
	page.click('remove-ctrl_KeyS');
	assert.deepEqual(messages(page), [from('clear', { keyboard: 'built_in', key: 'ctrl_KeyS' })]);
	assert.equal(page.byId('chosen').hidden, true);
	page.byId('list').children[1].listeners.click[0]();
	assert.equal(page.byId('chosen').hidden, false);
});

test('a keyboard is renamed, or its name put back when emptied, and forgotten', () => {
	const page = openPage({ keyboards: [USB] });
	page.change('name', '  Desk two  ');
	assert.deepEqual(messages(page), [from('rename', { keyboard: 'usb1', name: 'Desk two' })]);
	page.change('name', '   ');
	assert.deepEqual(messages(page), []);
	assert.equal(page.byId('name').value, 'Desk');
	page.click('forget');
	assert.deepEqual(messages(page), [from('remove', { keyboard: 'usb1' })]);
});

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
