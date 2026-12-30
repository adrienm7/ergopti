// tools/test/web-layout-editor-mutation/test-mutation-keyboard-map-choose.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Choosing Behavior
 * DESCRIPTION:
 * Choosing on « My keyboard » (script.js): a key of the drawing, a line of the
 * list, pointing at either to see its links, Escape and what each leaves chosen
 * and focused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { openPage } = require('../lib/mutation-keyboard-map-page.cjs');
const { ROWS, row, snapshot } = require('../lib/mutation-keyboard-map-snapshot.cjs');

const checked = (page, id) => page.find(`#${id} input:checked`).value;
const entry = (page, id) => page.find(`#entries [data-entry="${id}"]`);
const pressed = (page) =>
	page.all('#entries [aria-pressed="true"]').map((node) => node.getAttribute('data-entry'));
const linked = (page) => page.all('#board .km-links .km-line').length;
const title = (page) => page.text('list-title');

test('a key pressed shows all it does, the same again returns to the list', () => {
	const page = openPage(snapshot());
	page.type('search', 'copy');
	page.press('CapsLock');
	assert.equal(page.byId('search').value, '', 'the search is left');
	assert.equal(title(page), 'key key_name.caps_lock');
	assert.equal(page.focused(), 'body', 'the focus stays where it was');
	assert.ok(page.key('CapsLock').classes.includes('km-chosen'));
	page.press('CapsLock');
	assert.equal(title(page), 'keyboard_map.list');
	page.press('CapsLock');
	page.press('KeyA');
	assert.equal(title(page), 'key Q');
});

test('a line chosen shows its view, chosen again it is let go', () => {
	const page = openPage(snapshot());
	page.press('CapsLock');
	page.click(entry(page, 'entry-2'));
	assert.equal(checked(page, 'view'), 'presses');
	assert.equal(title(page), 'key key_name.caps_lock', 'the key stays chosen');
	assert.deepEqual(pressed(page), ['entry-2']);
	page.click(entry(page, 'entry-2'));
	assert.deepEqual(pressed(page), []);
	assert.equal(checked(page, 'view'), 'presses');
});

test('a setting of a layer shows that layer', () => {
	const rows = [
		row('layer', ['KeyA'], { layer: 'nav', binding: 'arrow_up' }),
		row('layer', ['KeyS'], { layer: 'num', binding: 'arrow_up' })
	];
	const page = openPage(snapshot({ rows }));
	page.click(entry(page, 'entry-2'));
	assert.equal(checked(page, 'view'), 'layers');
	assert.equal(checked(page, 'narrow'), 'num');
	assert.deepEqual(pressed(page), ['entry-2']);
});

test('a shortcut shows the shortcuts of its modifiers', () => {
	const rows = [
		row('shortcut', ['KeyA'], { modifiers: ['ctrl'], action: 'copy' }),
		row('shortcut', ['KeyS'], { modifiers: ['ctrl'], action: 'copy' }),
		row('shortcut', ['KeyE'], { modifiers: ['shift', 'alt'], action: 'undo' })
	];
	const page = openPage(snapshot({ rows }));
	page.click(entry(page, 'entry-3'));
	assert.equal(checked(page, 'view'), 'shortcuts');
	assert.equal(checked(page, 'narrow'), 'alt+shift');
	assert.deepEqual(pressed(page), ['entry-3']);
});

test('a line chosen keeps the focus through the drawing', () => {
	const page = openPage(snapshot());
	entry(page, 'entry-2').focus();
	page.click(entry(page, 'entry-2'));
	assert.equal(page.focused(), 'entry-2');
	assert.deepEqual(pressed(page), ['entry-2']);
});

test('the combinations pointed at are linked, else the few there are', () => {
	const page = openPage(snapshot());
	page.choose('view-combinations');
	assert.equal(linked(page), 0, 'four of them: none until one is pointed at');
	page.fire(page.keyNode('CapsLock').children[0], 'pointerover');
	assert.equal(linked(page), 1);
	page.fire(page.byId('board'), 'pointerleave');
	assert.equal(linked(page), 0);
	page.fire(page.keyNode('KeyK'), 'focusin');
	assert.equal(linked(page), 2);
	page.fire(page.byId('board'), 'focusout');
	assert.equal(linked(page), 0);
	page.fire(page.keyNode('CapsLock'), 'pointerover');
	page.fire(page.find('#board .keyviz-board'), 'pointerover');
	assert.equal(linked(page), 0, 'between the keys nothing is pointed at');
});

test('a line pointed at links its keys', () => {
	const page = openPage(snapshot());
	page.choose('view-combinations');
	const first = () => page.find('#entries li');
	page.fire(first().children[1], 'pointerover');
	assert.equal(linked(page), 1);
	page.fire(page.byId('entries'), 'pointerleave');
	assert.equal(linked(page), 0);
	page.fire(first().children[0], 'focusin');
	assert.equal(linked(page), 1);
	page.fire(page.byId('entries'), 'focusout');
	assert.equal(linked(page), 0);
	page.fire(first(), 'pointerover');
	page.fire(page.find('#entries h3'), 'pointerover');
	assert.equal(linked(page), 0, 'a heading is no setting');
});

test('a chosen line stays linked once nothing is pointed at', () => {
	const page = openPage(snapshot());
	page.choose('view-combinations');
	page.click(entry(page, 'entry-4'));
	assert.equal(linked(page), 1);
	page.fire(page.keyNode('KeyK'), 'pointerover');
	assert.equal(linked(page), 2);
	page.fire(page.byId('board'), 'pointerleave');
	assert.equal(linked(page), 1);
});

test('outside the combinations nothing is linked', () => {
	const page = openPage(snapshot());
	page.fire(page.keyNode('CapsLock'), 'pointerover');
	assert.equal(linked(page), 0);
});

test('Escape leaves the search or the key, then closes the window', () => {
	const page = openPage(snapshot());
	page.fire(page.document.body, 'keydown', { key: 'Enter' });
	assert.deepEqual(page.take(), []);
	page.type('search', 'swipe');
	assert.equal(page.all('#entries li').length, 1);
	page.escape();
	assert.equal(page.byId('search').value, '');
	assert.equal(page.all('#entries li').length, 12);
	assert.equal(page.focused(), 'list-title');
	page.press('CapsLock');
	page.escape();
	assert.equal(title(page), 'keyboard_map.list');
	assert.deepEqual(page.take(), []);
	page.escape();
	assert.deepEqual(page.take(), [{ action: 'close' }]);
});

test('a choice of a setting is not one Escape leaves', () => {
	const page = openPage(snapshot({ rows: ROWS.slice(1, 2) }));
	page.click(entry(page, 'entry-1'));
	page.escape();
	assert.deepEqual(page.take(), [{ action: 'close' }]);
});
