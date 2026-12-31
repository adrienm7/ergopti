// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-L3800-tap-hold.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Tap and Hold, and the Key Panel
 * DESCRIPTION:
 * The « Tap and hold » group of the key panel: what it opens on, what
 * « Apply » writes and « Remove » takes back. Then the panel itself: the order
 * of its groups, the ones left unfolded, and what it says with no key or with a
 * layout kept as imported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { outline, onKey, undoStep } = require('../lib/mutation-l3800-panels.cjs');

const GROUP = '#le-group-tap_hold';

async function tapHold(code = 'KeyA') {
	const page = await onKey(code);
	page.click(`${GROUP} > summary`);
	return page;
}

const written = (page) => plain(page.doc().tap_holds || []);
const holds = (page) =>
	['#le-tap-text', '#le-hold', '#le-threshold'].map((id) => page.get(id).value);

function apply(page, hold, threshold, text = '') {
	page.type('#le-tap-text', text);
	page.choose('#le-hold', hold);
	page.type('#le-threshold', threshold);
	page.click('#le-tap-hold-apply');
}

// =================================
// ======= 1/ Tap and hold =========
// =================================

test('a key with no tap-hold opens on an empty form', async () => {
	const page = await tapHold();
	const [name, summary, text, hold, threshold, button, ...more] = outline(page.get(GROUP));
	assert.equal(name, 'details class=le-group id=le-group-tap_hold open=');
	assert.deepEqual(summary, ['summary', 'Tap and hold']);
	assert.deepEqual(text, [
		'label class=le-field',
		'Tap types (empty: the key itself)',
		['input type=text id=le-tap-text holds:']
	]);
	assert.deepEqual(hold.slice(0, 2), ['label class=le-field', 'Hold gives']);
	assert.deepEqual(hold[2], [
		'select id=le-hold holds:layer:base',
		['option value=layer:base', 'the layer base'],
		['option value=layer:caps_lock', 'the layer caps_lock'],
		'… 13 in all',
		['option value=modifier:kana', 'the modifier kana']
	]);
	assert.deepEqual(threshold, [
		'label class=le-field',
		'Hold threshold (ms)',
		['input type=number id=le-threshold min=1 max=10000 step=10 holds:']
	]);
	assert.deepEqual(button, ['button type=button id=le-tap-hold-apply', 'Apply']);
	assert.deepEqual(more, []);
});

test('« Apply » writes a layer held, the key itself tapped, and shows them', async () => {
	const page = await tapHold();
	apply(page, 'layer:shift', '180');
	assert.deepEqual(written(page), [
		{ key: 'KeyA', tap: { key: 'KeyA' }, threshold_ms: 180, hold_layer: 'shift' }
	]);
	assert.deepEqual(holds(page), ['', 'layer:shift', '180']);
	assert.equal(undoStep(page), 'change the tap-hold of key a');
	assert.deepEqual(outline(page.get('#le-tap-hold-remove')), [
		'button type=button class=danger id=le-tap-hold-remove',
		'Remove'
	]);
});

test('« Apply » writes a modifier held and a text tapped, and shows them', async () => {
	const page = await tapHold();
	apply(page, 'modifier:control', '150', 'ab');
	assert.deepEqual(written(page), [
		{ key: 'KeyA', tap: { text: 'ab' }, threshold_ms: 150, hold_modifier: 'control' }
	]);
	assert.deepEqual(holds(page), ['ab', 'modifier:control', '150']);
});

test('each key shows its own tap-hold', async () => {
	const page = await tapHold();
	apply(page, 'layer:alt', '150', 'x');
	await page.selectKey('KeyS');
	assert.deepEqual(holds(page), ['', 'layer:base', '']);
	assert.equal(page.$('#le-tap-hold-remove'), null);
});

test('a threshold out of range is refused and nothing is written', async () => {
	const page = await tapHold();
	const before = page.source();
	apply(page, 'layer:shift', '0');
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'Enter a whole number of milliseconds from 1 to 10000.'
	});
	assert.equal(page.source(), before);
});

test('« Remove » takes the tap-hold back, as one step', async () => {
	const page = await tapHold();
	apply(page, 'layer:shift', '150');
	page.click('#le-tap-hold-remove');
	assert.deepEqual(written(page), []);
	assert.equal(undoStep(page), 'change the tap-hold of key a');
	assert.equal(page.$('#le-tap-hold-remove'), null);
});

// ===============================
// ======= 2/ The panel ==========
// ===============================

const parts = (page) =>
	outline(page.get('.le-inspector'))
		.slice(1)
		.map(([head]) => head.replace(/ open=$/, ''));

test('with no key chosen the panel asks for one', async () => {
	const page = await boot();
	assert.deepEqual(outline(page.get('.le-inspector')), [
		'section class=le-inspector',
		['p class=le-note', 'Click a key to edit it.']
	]);
});

test('the panel names the key, then its groups, the mapping first', async () => {
	const page = await onKey('KeyA');
	const [name, title] = outline(page.get('.le-inspector'));
	assert.equal(name, 'section class=le-inspector id=le-inspector');
	assert.deepEqual(title, ['h2', 'a']);
	const found = parts(page);
	assert.equal(found.length, 6);
	assert.deepEqual(found.slice(2), [
		'details class=le-group id=le-group-key',
		'details class=le-group id=le-group-remap',
		'details class=le-group id=le-group-shortcuts',
		'details class=le-group id=le-group-tap_hold'
	]);
});

test('in the shortcut view the shortcuts come first and no mapping is edited', async () => {
	const page = await boot();
	page.click('#le-shortcut-view');
	await page.selectKey('KeyA');
	assert.deepEqual(parts(page), [
		'h2',
		'section class=le-group id=le-group-shortcuts',
		'details class=le-group id=le-group-key',
		'details class=le-group id=le-group-remap',
		'details class=le-group id=le-group-tap_hold'
	]);
	assert.equal(page.$('#le-kind'), null);
});

test('a group unfolded stays so on another key, and folded once closed', async () => {
	const page = await onKey('KeyA');
	const open = () => page.$$('.le-inspector details[open]').map((node) => node.id);
	assert.deepEqual(open(), []);
	page.click(`${GROUP} > summary`);
	await page.selectKey('KeyS');
	assert.deepEqual(open(), ['le-group-tap_hold']);
	page.click(`${GROUP} > summary`);
	await page.selectKey('KeyA');
	assert.deepEqual(open(), []);
});

test('a layout kept as imported only says so', async () => {
	const page = await boot();
	const text = page.run(
		"LayoutSourceIO.keylayoutFile(LayoutSourceIO.create('k', 'K'), 'iso').text"
	);
	await page.openFile('k.keylayout', text);
	await page.selectKey('KeyA');
	assert.deepEqual(outline(page.get('.le-inspector')), [
		'section class=le-inspector',
		['p class=le-note', page.t('layout_editor.preserved_note')]
	]);
});
