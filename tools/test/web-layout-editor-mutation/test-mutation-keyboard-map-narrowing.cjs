// tools/test/web-layout-editor-mutation/test-mutation-keyboard-map-narrowing.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Narrowing
 * DESCRIPTION:
 * What « My keyboard » (script.js) keeps of the layer and the modifiers chosen,
 * when its narrowing bar shows, its filters and a storage it cannot read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadPage, openPage } = require('../lib/mutation-keyboard-map-page.cjs');
const { row, snapshot } = require('../lib/mutation-keyboard-map-snapshot.cjs');

const ROWS = [
	row('key', ['KeyK'], { action: 'copy' }),
	row('layer', ['KeyQ'], { layer: 'nav', binding: 'arrow_up' }),
	row('layer', ['KeyW'], { layer: 'num', binding: 'arrow_up' }),
	row('shortcut', ['KeyE'], { modifiers: ['ctrl'], action: 'copy' }),
	row('shortcut', ['KeyR'], { modifiers: ['ctrl'], action: 'paste' }),
	row('shortcut', ['KeyT'], { modifiers: ['alt'], action: 'find' })
];
const open = () => openPage(snapshot({ rows: ROWS }));
const chosen = (page) => page.find('#narrow input:checked').value;
const press = (page, effect) =>
	page.click(
		page
			.all('#entries li')
			.map((line) => line.children[0])
			.find((node) => node.querySelector('strong').textContent === effect)
	);

test('the narrowing bar is empty on the whole view, shown for layers and shortcuts', () => {
	const page = open();
	assert.equal(page.byId('narrow').hidden, true);
	assert.equal(page.byId('narrow').children.length, 0);
	page.choose('view-layers');
	assert.equal(page.byId('narrow').hidden, false);
	assert.equal(chosen(page), 'nav');
	page.choose('view-shortcuts');
	assert.equal(page.byId('narrow').hidden, false);
	assert.equal(chosen(page), 'ctrl');
	page.choose('view-presses');
	assert.equal(page.byId('narrow').hidden, true);
});

test('choosing a setting of another view keeps the layer and the modifiers chosen', () => {
	const page = open();
	page.choose('view-layers');
	page.choose('layer-num');
	page.choose('view-shortcuts');
	page.choose('modifiers-alt');
	page.choose('view-all');
	press(page, 'Copy');
	assert.equal(page.find('#view input:checked').value, 'presses');
	page.choose('view-layers');
	assert.equal(chosen(page), 'num');
	page.choose('view-shortcuts');
	assert.equal(chosen(page), 'alt');
});

test('each kind is a list item whose button counts its settings in bold', () => {
	const page = open();
	const items = page.byId('kinds').children;
	assert.ok(items.length > 0);
	for (const item of items) {
		assert.equal(item.tag, 'li');
		const [button] = item.children;
		assert.equal(button.tag, 'button');
		const count = button.children.at(-1);
		assert.equal(count.tag, 'b');
		assert.match(count.textContent, /^\d+$/);
	}
});

test('a stored choice that cannot be read leaves the function row off', () => {
	const stored = { 'ergopti-keyboard-map': 'not json' };
	const page = loadPage({ stored });
	page.receive(snapshot());
	page.byId('form').value = 'iso';
	page.fire(page.byId('form'), 'change');
	assert.equal(stored['ergopti-keyboard-map'], '{"form":"iso","functionRow":false}');
});

test('with no layer to show, the note says no key holds one', () => {
	// A held key that opens no layer used to be named as the key of the missing one.
	const rows = [row('tap_hold', ['caps_lock'], { hold: true, action: 'copy' })];
	const page = openPage(snapshot({ levels: {}, rows }));
	page.choose('view-layers');
	assert.equal(page.byId('note').textContent, 'keyboard_map.note.layer_unheld');
});
