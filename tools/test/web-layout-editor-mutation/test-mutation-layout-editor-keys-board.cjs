// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-keys-board.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What the Keys Say
 * DESCRIPTION:
 * The drawn keyboard as its user reads it: each key's spoken name and tooltip,
 * the keys that hold a layer, the keys offered under the board, one system's
 * mappings and the Esc and F row.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const keys = require('../lib/mutation-layout-editor-keys.cjs');

const { onKey, mapping, applyMapping, texts } = keys;

const key = (page, code) => page.get(`#le-board [data-code="${code}"]`);
const classes = (page, code) => key(page, code).getAttribute('class').split(' ');
const spoken = (page, code) =>
	key(page, code).querySelector('.keyviz-button').getAttribute('aria-label');
const tooltip = (page, code) => key(page, code).querySelector('title').textContent;
const chip = (page, code) => page.get(`.le-media button[data-code="${code}"]`);

/** A layer « nav », held by Caps Lock and Mute through a new modifier, shown. */
async function navLayer() {
	const page = await boot();
	await page.openTool('modifiers');
	page.type('#le-mod-id', 'nav');
	page.type('#le-mod-keys', 'CapsLock, AudioVolumeMute');
	page.click('#le-mod-add');
	await page.openTool('layers');
	page.type('#le-layer-id', 'nav');
	page.check('#le-layer-required input[value="nav"]', true);
	page.click('#le-layer-add');
	return page;
}

// ===============================
// ======= 1/ Spoken names =======
// ===============================

test('a key says its character, its place, then what it does on each layer', async () => {
	const page = await boot();
	const name = spoken(page, 'KeyA');
	assert.match(name, /^a: row 3, key 2\. /);
	assert.match(name, /, Caps Lock A, /);
	assert.equal(tooltip(page, 'KeyA'), 'a: a');
	assert.equal(spoken(page, 'CapsLock').startsWith('Caps Lock: row 3, key 1'), true);
	assert.equal(tooltip(page, 'Tab'), 'Tab');
});

test('a dead key, an action, a chord and a disabled key are said in words', async () => {
	const page = await onKey('Tab');
	const said = (kind, fields) => {
		applyMapping(page, kind, fields);
		return spoken(page, 'Tab').split('. ')[1];
	};
	assert.equal(said('dead_key', { '#le-dead': 's2_currency' }), 'Base dead key s2_currency');
	assert.equal(said('action', { '#le-action': 'arrow_up' }), 'Base ↑ Arrow Up');
	assert.equal(said('key', { '#le-send-key': 'F1' }), 'Base F1');
	assert.equal(said('text', { '#le-text': 'ab' }), 'Base ab');
});

test('a disabled key is drawn crossed out and said disabled', async () => {
	const page = await onKey('Tab');
	applyMapping(page, 'disabled');
	assert.equal(spoken(page, 'Tab').endsWith('Base disabled'), true);
	assert.equal(tooltip(page, 'Tab'), 'Tab: ⊘');
	assert.equal(classes(page, 'Tab').includes('le-mapped'), true);
});

test('a dead key typing nothing alone is drawn with its name', async () => {
	const page = await boot();
	await page.openTool('dead_keys');
	page.type('#le-dead-id', 'silent');
	page.click('#le-dead-add');
	await page.selectKey('Tab');
	applyMapping(page, 'dead_key', { '#le-dead': 'silent' });
	assert.equal(tooltip(page, 'Tab'), 'Tab: silent');
	assert.equal(spoken(page, 'Tab').endsWith('Base dead key silent'), true);
});

// ====================================
// ======= 2/ Held and selected =======
// ====================================

test('the keys holding the layer shown say « Hold »', async () => {
	const page = await navLayer();
	assert.equal(classes(page, 'CapsLock').includes('le-held'), true);
	assert.equal(classes(page, 'KeyA').includes('le-held'), false);
	assert.equal(spoken(page, 'CapsLock'), 'Hold Caps Lock: row 3, key 1');
	assert.equal(
		page.text('#le-usual-note'),
		"The small letter in a key's corner is what the key usually types. The « Hold » key opens this layer."
	);
	assert.equal(chip(page, 'AudioVolumeMute').textContent, '♪× Mute Hold');
	page.click('#le-layerbar [data-layer="base"]');
	assert.equal(page.$('#le-usual-note'), null);
});

test('a key under the board is chosen by its button and says what it does', async () => {
	const page = await boot();
	assert.equal(chip(page, 'ArrowUp').textContent, ' ↑');
	assert.equal(chip(page, 'ArrowUp').getAttribute('class'), 'le-chip');
	page.click(chip(page, 'ArrowUp'));
	assert.equal(page.text('#le-inspector h2'), '↑');
	assert.equal(chip(page, 'ArrowUp').getAttribute('class'), 'le-chip selected');
	applyMapping(page, 'action', { '#le-action': 'arrow_up' });
	assert.equal(chip(page, 'ArrowUp').textContent, ' ↑ ↑ Arrow Up');
});

test('the chosen key is marked on the board', async () => {
	const page = await onKey('KeyB');
	assert.equal(classes(page, 'KeyB').includes('le-selected'), true);
	assert.equal(classes(page, 'KeyC').includes('le-selected'), false);
});

// ==================================
// ======= 3/ Systems and rows ======
// ==================================

test('a system’s own mapping is marked, and only under that system', async () => {
	const page = await boot({ host: { platform: 'windows' } });
	page.choose('#le-scope', 'windows');
	await page.selectKey('KeyB');
	page.check('#le-auto-case', false);
	applyMapping(page, 'text', { '#le-text': 'w' });
	assert.equal(classes(page, 'KeyB').includes('le-platform'), true);
	assert.equal(classes(page, 'KeyB').includes('le-mapped'), false);
	assert.equal(classes(page, 'KeyC').includes('le-mapped'), true);
	page.choose('#le-scope', 'linux');
	assert.equal(classes(page, 'KeyB').includes('le-mapped'), true);
});

test('from « Every OS », this computer’s own mapping is named by its system', async () => {
	const page = await boot({ host: { platform: 'windows' } });
	await page.selectKey('Tab');
	page.choose('#le-scope', 'windows');
	page.check('#le-auto-case', false);
	applyMapping(page, 'text', { '#le-text': 'w' });
	page.choose('#le-scope', '');
	assert.equal(mapping(page, 'Tab'), undefined);
	assert.match(spoken(page, 'Tab'), /^w \(Windows only\): .*row 2, key 1/);
});

test('the Esc and F row is drawn once asked for, and hidden again', async () => {
	const page = await boot();
	assert.equal(page.get('#le-function-row').checked, false);
	assert.equal(page.$('#le-board [data-code="F1"]'), null);
	page.click('#le-function-row');
	assert.equal(page.get('#le-function-row').checked, true);
	assert.equal(spoken(page, 'F1').endsWith('row 1, key 2'), true);
	assert.equal(tooltip(page, 'F1'), 'F1');
	page.click('#le-function-row');
	assert.equal(page.$('#le-board [data-code="F1"]'), null);
});

test('the table names each key and says each layer’s output', async () => {
	const page = await boot();
	page.click('#le-board-table summary');
	await page.settle();
	const row = page
		.$$('#le-board-table tbody tr')
		.find((each) => each.children[0].textContent === 'a (row 3, key 2)');
	assert.ok(row);
	assert.deepEqual(Array.from(row.children, (cell) => cell.textContent).slice(1, 4), [
		'a',
		'A',
		'A'
	]);
	assert.equal(texts(page, '#le-board-table tbody th')[0], '$ (row 1, key 1)');
});
