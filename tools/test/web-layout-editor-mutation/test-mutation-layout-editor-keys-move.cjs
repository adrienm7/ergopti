// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-keys-move.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Moving and Emptying Keys
 * DESCRIPTION:
 * A key dragged onto another, a best move of the analysis applied, and the
 * « Layers » tool: add a layer, move or copy its keys, remove it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const keys = require('../lib/mutation-layout-editor-keys.cjs');

const { onKey, mapping, undoStep, choices } = keys;

/** Drags one board key onto another with the pointer, as keyviz reads it. */
function drag(page, from, to, held = {}) {
	const key = (code) => page.get(`#le-board [data-code="${code}"]`);
	page.document.elementFromPoint = () => key(to);
	const start = { button: 0, clientX: 0, clientY: 0 };
	const end = { clientX: 100, clientY: 100 };
	page.fire(key(from).querySelector('.keyviz-button'), 'pointerdown', start);
	page.fire(key(to), 'pointermove', end);
	page.fire(key(to), 'pointerup', { ...end, ...held });
}

const pair = (page, layer = 'base') => [mapping(page, 'KeyB', layer), mapping(page, 'KeyC', layer)];

// ===============================
// ======= 1/ Dragging ===========
// ===============================

test('a key dragged onto another swaps the two on the layer shown', async () => {
	const page = await boot();
	drag(page, 'KeyB', 'KeyC');
	assert.deepEqual(pair(page), [{ text: 'j' }, { text: 'k' }]);
	assert.deepEqual(pair(page, 'shift'), [{ text: 'K' }, { text: 'J' }]);
	assert.equal(undoStep(page), 'move k ↔ j');
});

test('Ctrl or Alt held on the drop copies the key instead', async () => {
	for (const held of [{ ctrlKey: true }, { altKey: true }]) {
		const page = await boot();
		drag(page, 'KeyB', 'KeyC', held);
		assert.deepEqual(pair(page), [{ text: 'k' }, { text: 'k' }]);
		assert.equal(undoStep(page), 'move k → j');
	}
});

test('the shortcut view moves no key', async () => {
	const page = await boot();
	page.click('#le-shortcut-view');
	drag(page, 'KeyB', 'KeyC');
	assert.equal(page.get('#le-undo').disabled, true);
});

test('a key that types nothing is named by the key in a move', async () => {
	const page = await boot();
	drag(page, 'Tab', 'KeyB');
	assert.equal(mapping(page, 'KeyB'), undefined);
	assert.deepEqual(mapping(page, 'Tab'), { text: 'k' });
	assert.equal(undoStep(page), 'move Tab ↔ k');
});

// =================================
// ======= 2/ Best moves ===========
// =================================

/** A page with the analysis unfolded and its best moves ranked. */
async function ranked() {
	const page = await boot({ analysis: true });
	await page.advance(2000);
	page.click('.la-swaps-run');
	await page.until(() => page.$$('.la-swap-apply').length > 0);
	return page;
}

const textsOf = (page, codes, layer) => codes.map((code) => mapping(page, code, layer).text);

test('a best swap or cycle moves each key with its capital, as one step', async () => {
	const page = await ranked();
	const codesOf = (button) => button.getAttribute('data-codes').split(' ');
	const buttons = page.$$('.la-swap-apply');
	for (const size of [2, 3]) {
		const button = page.$$('.la-swap-apply').find((each) => codesOf(each).length === size);
		assert.ok(button, `a move of ${size} keys, of ${buttons.length}`);
		const codes = codesOf(button);
		const before = textsOf(page, codes, 'base');
		const capitals = textsOf(page, codes, 'shift');
		page.click(button);
		// Each key's characters go to the next, the last one's to the first.
		const turned = (list) => [list.at(-1), ...list.slice(0, -1)];
		assert.deepEqual(textsOf(page, codes, 'base'), turned(before));
		assert.deepEqual(textsOf(page, codes, 'shift'), turned(capitals));
		const joined = before.join(size === 2 ? ' ↔ ' : ' → ');
		assert.equal(undoStep(page), `move ${joined}`);
		page.click('#le-undo');
		assert.deepEqual(textsOf(page, codes, 'base'), before);
		await page.advance(2000);
		page.click('.la-swaps-run');
		await page.until(() => page.$$('.la-swap-apply').length > 0);
	}
});

// ===============================
// ======= 3/ Layers =============
// ===============================

async function layersTool(layer) {
	const page = await boot();
	if (layer) page.click(`#le-layerbar [data-layer="${layer}"]`);
	await page.openTool('layers');
	return page;
}

const layerOf = (page, id) => page.doc().layers.find((each) => each.id === id);

test('the tool moves every key of the layer shown to another', async () => {
	const page = await layersTool('alt');
	const moved = layerOf(page, 'alt').keys;
	const offered = choices(page, '#le-move-target').map(([id]) => id);
	assert.equal(offered.includes('alt'), false);
	assert.equal(page.get('#le-move-target').value, 'base');
	page.choose('#le-move-target', 'control');
	page.click('#le-move-layer');
	assert.deepEqual(layerOf(page, 'alt').keys, {});
	assert.deepEqual(layerOf(page, 'control').keys.KeyA, moved.KeyA);
	assert.equal(undoStep(page), 'move level alt');
});

test('« Copy » leaves the layer as it was', async () => {
	const page = await layersTool('alt');
	const copied = layerOf(page, 'alt').keys;
	page.choose('#le-move-target', 'control');
	page.click('#le-copy-layer');
	assert.deepEqual(layerOf(page, 'alt').keys, copied);
	assert.deepEqual(layerOf(page, 'control').keys.KeyA, copied.KeyA);
});

test('a layer is removed and the base one shown, but never the base', async () => {
	const base = await layersTool();
	assert.equal(base.$('#le-layer-remove'), null);
	const page = await layersTool('control');
	assert.equal(page.text('#le-layer-remove'), 'Remove the layer control');
	page.click('#le-layer-remove');
	assert.equal(layerOf(page, 'control'), undefined);
	assert.equal(undoStep(page), 'remove level control');
	const shown = page.get('#le-layerbar [data-layer="base"]');
	assert.equal(shown.getAttribute('aria-selected'), 'true');
});

test('a new layer takes the id typed and the modifiers ticked, then is shown', async () => {
	const page = await layersTool();
	page.type('#le-layer-id', ' kana_layer ');
	page.check('#le-layer-required input[value="kana"]', true);
	page.click('#le-layer-add');
	assert.deepEqual(layerOf(page, 'kana_layer').required, ['kana']);
	assert.equal(undoStep(page), 'add level kana_layer');
	const shown = page.get('#le-layerbar [data-layer="kana_layer"]');
	assert.equal(shown.getAttribute('aria-selected'), 'true');
});

test('a refused layer keeps the one shown', async () => {
	const page = await layersTool('alt');
	page.type('#le-layer-id', '');
	page.click('#le-layer-add');
	assert.equal(page.message().kind, 'error');
	const shown = page.get('#le-layerbar [data-layer="alt"]');
	assert.equal(shown.getAttribute('aria-selected'), 'true');
});

test('a swap on one system writes that system’s keys alone', async () => {
	const page = await onKey('KeyB');
	page.choose('#le-scope', 'linux');
	page.choose('#le-swap-target', 'KeyC');
	page.click('#le-swap');
	assert.deepEqual(pair(page), [{ text: 'k' }, { text: 'j' }]);
	assert.deepEqual(mapping(page, 'KeyB', 'base', 'linux'), { text: 'j' });
	assert.deepEqual(mapping(page, 'KeyC', 'base', 'linux'), { text: 'k' });
});
