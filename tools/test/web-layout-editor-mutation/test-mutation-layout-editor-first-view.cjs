// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-first-view.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, What a Fresh Page Shows
 * DESCRIPTION:
 * The state the editor opens in before the user chose anything: the name of the
 * new layout, the boxes ticked, the fields left empty, the keyboard format kept
 * from the Studio, what a host without a workspace or an analysis shows.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

const FORMAT_KEY = 'ergopti.studio.keyboard_format.v1';

/** A page on a blank layout, on a host that keeps no tabs unless told. */
const blank = (host = {}, options = {}) =>
	boot({ ...options, host: { startFrom: undefined, workspace: undefined, ...host } });

// ===================================
// ======= 1/ The new layout =========
// ===================================

test('a new layout has its default name, one unmodified tab and no offer to convert', async () => {
	const page = await blank();
	assert.equal(page.doc().layout.name, 'My layout');
	assert.equal(page.get('.le-layout-tab').textContent, 'My layout');
	assert.equal(page.get('.le-layout-tab').getAttribute('aria-current'), 'true');
	assert.equal(page.$('#le-convert-approximate'), null);
	assert.equal(page.$('#le-start'), null);
	assert.equal(page.$('.le-tool-tab.active').id, 'le-tool-tab-details');
});

test('a host that keeps no tabs says nothing about saving them', async () => {
	const page = await blank();
	await page.advance(1000);
	assert.equal(page.text('#le-autosave'), '');
	assert.equal(page.get('#le-autosave').className, 'le-autosave none');
});

test('stored tabs still being read are announced as loading', async () => {
	const workspace = { load: () => new Promise(() => {}), save: () => Promise.resolve() };
	const page = await blank({ workspace });
	assert.equal(page.text('#le-autosave'), page.t('layout_editor.tabs.autosave.loading'));
	assert.equal(page.get('#le-autosave').className, 'le-autosave loading');
});

// =================================
// ======= 2/ The controls =========
// =================================

test('the key editor opens with its choices untouched', async () => {
	const page = await blank();
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'text');
	assert.equal(page.get('#le-auto-case').checked, true);
	assert.equal(page.get('#le-case-overwrite').checked, false);
	assert.equal(page.get('.le-palette').open, false);
	assert.equal(page.get('#le-palette-block').value, 'latin1');
	assert.equal(page.get('#le-name-search').value, '');
	assert.equal(page.get('#le-name-results').textContent, '');
	assert.equal(
		page.get('#le-magnifier .le-note').textContent,
		page.t('layout_editor.magnifier.hint')
	);
});

test('a version has no name before one is typed, a sticker shows both cases', async () => {
	const page = await blank();
	await page.openTool('versions');
	assert.equal(page.get('#le-version-name').value, '');
	await page.openTool('stickers');
	assert.equal(page.get('#le-sticker-hide-case').checked, false);
});

test('no key is held for an imported navigation layer until one is chosen', async () => {
	const page = await blank();
	await page.openTool('navigation');
	assert.equal(page.get('#le-nav-hold').value, '');
	const before = page.source();
	await page.chooseFiles('#le-nav-file', [{ name: 'layers.toml', content: 'not read' }]);
	assert.equal(page.message().kind, 'error');
	assert.equal(page.message().text, 'Choose the key held for the layer first.');
	assert.equal(page.source(), before);
});

// ========================================
// ======= 3/ The keyboard format =========
// ========================================

test('the format chosen in the Studio is kept, an unknown one falls back', async () => {
	for (const [saved, shown] of [
		['full', 'full'],
		['nonsense', 'tkl'],
		[undefined, 'tkl']
	]) {
		const page = await blank({}, { storage: saved ? { [FORMAT_KEY]: saved } : {} });
		assert.equal(page.editor.format(), shown, String(saved));
	}
});

// ====================================
// ======= 4/ The analysis ============
// ====================================

// The page mounted again, keeping what the analysis panel is created with.
const CAPTURE = `
	window.__options = null;
	const create = LAYOUT_ANALYSIS_PANEL.create;
	LAYOUT_ANALYSIS_PANEL.create = (options) => { window.__options = options; return create(options); };
	const root = document.getElementById('layout-editor');
	root.replaceChildren();
	window.__editor = LayoutEditorPage.mount(root, window.__host);
`;

async function panelOf(host) {
	const page = await boot();
	page.window.__host = host;
	page.run(CAPTURE);
	await page.settle();
	return page;
}

test('the analysis offers to compare and optimize only when the host can', async () => {
	const bare = await panelOf({});
	assert.equal(bare.run('__options.onCompare'), null);
	assert.equal(bare.run('__options.onOptimize'), null);
	const able = await panelOf({ compare: () => {}, optimize: () => {} });
	assert.equal(able.run('typeof __options.onCompare'), 'function');
	assert.equal(able.run('typeof __options.onOptimize'), 'function');
});

test('the analysis measures on the keyboard format the editor shows', async () => {
	const page = await boot({ storage: { [FORMAT_KEY]: 'full' } });
	page.window.__host = {};
	page.run(CAPTURE);
	await page.settle();
	assert.equal(page.run('__options.format()'), 'full');
});

test('a page without the analysis scripts draws the editor with no score', async () => {
	const page = await boot();
	assert.ok(page.$('#le-score-chip'));
	page.window.__host = {};
	page.run(`
		window.LAYOUT_ANALYSIS_PANEL = undefined;
		const root = document.getElementById('layout-editor');
		root.replaceChildren();
		window.__editor = LayoutEditorPage.mount(root, window.__host);
	`);
	await page.settle();
	assert.ok(page.$('#le-board'));
	assert.equal(page.$('#le-score-chip'), null);
});

// ====================================
// ======= 5/ What Undo says ==========
// ====================================

test('Undo names the step it takes back', async () => {
	const page = await blank();
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'text');
	page.type('#le-text', 'é');
	page.click('#le-apply');
	assert.equal(page.get('#le-undo').getAttribute('title'), 'Undo: change key KeyA (Ctrl+Z, ⌘Z)');
});
