// tools/test/web-layout-editor-mutation/test-mutation-keyboard-map-page.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Page Behavior
 * DESCRIPTION:
 * « My keyboard » (script.js) on the real page: what it posts to the host, what
 * it shows of a snapshot, its views, filters and missing keys, the keyboard and
 * the row it remembers, and the refusal of a snapshot it cannot read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadPage, openPage } = require('../lib/mutation-keyboard-map-page.cjs');
const { ROWS, row, snapshot, step } = require('../lib/mutation-keyboard-map-snapshot.cjs');

const STORE = 'ergopti-keyboard-map';
const FORMS = [
	'apple_iso',
	'apple_ansi',
	'iso',
	'ansi',
	'jis',
	'abnt',
	'ergodox',
	'moonlander',
	'split_3x6_3',
	'ortho_4x12',
	'typematrix_2030'
];
const radios = (page, id) => page.all(`#${id} input`);
const checked = (page, id) => page.find(`#${id} input:checked`).value;
const labels = (page, id) => page.all(`#${id} label`).map((node) => node.textContent);
const kinds = (page) => page.all('#kinds button');

test('the page says it is ready and draws nothing before the host answers', () => {
	const page = loadPage();
	assert.deepEqual(page.take(), ['ready']);
	assert.equal(page.byId('map').hidden, true);
	assert.equal(page.drawings.length, 0);
	assert.deepEqual(
		page
			.byId('form')
			.children.map((option) => [option.value, option.textContent])
			.map(([v]) => v),
		FORMS
	);
	assert.ok(page.byId('form').children.every((option) => option.textContent !== ''));
	assert.equal(page.byId('form').children[2].textContent, 'ISO');
	assert.equal(page.byId('function-row').checked, false);
	page.event('focus');
	page.event('resize');
	assert.deepEqual(page.take(), []);
});

test('the views are offered first, the whole keyboard chosen', () => {
	const page = loadPage();
	assert.deepEqual(
		radios(page, 'view').map((input) => [input.type, input.id, input.name, input.value]),
		['all', 'presses', 'layers', 'combinations', 'shortcuts'].map((id) => [
			'radio',
			`view-${id}`,
			'view',
			id
		])
	);
	assert.equal(checked(page, 'view'), 'all');
	assert.equal(page.find('#view legend').textContent, 'keyboard_map.view.label');
	assert.deepEqual(labels(page, 'view')[1], 'keyboard_map.view.presses');
	assert.equal(page.find('#view label').getAttribute('for'), 'view-all');
});

test('a snapshot is shown with its layout, on the keyboard of its system', () => {
	const page = openPage(snapshot());
	assert.equal(page.byId('map').hidden, false);
	assert.equal(page.text('layout'), 'Ergo');
	assert.equal(page.text('message'), '');
	assert.equal(page.byId('form').value, 'iso');
	assert.equal(page.byId('narrow').hidden, true);
	assert.equal(page.byId('kinds').hidden, false);
	assert.equal(page.text('note'), 'keyboard_map.note.all');
	assert.equal(page.drawn().geometry.id, 'iso');
	assert.equal(openPage(snapshot({ os: 'macos' })).byId('form').value, 'apple_iso');
});

test('a paused driver is said to be', () => {
	const page = openPage(snapshot({ paused: true }));
	assert.equal(page.text('message'), 'keyboard_map.paused');
	page.receive(snapshot());
	assert.equal(page.text('message'), '');
});

test('a snapshot that cannot be read whole is said, nothing of it shown', () => {
	const page = openPage(snapshot());
	page.receive({ schema: 9 });
	assert.equal(page.byId('map').hidden, true);
	assert.equal(page.text('message'), 'keyboard_map.refused');
	assert.equal(page.errors.length, 1);
	assert.match(page.errors[0], /keyboard map: schema/);
	page.event('focus');
	page.event('resize');
	assert.deepEqual(page.take(), []);
	page.escape();
	assert.deepEqual(page.take(), [{ action: 'close' }]);
});

test('the window taking the focus again asks for a fresh snapshot', () => {
	const page = openPage(snapshot());
	page.event('focus');
	assert.deepEqual(page.take(), [{ action: 'refresh' }]);
});

test('each kind present is a filter saying how many there are', () => {
	const page = openPage(snapshot());
	assert.deepEqual(
		kinds(page).map((button) => [
			button.type,
			button.getAttribute('class'),
			button.getAttribute('data-kind'),
			button.getAttribute('aria-pressed'),
			button.textContent,
			button.children[0].getAttribute('class')
		]),
		[
			['layer', 1],
			['remap', 2],
			['repeat', 1],
			['combination', 4],
			['shortcut', 2]
		].map(([kind, count]) => [
			'button',
			`km-${kind}`,
			kind,
			'false',
			` keyboard_map.kind.${kind} ${count}`,
			`km-mark km-${kind}`
		])
	);
});

test('a filter keeps one kind, the same again shows all', () => {
	const page = openPage(snapshot());
	const remap = () => kinds(page)[1];
	page.press('CapsLock');
	remap().focus();
	page.click(remap());
	assert.equal(remap().getAttribute('aria-pressed'), 'true');
	assert.equal(page.text('list-title'), 'keyboard_map.list', 'the key chosen is left');
	assert.equal(page.all('#entries li').length, 2);
	assert.equal(page.focused(), 'remap', 'the filter keeps the focus');
	page.click(remap());
	assert.equal(remap().getAttribute('aria-pressed'), 'false');
	assert.equal(page.all('#entries li').length, 12);
});

test('the other views offer no filter', () => {
	const page = openPage(snapshot());
	page.choose('view-presses');
	assert.equal(page.byId('kinds').hidden, true);
	assert.equal(page.byId('narrow').hidden, true);
	assert.equal(page.text('note'), 'keyboard_map.note.presses');
});

test('the layers to choose are those filled, then the levels of the layout', () => {
	const page = openPage(snapshot());
	page.choose('view-layers');
	assert.equal(page.byId('narrow').hidden, false);
	assert.equal(page.find('#narrow legend').textContent, 'keyviz.layer_selector');
	assert.deepEqual(
		radios(page, 'narrow').map((input) => [input.id, input.name, input.value]),
		['nav', 'base', 'shift', 'altgr'].map((id) => [`layer-${id}`, 'layer', id])
	);
	assert.deepEqual(labels(page, 'narrow'), [
		'keyviz.layer.layer',
		'keyviz.layer.base',
		'keyviz.layer.shift',
		'keyviz.layer.option'
	]);
	assert.equal(checked(page, 'narrow'), 'nav');
	assert.equal(page.text('note'), 'held by key_name.left_alt');
	page.choose('layer-shift');
	assert.equal(page.text('note'), 'keyboard_map.note.level');
	assert.equal(checked(page, 'narrow'), 'shift');
});

test('a layer two keys hold names them both', () => {
	const rows = [
		row('tap_hold', ['left_alt'], { hold: true, opens: 'nav' }),
		row('tap_hold', ['caps_lock'], { hold: true, opens: 'nav' }),
		row('layer', ['KeyA'], { layer: 'nav', binding: 'arrow_up' })
	];
	const page = openPage(snapshot({ rows }));
	page.choose('view-layers');
	assert.equal(page.text('note'), 'held by key_name.left_alt, key_name.caps_lock');
});

test('a layer no key holds says so, and no layer at all offers none', () => {
	const unheld = openPage(snapshot({ rows: ROWS.slice(9, 10), levels: {} }));
	unheld.choose('view-layers');
	assert.equal(unheld.text('note'), 'keyboard_map.note.layer_unheld');
	const none = openPage(snapshot({ rows: ROWS.slice(1, 2), levels: {} }));
	none.choose('view-layers');
	assert.equal(radios(none, 'narrow').length, 0);
});

test('the shortcuts are chosen by their modifiers, the most used first', () => {
	const rows = [
		row('shortcut', ['KeyA'], { modifiers: ['alt'], action: 'copy' }),
		row('shortcut', ['KeyS'], { modifiers: ['ctrl', 'shift'], action: 'paste' }),
		row('shortcut', ['KeyE'], { modifiers: ['shift', 'ctrl'], action: 'undo' })
	];
	const page = openPage(snapshot({ rows }));
	page.choose('view-shortcuts');
	assert.equal(page.find('#narrow legend').textContent, 'keyboard_map.with');
	assert.deepEqual(
		radios(page, 'narrow').map((input) => input.value),
		['ctrl+shift', 'alt']
	);
	assert.deepEqual(labels(page, 'narrow'), ['key_name.ctrl + key_name.shift', 'key_name.alt']);
	assert.equal(checked(page, 'narrow'), 'ctrl+shift');
	page.choose('modifiers-alt');
	assert.equal(page.all('#entries li').length, 1);
	assert.equal(checked(page, 'narrow'), 'alt', 'kept at the next drawing');
	const none = openPage(snapshot({ rows: ROWS.slice(0, 1) }));
	none.choose('view-shortcuts');
	assert.equal(radios(none, 'narrow').length, 0);
});

test('changing view leaves the key, entry and filter chosen, and keeps the focus', () => {
	const page = openPage(snapshot());
	page.click(kinds(page)[1]);
	page.press('CapsLock');
	page.choose('view-presses');
	assert.equal(page.text('list-title'), 'keyboard_map.list');
	assert.equal(page.focused(), 'view-presses');
	page.choose('view-all');
	assert.equal(kinds(page)[1].getAttribute('aria-pressed'), 'false');
	page.click(page.find('#entries [data-entry]'));
	page.choose('view-all');
	assert.ok(page.all('#entries [aria-pressed="true"]').length === 0);
});

test('settings on keys this keyboard lacks are named under it', () => {
	const codes = ['Escape', 'F1', 'F9', 'F10', 'F12', 'F13', 'Numpad1', 'Numpad2', 'KeyA'];
	const rows = codes.map((code) => row('key', [code], { action: 'copy' }));
	rows.push(row('shortcut', ['char:z'], { modifiers: ['ctrl'], action: 'copy' }));
	const page = openPage(snapshot({ rows }));
	assert.equal(page.text('on-row'), '5 on the row');
	assert.equal(page.text('missing'), 'missing: F13, Numpad1, Numpad2');
	page.choose('function-row');
	assert.equal(page.text('on-row'), '');
	assert.equal(page.text('missing'), 'missing: F13, Numpad1, Numpad2');
	const whole = openPage(snapshot({ rows: ROWS.slice(1, 2) }));
	assert.equal(whole.text('missing'), '');
	assert.equal(whole.text('on-row'), '');
});

test('the keyboard and the Esc and F row are drawn as chosen, and remembered', () => {
	const page = openPage(snapshot());
	page.byId('form').value = 'jis';
	page.fire(page.byId('form'), 'change');
	assert.equal(page.drawn().geometry.id, 'jis');
	assert.deepEqual(JSON.parse(page.stored[STORE]), { form: 'jis', functionRow: false });
	page.choose('function-row');
	assert.deepEqual(JSON.parse(page.stored[STORE]), { form: 'jis', functionRow: true });
	assert.ok(page.drawn().geometry.keys.some((key) => key.id === 'F1'));
	page.receive(snapshot());
	assert.equal(page.byId('form').value, 'jis');
});

test('what was chosen last time is chosen again', () => {
	const stored = { [STORE]: '{"form":"ergodox","functionRow":true}' };
	const page = openPage(snapshot(), { stored });
	assert.equal(page.byId('form').value, 'ergodox');
	assert.equal(page.byId('function-row').checked, true);
	assert.equal(page.drawn().geometry.id, 'ergodox');
});

test('a stored choice that is not one is ignored', () => {
	for (const text of ['{"form":"dvorak","functionRow":"yes"}', '{broken', 'null']) {
		const page = openPage(snapshot(), { stored: { [STORE]: text } });
		assert.equal(page.byId('form').value, 'iso', text);
		assert.equal(page.byId('function-row').checked, false, text);
	}
});

test('a page without storage keeps its choices as long as it is open', () => {
	const page = openPage(snapshot(), { storage: false });
	assert.equal(page.byId('form').value, 'iso');
	assert.equal(page.byId('function-row').checked, false);
	page.byId('form').value = 'ansi';
	page.fire(page.byId('form'), 'change');
	page.choose('function-row');
	assert.equal(page.drawn().geometry.id, 'ansi');
	assert.equal(page.byId('function-row').checked, true);
});

test('a keyboard too wide for the window says it scrolls', () => {
	const page = loadPage();
	page.widths({ scrollWidth: 900, clientWidth: 600 });
	page.receive(snapshot());
	assert.equal(page.byId('sideways').hidden, false);
	const board = page.find('#board .keyviz-board');
	board.scrollWidth = 600;
	page.event('resize');
	assert.equal(page.byId('sideways').hidden, true);
});

test('the texts arriving after the page draw it again', () => {
	const page = loadPage();
	const texts = (title) => ({ ...page.window._i18n_strings, 'keyboard_map.view.label': title });
	page.window._i18n_strings = texts('Vue');
	page.fire(page.document.body, 'i18n:applied');
	assert.equal(page.find('#view legend').textContent, 'Vue');
	assert.equal(page.drawings.length, 0, 'nothing to draw yet');
	page.receive(snapshot());
	page.window._i18n_strings = { ...texts('Ansicht'), 'keyboard_map.note.all': 'Alles' };
	page.fire(page.document.body, 'i18n:applied');
	assert.equal(page.find('#view legend').textContent, 'Ansicht');
	assert.equal(page.text('note'), 'Alles');
});

test('the focus on the list stays on the same setting after a drawing', () => {
	const page = openPage(snapshot());
	const entry = () => page.find('#entries [data-entry="entry-2"]');
	entry().focus();
	page.receive(snapshot());
	assert.equal(page.focused(), 'entry-2');
	page.receive(
		snapshot({ rows: [row('sequence', undefined, { steps: [step('KeyK')], action: 'copy' })] })
	);
	assert.equal(page.focused(), 'body');
});
