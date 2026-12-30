// tools/test/web-layout-editor-mutation/test-mutation-keyboard-map-list.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map List Behavior
 * DESCRIPTION:
 * The list beside the drawing of « My keyboard » (list.js), on the real page:
 * every entry under its family, what a search finds, everything a key does and
 * the buttons that choose or change a setting.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { openPage } = require('../lib/mutation-keyboard-map-page.cjs');
const { ROWS, row, snapshot } = require('../lib/mutation-keyboard-map-snapshot.cjs');

const HEADINGS = [
	'keyboard_map.family.key',
	'keyboard_map.family.tap_hold',
	'keyboard_map.kind.repeat',
	'keyboard_map.family.pair',
	'keyboard_map.family.chord',
	'keyboard_map.family.release',
	'shortcut_sequences.editor.kind.sequence',
	'keyboard_map.family.shortcut',
	'keyboard_map.family.script',
	'keyboard_map.family.layer',
	'keyboard_map.family.gesture'
];
const CONFLICT = 'key_name.left_alt + key_name.caps_lock | Paste | sg_actions.arrow_up';
const rowsOf = (page) => page.all('#entries li').map((line) => line.children[0]);
const rowOf = (page, effect) =>
	rowsOf(page).find((node) => node.querySelector('strong').textContent === effect);
const conflicts = (page) => page.all('#entries .km-conflict').map((node) => node.textContent);

test('the list holds every setting that is on, under its family in reading order', () => {
	const page = openPage(snapshot());
	assert.equal(page.text('list-title'), 'keyboard_map.list');
	assert.equal(page.text('found'), '');
	assert.deepEqual(page.headings(), HEADINGS);
	assert.deepEqual(
		page.lines().map((parts) => parts.filter(Boolean)),
		[
			['Copy', 'Backquote', 'shortcut_sequences.editor.scope.only (Code.exe, vim)'],
			['open keyviz.layer.layer', 'hold key_name.left_alt'],
			['Copy', 'key_name.caps_lock'],
			['Undo', 'key_name.shift x2'],
			['Paste', 'key_name.left_alt, then key_name.caps_lock'],
			['Copy', 'S + E'],
			['Copy', 'S + K released'],
			['Open', 'key_name.ctrl + K, then S'],
			['Énorme Search', 'key_name.ctrl + S'],
			['Undo', 'key_name.alt_gr + key_name.backspace'],
			['sg_actions.arrow_up', 'key_name.left_alt + key_name.caps_lock'],
			['Undo', 'Swipe up']
		]
	);
});

test('the conflicts head the whole view alone, saying which setting runs', () => {
	const page = openPage(snapshot());
	const [found] = page.all('#entries .km-conflict');
	assert.equal(page.byId('entries').children[0], found);
	assert.equal(found.children[0].textContent, 'keyboard_map.conflict.title');
	assert.deepEqual(conflicts(page), [`keyboard_map.conflict.title ${CONFLICT}`]);
	page.choose('view-presses');
	assert.deepEqual(conflicts(page), []);
});

test('a line is signed by its kind, with its whole setting and a button to change it', () => {
	const page = openPage(snapshot());
	const copy = rowOf(page, 'Copy');
	assert.equal(copy.type, 'button');
	assert.equal(copy.getAttribute('aria-pressed'), 'false');
	assert.equal(copy.getAttribute('data-entry'), 'entry-13');
	assert.equal(copy.children[0].getAttribute('class'), 'km-mark km-remap');
	assert.equal(
		copy.textContent,
		'CopyBackquoteshortcut_sequences.editor.scope.only (Code.exe, vim)',
		'nothing but its parts'
	);
	assert.deepEqual(
		copy.children.map((node) => node.tag),
		['svg', 'strong', 'kbd', 'small']
	);
	const gesture = rowsOf(page).at(-1);
	assert.deepEqual(
		gesture.children.map((node) => node.tag),
		['strong', 'kbd'],
		'a gesture has no kind'
	);
	const [change] = page.all('#entries li').map((line) => line.children[1]);
	assert.deepEqual(
		[change.tag, change.type, change.getAttribute('aria-label'), change.textContent],
		['button', 'button', 'change Copy', 'keyboard_map.edit']
	);
});

test('« Change » asks the host to open that setting; one without editor has none', () => {
	const page = openPage(snapshot());
	const lines = page.all('#entries li');
	assert.equal(lines[1].children.length, 2);
	page.click(lines[1].children[1]);
	assert.deepEqual(page.take(), [{ action: 'edit', ref: 'alt' }]);
	assert.equal(lines.at(-1).children.length, 1, 'no ref, nothing to change');
});

test('settings switched off or refused show on demand, saying so', () => {
	const page = openPage(snapshot());
	assert.equal(page.all('#entries li').length, 12);
	page.choose('off');
	const marks = page.all('#entries em').map((node) => node.textContent);
	assert.deepEqual(marks, ['keyboard_map.off.tag', 'shortcut_sequences.editor.refused']);
	assert.equal(page.all('#entries li').length, 14);
	page.choose('off', false);
	assert.equal(page.all('#entries li').length, 12);
});

test('the combinations are numbered as their links are', () => {
	const page = openPage(snapshot());
	page.choose('view-combinations');
	assert.deepEqual(
		page.lines().map(([number, effect]) => [number, effect]),
		[
			['1', 'Paste'],
			['2', 'Copy'],
			['3', 'Copy'],
			['4', 'Open']
		]
	);
	assert.equal(rowsOf(page)[0].children[0].tag, 'b');
});

test('a search finds words, keys and programs, whatever the case and accents', () => {
	const page = openPage(snapshot());
	page.choose('view-layers');
	const search = (query) => {
		page.type('search', query);
		return page.lines().map((parts) => parts.filter(Boolean)[0]);
	};
	assert.deepEqual(search('  ENORME  '), ['Énorme Search']);
	assert.equal(page.text('list-title'), 'keyboard_map.list');
	assert.equal(page.text('found'), '1 found');
	assert.deepEqual(search('énormé'), ['Énorme Search']);
	assert.deepEqual(search('released'), ['Copy'], 'the way it is asked');
	assert.deepEqual(search('CODE.EXE vim'), ['Copy'], 'the programs');
	assert.deepEqual(search('swipe'), ['Undo']);
	assert.deepEqual(page.headings(), ['keyboard_map.family.gesture']);
	assert.deepEqual(search('zzz'), []);
	assert.equal(page.text('found'), '0 found');
	assert.equal(page.text('entries'), 'keyboard_map.search.none');
	assert.deepEqual(conflicts(page), []);
});

test('a blank search leaves the view as it is', () => {
	const page = openPage(snapshot());
	page.type('search', '   ');
	assert.equal(page.text('found'), '');
	assert.equal(page.all('#entries li').length, 12);
});

test('a key chosen says what it types, its conflicts and everything it does', () => {
	const page = openPage(snapshot());
	page.press('KeyA');
	assert.equal(page.text('list-title'), 'key Q');
	const [back, levels, nothing] = page.byId('entries').children;
	assert.deepEqual([back.id, back.type, back.textContent], ['back', 'button', 'keyboard_map.back']);
	assert.deepEqual(
		levels.children.map((node) => [node.tag, node.textContent]),
		[
			['dt', 'keyviz.layer.base'],
			['dd', 'q'],
			['dt', 'keyviz.layer.shift'],
			['dd', 'Q'],
			['dt', 'keyviz.layer.option'],
			['dd', '@']
		]
	);
	assert.equal(nothing.textContent, 'keyboard_map.types_only');
	assert.equal(page.all('#entries li').length, 0);
});

test('a dead key and a space are written as they are said', () => {
	const page = openPage(snapshot());
	page.press('Quote');
	assert.equal(page.all('#entries dd')[0].textContent, '^ (keyviz.dead_key)');
	page.press('Space');
	assert.equal(page.all('#entries dd')[0].textContent, 'key_name.space');
});

test('a key the layout types nothing on lists its settings alone', () => {
	const page = openPage(snapshot());
	page.press('Tab');
	assert.equal(page.all('#entries dl').length, 0);
	assert.equal(page.text('entries'), 'keyboard_map.backkeyboard_map.types_only');
	page.press('CapsLock');
	assert.equal(page.all('#entries dl').length, 0);
	assert.equal(page.all('#entries li').length, 3);
	assert.deepEqual(conflicts(page), [`keyboard_map.conflict.title ${CONFLICT}`]);
	page.press('AltLeft');
	assert.equal(conflicts(page).length, 1, 'the held key is told its conflict too');
	page.press('KeyS');
	assert.deepEqual(conflicts(page), [], 'another key is not');
});

test('« back » returns to the list', () => {
	const page = openPage(snapshot());
	page.press('CapsLock');
	page.click(page.byId('back'));
	assert.equal(page.text('list-title'), 'keyboard_map.list');
	assert.equal(page.focused(), 'list-title');
});

test('a view with nothing says so', () => {
	const page = openPage(snapshot({ rows: ROWS.slice(0, 1) }));
	page.choose('view-combinations');
	assert.equal(page.text('entries'), 'keyboard_map.empty');
	assert.equal(page.all('#entries p').length, 1);
});

test('two hidden settings are all named', () => {
	const rows = [
		row('tap_hold', ['left_alt'], { hold: true, opens: 'nav' }),
		row('pair', ['left_alt', 'caps_lock'], { action: 'paste' }),
		row('layer', ['caps_lock'], { layer: 'nav', binding: 'arrow_up' }),
		row('shortcut', ['caps_lock'], { modifiers: ['AltLeft'], action: 'copy' })
	];
	const page = openPage(snapshot({ rows }));
	assert.deepEqual(conflicts(page), [
		'keyboard_map.conflict.title key_name.left_alt + key_name.caps_lock | Paste | sg_actions.arrow_up, Copy'
	]);
});
