// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-keys-navigation.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Keyboard Navigation
 * DESCRIPTION:
 * The layer bar and the tool tabs driven by the keyboard, the levels a layout
 * lacks, and where the focus is once the page has drawn itself again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { onKey, undoStep, texts, choices } = require('../lib/mutation-layout-editor-keys.cjs');

const LEVELS = '#le-layerbar .le-segmented [role="tab"]';
const OTHERS = '#le-layerbar .le-other-layers [role="tab"]';

const selected = (page, list) =>
	page.$$(list).map((tab) => [tab.getAttribute('aria-selected'), tab.tabIndex]);

/** The data-layer of the focused tab. */
const focused = (page) => page.active.getAttribute('data-layer');

// ===============================
// ======= 1/ The layer bar ======
// ===============================

test('the four levels come first, the other layers in a second list', async () => {
	const page = await boot();
	assert.deepEqual(texts(page, LEVELS), ['Base', 'Shift', 'AltGr', 'Shift + AltGr']);
	assert.deepEqual(texts(page, OTHERS), ['Caps Lock', 'Shift + Caps Lock', 'Ctrl']);
	assert.deepEqual(
		page.$$(LEVELS).map((tab) => [tab.getAttribute('data-layer'), tab.getAttribute('title')]),
		[
			['base', 'No modifier'],
			['shift', 'shift'],
			['alt', 'alt'],
			['shift_alt', 'alt+shift']
		]
	);
	assert.deepEqual(
		page.$$(OTHERS).map((tab) => tab.getAttribute('title')),
		['caps_lock (caps_lock)', 'shift_caps_lock (shift+caps_lock)', 'control (control)']
	);
});

test('each list has one Tab stop: the chosen layer, else its first', async () => {
	const page = await boot();
	assert.deepEqual(selected(page, LEVELS), [
		['true', 0],
		['false', -1],
		['false', -1],
		['false', -1]
	]);
	assert.deepEqual(selected(page, OTHERS), [
		['false', 0],
		['false', -1],
		['false', -1]
	]);
	page.click('#le-layerbar [data-layer="control"]');
	assert.deepEqual(selected(page, OTHERS), [
		['false', -1],
		['false', -1],
		['true', 0]
	]);
	assert.equal(
		page.get('#le-layerbar [data-layer="control"]').getAttribute('class'),
		'le-tab active'
	);
	assert.equal(page.get('#le-layerbar [data-layer="base"]').getAttribute('class'), 'le-tab');
});

test('the arrows, Home and End choose a layer and keep the focus on it', async () => {
	const page = await boot();
	page.click('#le-layerbar [data-layer="base"]');
	const steps = [
		['ArrowRight', 'shift'],
		['ArrowRight', 'alt'],
		['ArrowLeft', 'shift'],
		['End', 'shift_alt'],
		['ArrowRight', 'base'],
		['ArrowLeft', 'shift_alt'],
		['Home', 'base']
	];
	for (const [key, layer] of steps) {
		assert.equal(page.press(null, key).defaultPrevented, true, key);
		assert.equal(focused(page), layer, key);
		assert.equal(page.active.getAttribute('aria-selected'), 'true', key);
	}
});

test('another key, or an arrow with a modifier, does not move the focus', async () => {
	const page = await boot();
	page.click('#le-layerbar [data-layer="base"]');
	for (const [key, mods] of [
		['ArrowDown', {}],
		['a', {}],
		['ArrowRight', { alt: true }],
		['ArrowRight', { ctrl: true }],
		['ArrowRight', { meta: true }],
		['ArrowRight', { shift: true }]
	]) {
		const label = `${key} ${JSON.stringify(mods)}`;
		assert.equal(page.press(null, key, mods).defaultPrevented, false, label);
		assert.equal(focused(page), 'base', label);
	}
});

test('a level the layout lacks is added by its button, then shown', async () => {
	const page = await boot();
	await page.startFrom('blank');
	assert.deepEqual(texts(page, LEVELS), ['Base']);
	const missing = page.get('#le-layerbar [data-level="altgr"]');
	assert.equal(missing.textContent, '+ AltGr');
	assert.equal(missing.getAttribute('title'), 'Add the AltGr layer to this layout');
	assert.equal(missing.getAttribute('aria-label'), 'Add the AltGr layer to this layout');
	page.click(missing);
	assert.deepEqual(page.doc().layers.at(-1).required, ['alt']);
	assert.equal(page.doc().layers.at(-1).id, 'altgr');
	assert.equal(undoStep(page), 'add level AltGr');
	assert.deepEqual(texts(page, LEVELS), ['Base', 'AltGr']);
	assert.equal(page.get('#le-layerbar [data-layer="altgr"]').getAttribute('aria-selected'), 'true');
});

// ====================================
// ======= 2/ The shortcut view =======
// ====================================

test('« Shortcuts » is a toggle that leaves no layer chosen', async () => {
	const page = await onKey('KeyA');
	assert.equal(page.get('#le-shortcut-view').getAttribute('aria-pressed'), 'false');
	page.click('#le-shortcut-view');
	assert.equal(page.get('#le-shortcut-view').getAttribute('aria-pressed'), 'true');
	assert.equal(
		page.get('#le-shortcut-view').getAttribute('class'),
		'le-tab le-shortcut-tab active'
	);
	assert.equal(page.$$(`${LEVELS}[aria-selected="true"]`).length, 0);
	assert.equal(page.$('#le-kind'), null);
	page.click('#le-layerbar [data-layer="shift"]');
	assert.equal(page.get('#le-shortcut-view').getAttribute('class'), 'le-tab le-shortcut-tab');
	assert.equal(page.text('#le-inspector h3'), 'On the layer shift (Every OS)');
});

test('the shortcut view neither pastes nor drops on a key', async () => {
	const page = await onKey('KeyB');
	page.click('#le-copy');
	page.click('#le-shortcut-view');
	const button = () => page.get('#le-board [data-code="KeyC"] .keyviz-button');
	assert.equal(page.press(button(), 'v', { ctrl: true }).defaultPrevented, false);
	button().ondrop({
		target: button(),
		dataTransfer: { getData: () => '€' },
		preventDefault() {}
	});
	assert.deepEqual(page.doc().layers[0].keys.KeyC, { text: 'j' });
});

// ================================
// ======= 3/ The tools ===========
// ================================

test('the tool tabs have one Tab stop and the arrows open the next panel', async () => {
	const page = await boot();
	const stops = () => page.$$('.le-tool-tab').map((tab) => tab.getAttribute('tabindex'));
	assert.deepEqual(stops(), ['0', ...Array(10).fill('-1')]);
	page.click('#le-tool-tab-details');
	page.press(null, 'ArrowRight');
	assert.equal(page.active.getAttribute('id'), 'le-tool-tab-versions');
	assert.equal(page.get('#le-tool-panel').getAttribute('aria-labelledby'), 'le-tool-tab-versions');
	page.press(null, 'End');
	assert.equal(page.active.getAttribute('id'), 'le-tool-tab-help');
	page.press(null, 'ArrowRight');
	assert.equal(page.active.getAttribute('id'), 'le-tool-tab-details');
});

test('« Manage layers… » opens the Layers tool', async () => {
	const page = await boot();
	page.click('#le-manage-layers');
	assert.equal(page.get('#le-tool-tab-layers').getAttribute('aria-selected'), 'true');
	assert.equal(page.get('#le-tool-tab-layers').getAttribute('class'), 'le-tool-tab active');
});

// ================================
// ======= 4/ The board ===========
// ================================

test('a key chosen with Enter keeps the focus, and is the board’s Tab stop', async () => {
	const page = await boot();
	page.get('#le-board [data-code="KeyS"] .keyviz-button').focus();
	page.press(null, 'Enter');
	await page.settle();
	assert.equal(page.text('#le-inspector h2'), 'i');
	assert.equal(page.active.closest('[data-code]').getAttribute('data-code'), 'KeyS');
	page.choose('#le-scope', 'linux');
	assert.deepEqual(
		page
			.$$('#le-board .keyviz-button[tabindex="0"]')
			.map((button) => button.closest('[data-code]').getAttribute('data-code')),
		['KeyS']
	);
});

test('the board, keyboard form and size are chosen by their lists', async () => {
	const page = await boot();
	assert.deepEqual(
		choices(page, '#le-board-form').map(([value]) => value),
		['iso', 'ansi', 'jis', 'abnt', 'apple_iso', 'apple_ansi', 'ergodox']
	);
	assert.deepEqual(choices(page, '#le-scope'), [
		['', 'Every OS'],
		['windows', 'Windows only'],
		['macos', 'macOS only'],
		['linux', 'Linux only']
	]);
	assert.equal(page.$$('#le-board [data-code="IntlBackslash"]').length, 1);
	page.choose('#le-board-form', 'ansi');
	assert.equal(page.get('#le-board-form').value, 'ansi');
	assert.equal(page.$$('#le-board [data-code="IntlBackslash"]').length, 0);
	page.choose('#le-board-format', '60');
	assert.equal(page.get('#le-board-format').value, '60');
});

test('the table of the layout is built once unfolded', async () => {
	const page = await boot();
	assert.equal(page.$('#le-board-table table'), null);
	page.click('#le-board-table summary');
	await page.settle();
	const headers = texts(page, '#le-board-table th[scope="col"]');
	assert.equal(headers.length, 8);
	assert.deepEqual(
		[0, 2, 3, 4, 5].map((column) => headers[column]),
		['Key', 'Caps Lock', 'Shift', 'Shift + Caps Lock', 'Ctrl']
	);
	assert.equal(page.$$('#le-board-table tbody tr').length, 65);
});
