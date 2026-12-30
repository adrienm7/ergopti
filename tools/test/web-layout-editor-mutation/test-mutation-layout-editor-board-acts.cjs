// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-board-acts.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, What the Board's Keys Take and Show
 * DESCRIPTION:
 * Pasting on one operating system, the keys a chord leaves to the browser,
 * picking a key to act as, the heat colors of the analysis and what a key says
 * in the shortcut view.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const BASE = layer('base', [], 'KeyA = { text = "a" }, KeyB = { text = "b" }');

const button = (page, code) => page.get(`#le-board [data-code="${code}"] .keyviz-button`);
const overrides = (page) => page.doc().layers[0].platform_keys;

// The page mounted again, keeping the function the analysis colors the keys with.
const CAPTURE = `
	const create = LAYOUT_ANALYSIS_PANEL.create;
	LAYOUT_ANALYSIS_PANEL.create = (options) => {
		const panel = create(options);
		panel.onHeat = (paint) => { window.__paint = paint; };
		return panel;
	};
	document.getElementById('layout-editor').replaceChildren();
	LayoutEditorPage.mount(document.getElementById('layout-editor'), {});
`;

// ====================================
// ======= 1/ Keys and chords =========
// ====================================

test('a paste while one system is shown writes that system’s key only', async () => {
	const page = await openSource(BASE);
	page.click(button(page, 'KeyA'));
	page.press(button(page, 'KeyA'), 'c', { ctrl: true });
	page.choose('#le-scope', 'linux');
	page.press(button(page, 'KeyB'), 'v', { ctrl: true });
	assert.deepEqual(page.doc().layers[0].keys.KeyB, { text: 'b' });
	assert.deepEqual(overrides(page), { linux: { KeyB: { text: 'a' } } });
});

test('a character dropped while one system is shown writes that system’s key only', async () => {
	const page = await openSource(BASE);
	page.choose('#le-scope', 'linux');
	button(page, 'KeyB').ondrop({
		target: button(page, 'KeyB'),
		dataTransfer: { getData: () => '€' },
		preventDefault() {}
	});
	assert.deepEqual(page.doc().layers[0].keys.KeyB, { text: 'b' });
	assert.deepEqual(overrides(page), { linux: { KeyB: { text: '€' } } });
});

test('a letter without Ctrl, or another chord, is left to the browser', async () => {
	const page = await openSource(BASE);
	assert.equal(page.press(button(page, 'KeyA'), 'c').defaultPrevented, false);
	page.press(button(page, 'KeyA'), 'c', { ctrl: true });
	assert.equal(page.press(button(page, 'KeyB'), 'x', { ctrl: true }).defaultPrevented, false);
	assert.deepEqual(page.doc().layers[0].keys.KeyB, { text: 'b' });
	// A chord on the board between its keys is nobody's.
	const between = page.press('#le-board', 'c', { ctrl: true });
	assert.equal(between.defaultPrevented, false);
});

test('picking the key itself keeps what it already acts as', async () => {
	const page = await openSource(BASE);
	page.click('#le-shortcut-view');
	await page.selectKey('KeyB');
	page.choose('#le-shortcut-key', 'KeyA');
	page.click('#le-shortcut-key-pick');
	await page.selectKey('KeyB');
	assert.deepEqual(page.doc().keys, { KeyB: { shortcut_key: 'KeyA' } });
});

test('hovering or focusing a key that types nothing is quiet', async () => {
	const page = await openSource(BASE);
	const errors = page.env.console.length;
	button(page, 'KeyZ').onpointerover({ target: button(page, 'KeyZ') });
	page.fire(button(page, 'KeyZ'), 'focusin');
	page.fire('#le-board', 'focusin');
	assert.equal(page.env.console.length, errors);
});

// ================================
// ======= 2/ Heat colors =========
// ================================

async function painted() {
	const page = await boot();
	page.run(CAPTURE);
	await page.settle();
	page.paint = async (values, max) => {
		const titles = Object.fromEntries(Object.keys(values).map((code) => [code, 'cost']));
		page.window.__heat = { values, titles, max };
		page.run('__paint(__heat)');
		await page.settle();
	};
	return page;
}

test('each key takes the color of its share of the costliest one', async () => {
	const styles = async (value, max) => {
		const page = await painted();
		await page.paint({ KeyA: value }, max);
		return page.get('#le-board [data-code="KeyA"]').getAttribute('style');
	};
	const whole = await styles(1, 1);
	const half = await styles(1, 2);
	const none = await styles(0, 2);
	assert.notEqual(whole, half);
	assert.notEqual(half, none);
	assert.equal(await styles(2, 2), whole);
	// Nothing costs anything: every key takes the lowest color.
	assert.equal(await styles(0, 0), none);
});

test('the shortcut view shows no color of the analysis', async () => {
	const page = await boot();
	page.run(CAPTURE);
	page.run("__paint({ values: { KeyA: 1 }, max: 1, titles: { KeyA: 'costly' } })");
	assert.match(button(page, 'KeyA').getAttribute('aria-label'), /costly/);
	page.click('#le-shortcut-view');
	assert.doesNotMatch(button(page, 'KeyA').getAttribute('aria-label'), /costly/);
});

test('the key focused keeps the board’s Tab stop when the colors arrive', async () => {
	const page = await painted();
	page.fire(button(page, 'KeyS'), 'focusin');
	page.fire('#le-board', 'focusin');
	await page.paint({ KeyA: 1 }, 1);
	assert.equal(button(page, 'KeyS').getAttribute('tabindex'), '0');
});

// ====================================
// ======= 3/ The shortcut view =======
// ====================================

test('a key with two overrides shows both, and says them in one sentence', async () => {
	const page = await openSource(
		BASE +
			'[[shortcuts]]\nkey = "KeyB"\nmodifiers = ["control"]\nsend_key = "KeyA"\nsend_modifiers = ["alt"]\n' +
			'[[shortcuts]]\nkey = "KeyB"\nmodifiers = ["meta"]\nsend_key = "KeyA"\nsend_modifiers = ["shift"]\n'
	);
	page.click('#le-shortcut-view');
	const key = page.get('#le-board [data-code="KeyB"]');
	assert.ok(key.textContent.includes(' · → '), key.textContent);
	const name = button(page, 'KeyB').getAttribute('aria-label');
	assert.ok(!name.includes('\n'), name);
	assert.match(name, /→ .*a, .*→ /);
});

test('a key that holds a layer says so', async () => {
	const page = await openSource(
		'[[modifiers]]\nid = "mod3"\nmode = "held"\nkeys = ["CapsLock"]\n' +
			BASE +
			layer('mod3', ['mod3'], 'KeyA = { text = "x" }')
	);
	page.click('#le-layerbar [data-layer="mod3"]');
	const key = page.get('#le-board [data-code="CapsLock"]');
	assert.ok(key.textContent.includes(page.t('layout_editor.board.hold')), key.textContent);
});
