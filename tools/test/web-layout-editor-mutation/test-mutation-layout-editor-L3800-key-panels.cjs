// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-L3800-key-panels.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — The Panels of a Chosen Key
 * DESCRIPTION:
 * What « Swap », « Locate », the Unicode palette, the key properties and the
 * remapping are made of: their landmarks, labels, lists, names and words, as a
 * screen reader and the stylesheet meet them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { onKey, choices } = require('../lib/mutation-layout-editor-keys.cjs');
const { outline } = require('../lib/mutation-l3800-outline.cjs');

const shown = (page, selector, closed = ['select']) => outline(page.get(selector), closed);

const LOCATE = [
	'search class=le-inline le-locate aria-label=Locate',
	'  input type=text id=le-locate size=8 placeholder=é or U+00E9 aria-label=é or U+00E9',
	'  button type=button id=le-locate-run "Locate"',
	'  ul class=le-list id=le-locate-results'
];

test('« Swap » is a labeled list of keys and its button', async () => {
	const page = await onKey('KeyA');
	assert.deepEqual(shown(page, '.le-swap'), [
		'p class=le-inline le-swap',
		'  label for=le-swap-target "Swap with the key"',
		'  select id=le-swap-target',
		'  button type=button id=le-swap "Swap"'
	]);
});

test('« Locate » is a search landmark whose answer is a list', async () => {
	const page = await onKey('KeyA');
	assert.deepEqual(shown(page, '.le-locate'), LOCATE);
	page.type('#le-locate', 'a');
	page.click('#le-locate-run');
	assert.deepEqual(shown(page, '.le-locate'), [
		...LOCATE,
		'    li "base · a"',
		'    li "shift_caps_lock · a"',
		'    li "control · a"'
	]);
});

test('the palette is a fold of a block list, two searches, a code point and a grid', async () => {
	const page = await onKey('KeyA');
	assert.deepEqual(shown(page, '.le-palette', ['select', 'ul', 'search']), [
		'details class=le-palette',
		'  summary "Unicode palette"',
		'  select id=le-palette-block',
		'  search class=le-inline le-locate aria-label=Locate',
		'  input type=text id=le-codepoint placeholder=U+00E9 size=8',
		'  button type=button "Insert"',
		'  ul class=le-palette-grid id=le-palette',
		'  search class=le-name-search aria-label=Search'
	]);
	assert.deepEqual(outline(page.get('#le-palette li')), [
		'li',
		'  button type=button class=le-glyph title=U+00A1 draggable=true "¡"'
	]);
});

test('the key properties are labeled fields, and each layer list names the layers', async () => {
	const page = await onKey('KeyA');
	assert.deepEqual(shown(page, '#le-group-key'), [
		'details class=le-group id=le-group-key',
		'  summary "Key properties"',
		'  label class=le-field "Caps Lock"',
		'    select id=le-caps',
		'  label class=le-field "Caps Lock layer"',
		'    select id=le-caps-layer',
		'  label class=le-field "Caps Lock + Shift layer"',
		'    select id=le-caps-shift-layer',
		'  label class=le-field "Key name"',
		'    input type=text id=le-key-name',
		'  label class=le-check "Caps Lock also applies with AltGr"',
		'    input type=checkbox id=le-caps-altgr',
		'  label class=le-field "Windows virtual key (0 to 255)"',
		'    input type=number id=le-virtual-key min=0 max=255',
		'  button type=button id=le-key-apply "Apply"'
	]);
	const ids = page.doc().layers.map((layer) => [layer.id, layer.id]);
	assert.deepEqual(choices(page, '#le-caps-layer'), ids);
	assert.deepEqual(choices(page, '#le-caps-shift-layer'), ids);
});

test('the remapping is one list of targets under its title', async () => {
	const page = await onKey('KeyA');
	assert.deepEqual(shown(page, '#le-group-remap'), [
		'details class=le-group id=le-group-remap',
		'  summary "Physical remapping"',
		'  select id=le-remap'
	]);
	const [, , ...targets] = choices(page, '#le-remap');
	assert.equal(
		targets.some(([code]) => code === 'KeyA'),
		false
	);
	assert.deepEqual(
		targets.find(([code]) => code === 'KeyB'),
		['KeyB', 'k']
	);
});

test('the score names the swap that changed it', async () => {
	const page = await onKey('KeyB', { analysis: true });
	await page.advance(2000);
	page.choose('#le-swap-target', 'KeyC');
	page.click('#le-swap');
	await page.advance(5000);
	assert.match(page.text('#le-score-chip .le-score-change'), /after k ↔ j · /);
});
