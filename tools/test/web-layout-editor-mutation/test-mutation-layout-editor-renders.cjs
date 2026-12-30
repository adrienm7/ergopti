// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-renders.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What a Redraw Keeps
 * DESCRIPTION:
 * A redraw keeps the text being typed, the control focused and the choices made:
 * the dead key edited, the view shown, the format offered. A redraw asked for
 * during another one waits for its end.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource, key, output } = require('../lib/mutation-layout-editor-tools.cjs');

const BASE = layer('base', [], 'KeyA = { text = "a" }, KeyS = { text = ";" }');
const dead = (id, sign) =>
	`[[dead_keys]]\nid = "${id}"\nterminator = "${sign}"\nrules = [{ input = "a", text = "á" }]\n`;

// ====================================
// ======= 1/ Text and focus ==========
// ====================================

test('a name being typed is kept by a redraw, and its field is not focused again', async () => {
	const page = await openSource(BASE);
	await page.openTool('details');
	const field = page.get('#le-name');
	field.focus();
	field.value = 'Typed';
	// A browser fires « change » when an edited field loses the focus.
	field.addEventListener('blur', () => page.fire(field, 'change'), { once: true });
	page.editor.render();
	assert.equal(page.doc().layout.name, 'Typed');
	assert.equal(page.text('#le-doc-state'), 'Typed •');
	assert.equal(page.active, page.document.body);
});

test('each control without a name of its own keeps the focus through a redraw', async () => {
	const page = await openSource(BASE + layer('kana', ['kana'], '') + dead('acute', '´'));
	await page.openTool('dead_keys');
	page.click('#le-new');
	await page.settle();
	for (const selector of [
		'button[data-code="ArrowUp"]',
		'.le-layout-tab[data-tab="0"]',
		'[data-duplicate-tab="0"]',
		'[data-close-tab="0"]',
		'[data-layer="kana"]',
		'[data-level="altgr"]',
		'[data-dead="acute"]',
		'[data-start]'
	]) {
		const before = page.get(selector);
		before.focus();
		page.editor.render();
		assert.notEqual(page.get(selector), before, selector);
		assert.equal(page.active, page.get(selector), selector);
	}
});

test('a control focused during a redraw keeps the focus', async () => {
	const page = await openSource(BASE);
	page.get('#le-save').focus();
	const listen = () => page.get('#le-open').focus();
	page.get('#layout-editor').addEventListener('layout-editor:rendered', listen, { once: true });
	page.editor.render();
	assert.equal(page.active, page.get('#le-open'));
});

test('a redraw asked for during another one is drawn once that one is done', async () => {
	const page = await openSource(BASE);
	const said = [];
	page.get('#layout-editor').addEventListener('layout-editor:rendered', (event) => {
		said.push(`start ${event.detail.doc.layout.name}`);
		if (said.length === 1) page.editor.render();
		said.push('end');
	});
	page.editor.render();
	assert.deepEqual(said, ['start Bench', 'end', 'start Bench', 'end']);
});

// ====================================
// ======= 2/ Choices =================
// ====================================

test('a dead key refused leaves the one being edited chosen', async () => {
	const page = await openSource(BASE + dead('acute', '´') + dead('grave', '`'));
	await page.openTool('dead_keys');
	page.click('[data-dead="acute"]');
	page.type('#le-dead-id', 'not an id');
	page.type('#le-dead-terminator', '^');
	page.click('#le-dead-add');
	assert.equal(page.message().kind, 'error');
	assert.equal(page.get('[data-dead="acute"]').getAttribute('aria-current'), 'true');
});

test('a new rule chains to no dead key by itself, whatever their names', async () => {
	const page = await openSource(BASE + dead('mutated', '´') + dead('grave', '`'));
	await page.openTool('dead_keys');
	page.click('[data-dead="grave"]');
	assert.equal(page.get('#le-rule-next').value, '');
});

test('a dead key removed then brought back by Undo is not chosen', async () => {
	const page = await openSource(BASE + dead('acute', '´') + dead('grave', '`'));
	await page.openTool('dead_keys');
	page.click('[data-dead="acute"]');
	page.click('#le-dead-remove');
	assert.equal(page.$('[data-dead="acute"]'), null);
	page.click('#le-undo');
	assert.equal(page.get('[data-dead="acute"]').getAttribute('aria-current'), null);
});

test('removing a layer from the shortcut view shows the base layer', async () => {
	const page = await openSource(BASE + layer('shift', ['shift'], 'KeyA = { text = "A" }'));
	await page.openTool('layers');
	page.click('#le-layerbar [data-layer="shift"]');
	page.click('#le-shortcut-view');
	page.click('#le-layer-remove');
	assert.equal(page.get('[data-layer="base"]').getAttribute('aria-selected'), 'true');
	assert.equal(page.get('#le-shortcut-view').getAttribute('aria-pressed'), 'false');
});

test('a format this layout does not offer gives way to the Ergopti source', async () => {
	const page = await boot({ storage: { 'ergopti.studio.export_format': 'nav' } });
	await page.openTool('export');
	assert.equal(page.get('#le-export-format').value, 'toml');
});

test('a download the Studio does not list is refused out loud', async () => {
	const page = await openSource(BASE);
	page.run(
		"window.LAYOUT_ANALYSIS_FILES = { ...LAYOUT_ANALYSIS_FILES, EDITOR_DOWNLOADS: ['toml'] };"
	);
	assert.throws(() => page.click('#le-tool-tab-export'), {
		message: 'layout_editor: the download macos_bundle is not in EDITOR_DOWNLOADS'
	});
});

test('hiding capitals on the stickers keeps a sign both levels type', async () => {
	const page = await openSource(
		BASE + layer('shift', ['shift'], 'KeyA = { text = "A" }, KeyS = { text = ";" }')
	);
	await page.openTool('stickers');
	page.check('#le-sticker-hide-case', true);
	const levels = (id) =>
		page
			.$$(`#le-stickers .le-sticker-${id}`)
			.map((legend) => legend.textContent)
			.filter(Boolean);
	assert.deepEqual([levels('base'), levels('shift')], [['a', ';'], []]);
	const alone = await openSource(BASE);
	await alone.openTool('stickers');
	alone.check('#le-sticker-hide-case', true);
	assert.equal(alone.text('#le-stickers'), 'a;');
});

test('Shift and Alt together type the shifted Kana level', async () => {
	const page = await openSource(
		BASE +
			layer('kana', ['kana'], 'KeyA = { text = "k" }') +
			layer('shift_kana', ['shift', 'kana'], 'KeyA = { text = "K" }')
	);
	page.run("LayoutEditorModel.previewTypist = () => { throw new Error('table refused'); };");
	key(page, 'keydown', 'KeyA', { shiftKey: true, altKey: true });
	assert.equal(output(page), 'K');
});
