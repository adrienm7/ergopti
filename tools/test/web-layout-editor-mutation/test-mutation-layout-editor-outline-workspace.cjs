// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-outline-workspace.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — The Workspace and What It Hands Over
 * DESCRIPTION:
 * The order of the page's parts, the score chip, the stickers and the export
 * note as a screen reader and the stylesheet meet them, the drawing handed to
 * the image buttons, and the start layouts renamed in the page's language.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { outline } = require('../lib/mutation-l3800-outline.cjs');
const { layer, openSource, key, output } = require('../lib/mutation-layout-editor-tools.cjs');

const SOURCE = [
	layer('base', [], 'KeyA = { text = "a" }'),
	layer('shift', ['shift'], 'KeyA = { text = "A" }'),
	'[keys.KeyD]\nshortcut_key = "KeyA"\n'
].join('');

// A layout with a navigation layer, which an application's driver can apply.
const NAV = [
	'[[modifiers]]\nid = "navlock"\nmode = "held"\nkeys = ["ScrollLock"]\n',
	layer('base', [], 'KeyA = { text = "a" }'),
	layer('nav', ['navlock'], 'KeyJ = { action = "arrow_left" }')
].join('');

const PARTS = ['header', 'menu', 'section', 'ul', 'p', 'details', 'button'];

test('the page is its title, its bars, the board beside the key panel, then the tools', async () => {
	const page = await openSource(SOURCE);
	assert.deepEqual(outline(page.get('#layout-editor'), PARTS), [
		'main id=layout-editor class=layout-editor',
		'  h1 class=le-sr-only "Layout editor"',
		'  header class=le-layout-tabs id=le-layout-tabs',
		'  menu class=le-toolbar aria-label=File and history',
		'  div class=le-messages',
		'  section class=le-layerbar id=le-layerbar',
		'  p class=le-score-chip id=le-score-chip',
		'  div class=le-workspace',
		'    div class=le-board-col',
		'      section class=le-board-wrap',
		'      section class=le-preview',
		'    aside class=le-inspector-col aria-label=Key properties',
		'      section class=le-inspector',
		'      section class=le-magnifier id=le-magnifier aria-labelledby=le-magnifier-title',
		'    div class=le-side-slot id=le-side-slot',
		'      details class=la-panel id=la-live-panel',
		'  section class=le-tools id=le-tools',
		'  section class=le-stickers id=le-stickers aria-hidden=true'
	]);
	assert.equal(page.get('#layout-editor').style.getPropertyValue('--le-toolbar-height'), '0px');
});

test('the score chip is one named button and a live region', async () => {
	const page = await openSource(SOURCE);
	assert.deepEqual(outline(page.get('#le-score-chip')), [
		'p class=le-score-chip id=le-score-chip',
		'  button type=button class=le-score-open id=le-score-open aria-controls=la-live-panel title=Show the layout analysis aria-label=Score — · Open the analysis to see the score. Show the layout analysis "   "',
		'    small class=le-score-label "Score"',
		'    strong class=le-score-value "—"',
		'    small class=le-score-rank "Open the analysis to see the score"',
		'    em class=le-score-change',
		'  output class=le-sr-only id=le-score-live role=status aria-live=polite "Open the analysis to see the score"'
	]);
});

test('the stickers are kept from a screen reader, their options in a titled part', async () => {
	const page = await openSource(SOURCE);
	assert.deepEqual(outline(page.get('#le-stickers')).slice(0, 4), [
		'section class=le-stickers id=le-stickers aria-hidden=true',
		'  div class=le-sticker',
		'    span class=le-sticker-base',
		'    span class=le-sticker-shift'
	]);
	await page.openTool('stickers');
	assert.deepEqual(outline(page.get('#le-sticker-levels')), [
		'section class=le-subpanel id=le-sticker-levels',
		'  h3 "Levels on the stickers"',
		'  p class=le-checks',
		'    label class=le-check "base"',
		'      input type=checkbox id=le-sticker-layer-base',
		'    label class=le-check "shift"',
		'      input type=checkbox id=le-sticker-layer-shift',
		'  label class=le-check "Hide a Shift legend that is only the capital"',
		'    input type=checkbox id=le-sticker-hide-case'
	]);
});

test('the export says how many shortcut overrides each target holds', async () => {
	const page = await openSource(SOURCE);
	await page.openTool('export');
	assert.deepEqual(outline(page.get('#le-export-shortcuts')), [
		'p class=le-message ok le-export-shortcuts id=le-export-shortcuts "Shortcut overrides (1): every target holds them."'
	]);
});

test('an application that applies the navigation layer offers a button for it', async () => {
	const host = { platform: 'macos', applyNav: () => Promise.reject(new Error('no driver')) };
	const page = await openSource(NAV, { host });
	await page.openTool('export');
	assert.deepEqual(outline(page.get('#le-apply-nav')), [
		'button type=button id=le-apply-nav "Apply the navigation layer"'
	]);
	page.click('#le-apply-nav');
	await page.settle();
	assert.equal(page.message().kind, 'error');
});

test('the image buttons draw the board itself, under the name of the layout', async () => {
	const page = await openSource(SOURCE);
	page.run(`
		const image = window.LAYOUT_BOARD_IMAGE;
		window.LAYOUT_BOARD_IMAGE = {
			buttons(given) { window.__image = given; return image.buttons(given); }
		};
	`);
	page.editor.render();
	page.window.__board = page.get('#le-board');
	assert.equal(page.run('__image.keyboard() === LAYOUT_KEYVIZ.controllerOf(__board)'), true);
	assert.equal(page.run('Boolean(__image.keyboard())'), true);
	assert.equal(page.run('JSON.stringify(__image.options())'), '{"words":["Bench"]}');
});

test('a Shift key pressed in the field is one key, by its side, not two', async () => {
	const page = await openSource(
		layer('base', [], 'KeyA = { text = "a" }') +
			layer('left', ['shift_left'], 'KeyA = { text = "L" }')
	);
	page.run("LayoutEditorModel.previewTypist = () => { throw new Error('table refused'); };");
	key(page, 'keydown', 'ShiftLeft', { shiftKey: true });
	key(page, 'keydown', 'KeyA', { shiftKey: true });
	assert.equal(output(page), 'L');
});

test('restored start layouts take their name in the language that arrives', async () => {
	const first = await boot();
	await first.advance(1000);
	const page = await boot({ database: first.env.database });
	await page.settle();
	assert.equal(page.doc().layout.name, first.doc().layout.name);
	page.window._i18n_strings['layout_editor.start.copy_name'] = 'Copie de {name}';
	page.document.dispatchEvent(new page.window.Event('i18n:applied'));
	await page.settle();
	assert.match(page.doc().layout.name, /^Copie de /);
});

test('a layer reached by AltGr is the AltGr level, whatever its name', async () => {
	const page = await openSource(
		layer('base', [], 'KeyA = { text = "a" }') +
			layer('right', ['alt_right'], 'KeyA = { text = "æ" }') +
			layer('both', ['shift', 'alt_right'], 'KeyA = { text = "Æ" }')
	);
	const tabs = page.$$('#le-layerbar [data-level]');
	assert.deepEqual(
		tabs.map((tab) => [tab.getAttribute('data-layer'), tab.textContent]),
		[
			['base', 'Base'],
			[null, '+ Shift'],
			['right', 'AltGr'],
			['both', 'Shift + AltGr']
		]
	);
	assert.deepEqual(
		['right', 'both'].map((id) => page.get(`[data-layer="${id}"]`).getAttribute('title')),
		['alt_right', 'shift+alt_right']
	);
});

test('a layer named as a usual level is that level, whatever holds it', async () => {
	const page = await openSource(
		layer('base', [], 'KeyA = { text = "a" }') +
			layer('shift', ['shift_left'], 'KeyA = { text = "A" }')
	);
	const tab = page.get('#le-layerbar [data-layer="shift"]');
	assert.deepEqual([tab.getAttribute('data-level'), tab.textContent], ['shift', 'Shift']);
	assert.deepEqual(
		page.$$('#le-layerbar .missing').map((entry) => entry.getAttribute('data-level')),
		['altgr', 'shift_altgr']
	);
});
