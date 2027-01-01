// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-outline-frame.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — The Frame Around the Board
 * DESCRIPTION:
 * What a first visit finds around the board, as a screen reader and the
 * stylesheet meet it: the file and history commands, the open layouts, the
 * layer bar, the board's column and the tool tabs, saved and edited.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { outline } = require('../lib/mutation-l3800-outline.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');
const { choices } = require('../lib/mutation-layout-editor-keys.cjs');

const SOURCE =
	layer('base', [], 'KeyA = { text = "a" }, KeyB = { text = "b" }') +
	layer('shift', ['shift'], 'KeyA = { text = "A" }');

const shown = (page, selector, closed = ['select', 'svg', 'table']) =>
	outline(page.get(selector), closed);

test('the toolbar is two named groups of commands and the state of the layout', async () => {
	const page = await openSource(SOURCE);
	assert.deepEqual(shown(page, '.le-toolbar'), [
		'menu class=le-toolbar aria-label=File and history',
		'  li class=le-toolbar-group',
		'    button type=button id=le-new aria-expanded=false "New"',
		'    button type=button id=le-open "Open…"',
		'    button type=button id=le-save class=primary "Save"',
		'    input type=file id=le-open-file aria-label=Open… accept=.toml,.keylayout,.json,.klc,.kbe,.xkb,.xkb_symbols,.yaml,.dof,.txt,.kb,.kmn,.kcm,.ini,.xml,.c,.keymap,.kbd hidden',
		'    input type=file id=le-nav-file aria-label=Import a navigation layer… accept=.toml hidden',
		'  li class=le-toolbar-group',
		'    button type=button id=le-undo disabled title=Undo (Ctrl+Z, ⌘Z) aria-label=Undo (Ctrl+Z, ⌘Z) aria-keyshortcuts=Control+Z Meta+Z "Undo"',
		'    button type=button id=le-redo disabled title=Redo (Ctrl+Y, Ctrl+Shift+Z, ⌘Y, ⇧⌘Z) aria-label=Redo (Ctrl+Y, Ctrl+Shift+Z, ⌘Y, ⇧⌘Z) aria-keyshortcuts=Control+Y Meta+Y Control+Shift+Z Meta+Shift+Z "Redo"',
		'    p class=le-history-status theme-sr-only id=le-history-status role=status',
		'  li class=le-doc-state id=le-doc-state title=No unsaved changes "Bench"'
	]);
	await typeOnKey(page, 'KeyA', 'é');
	assert.deepEqual(shown(page, '#le-undo'), [
		'button type=button id=le-undo title=Undo: change key a (Ctrl+Z, ⌘Z) aria-label=Undo: change key a (Ctrl+Z, ⌘Z) aria-keyshortcuts=Control+Z Meta+Z "Undo"'
	]);
	assert.deepEqual(shown(page, '#le-doc-state'), [
		'li class=le-doc-state dirty id=le-doc-state title=Unsaved changes "Bench •"'
	]);
	page.click('#le-undo');
	assert.deepEqual(shown(page, '#le-redo'), [
		'button type=button id=le-redo title=Redo: change key a (Ctrl+Y, Ctrl+Shift+Z, ⌘Y, ⇧⌘Z) aria-label=Redo: change key a (Ctrl+Y, Ctrl+Shift+Z, ⌘Y, ⇧⌘Z) aria-keyshortcuts=Control+Y Meta+Y Control+Shift+Z Meta+Shift+Z "Redo"'
	]);
	page.click('#le-new');
	assert.equal(page.get('#le-new').getAttribute('aria-expanded'), 'true');
});

test('each open layout is a list item, and only the current one is marked', async () => {
	const page = await openSource(SOURCE);
	assert.deepEqual(shown(page, '#le-layout-tabs'), [
		'header class=le-layout-tabs id=le-layout-tabs',
		'  div class=le-layout-tab-list',
		'    ul class=le-layout-tab-roles aria-label=Open layouts',
		'      li class=le-layout-tab-item active',
		'        button type=button class=le-layout-tab data-tab=0 aria-current=true title=No unsaved changes (double-click or F2 to rename) aria-keyshortcuts=F2 "Bench"',
		'        button type=button class=le-tab-icon-button le-layout-tab-duplicate data-duplicate-tab=0 aria-label=Duplicate Bench title=Duplicate Bench',
		'          svg class=le-tab-icon viewBox=0 0 16 16 aria-hidden=true focusable=false',
		'        button type=button class=le-tab-icon-button le-layout-tab-close data-close-tab=0 aria-label=Close Bench title=Close Bench',
		'          svg class=le-tab-icon viewBox=0 0 16 16 aria-hidden=true focusable=false',
		'    button type=button id=le-tab-add class=le-layout-tab-add aria-label=Open another layout in a new tab title=Open another layout in a new tab',
		'      svg class=le-tab-icon viewBox=0 0 16 16 aria-hidden=true focusable=false',
		'  output class=le-autosave saving id=le-autosave role=status "Saving on this device…"',
		'  button type=button id=le-tabs-export "Export all"',
		'  button type=button id=le-tabs-import "Import…"',
		'  button type=button id=le-tabs-paste aria-haspopup=dialog "Paste a layout…"',
		'  input type=file id=le-tabs-import-file aria-label=Import… accept=.toml,.keylayout,.json,.klc,.kbe,.xkb,.xkb_symbols,.yaml,.dof,.txt,.kb,.kmn,.kcm,.ini,.xml,.c,.keymap,.kbd,.zip multiple hidden'
	]);
	page.click('.le-layout-tab-duplicate');
	await page.settle();
	assert.deepEqual(shown(page, '.le-layout-tab-list'), [
		'div class=le-layout-tab-list',
		'  ul class=le-layout-tab-roles aria-label=Open layouts',
		'    li class=le-layout-tab-item',
		'      button type=button class=le-layout-tab data-tab=0 aria-current=false title=No unsaved changes (double-click or F2 to rename) aria-keyshortcuts=F2 "Bench"',
		'      button type=button class=le-tab-icon-button le-layout-tab-duplicate data-duplicate-tab=0 aria-label=Duplicate Bench title=Duplicate Bench',
		'        svg class=le-tab-icon viewBox=0 0 16 16 aria-hidden=true focusable=false',
		'      button type=button class=le-tab-icon-button le-layout-tab-close data-close-tab=0 aria-label=Close Bench title=Close Bench',
		'        svg class=le-tab-icon viewBox=0 0 16 16 aria-hidden=true focusable=false',
		'    li class=le-layout-tab-item active',
		'      button type=button class=le-layout-tab data-tab=1 aria-current=true title=Unsaved changes (double-click or F2 to rename) aria-keyshortcuts=F2 "Bench (copy) •"',
		'      button type=button class=le-tab-icon-button le-layout-tab-duplicate data-duplicate-tab=1 aria-label=Duplicate Bench (copy) title=Duplicate Bench (copy)',
		'        svg class=le-tab-icon viewBox=0 0 16 16 aria-hidden=true focusable=false',
		'      button type=button class=le-tab-icon-button le-layout-tab-close data-close-tab=1 aria-label=Close Bench (copy) title=Close Bench (copy)',
		'        svg class=le-tab-icon viewBox=0 0 16 16 aria-hidden=true focusable=false',
		'  button type=button id=le-tab-add class=le-layout-tab-add aria-label=Open another layout in a new tab title=Open another layout in a new tab',
		'    svg class=le-tab-icon viewBox=0 0 16 16 aria-hidden=true focusable=false'
	]);
});

test('the layer bar offers the usual levels, those missing included, and the views', async () => {
	const page = await openSource(SOURCE);
	assert.deepEqual(shown(page, '#le-layerbar'), [
		'section class=le-layerbar id=le-layerbar',
		'  div class=le-layer-pick',
		'    h2 class=le-label id=le-layers-label "Layer"',
		'    div class=le-tabs le-segmented role=tablist aria-labelledby=le-layers-label',
		'      button type=button role=tab class=le-tab active aria-selected=true data-layer=base data-level=base aria-controls=le-board title=No modifier tabindex=0 "Base"',
		'      button type=button role=tab class=le-tab aria-selected=false data-layer=shift data-level=shift aria-controls=le-board title=shift tabindex=-1 "Shift"',
		'      button type=button class=le-tab missing data-level=altgr title=Add the AltGr layer to this layout aria-label=Add the AltGr layer to this layout "+ AltGr"',
		'      button type=button class=le-tab missing data-level=shift_altgr title=Add the Shift + AltGr layer to this layout aria-label=Add the Shift + AltGr layer to this layout "+ Shift + AltGr"',
		'    button type=button id=le-shortcut-view class=le-tab le-shortcut-tab aria-pressed=false title=The shortcut overrides of every key, for any combination of Ctrl, Alt, Shift and Win or Cmd "Shortcuts"',
		'    button type=button class=le-link id=le-manage-layers "Manage layers…"',
		'  p class=le-view',
		'    label class=le-inline "Edit for:"',
		'      select id=le-scope',
		'    label class=le-inline "Keyboard:"',
		'      select id=le-board-form',
		'    label class=le-inline "Keyboard size"',
		'      select id=le-board-format'
	]);
	assert.deepEqual(choices(page, '#le-scope'), [
		['', 'Every OS'],
		['windows', 'Windows only'],
		['macos', 'macOS only'],
		['linux', 'Linux only']
	]);
});

test('the board stands in a scrolled box above its keys without a place and its table', async () => {
	const page = await openSource(SOURCE);
	const column = shown(page, '.le-board-wrap', ['select', 'svg', 'table']);
	assert.deepEqual(
		column.filter((line) => !/keyviz/.test(line)),
		[
			'section class=le-board-wrap',
			'  div class=le-board-scroll',
			'    div class=le-board subject-blue id=le-board',
			'          p',
			'          button type=button "Back to the layout"',
			'  label class=le-check "Show the Esc and F1 to F12 row"',
			'    input type=checkbox id=le-function-row',
			'  p class=le-media',
			'    button type=button class=le-chip data-code=ArrowUp " ↑"',
			'      b aria-hidden=true',
			'    button type=button class=le-chip data-code=ArrowDown " ↓"',
			'      b aria-hidden=true',
			'    button type=button class=le-chip data-code=AudioVolumeMute " Mute"',
			'      b aria-hidden=true "♪×"',
			'    button type=button class=le-chip data-code=AudioVolumeDown " Volume −"',
			'      b aria-hidden=true "♪−"',
			'    button type=button class=le-chip data-code=AudioVolumeUp " Volume +"',
			'      b aria-hidden=true "♪+"',
			'  div class=la-image-buttons role=group aria-label=Save the drawing',
			'    span class=la-image-label aria-hidden=true "Save the drawing"',
			'    button type=button class=la-image-save id=le-board-image-png "PNG image"',
			'    button type=button class=la-image-save id=le-board-image-svg "SVG image"',
			'    output class=la-image-status',
			'  details class=le-board-table id=le-board-table',
			'    summary "The layout as a table"'
		]
	);
});

test('the board table is a scrolled region that names each key and its place', async () => {
	const page = await openSource(SOURCE);
	const box = page.get('#le-board-table');
	box.open = true;
	page.fire(box, 'toggle');
	await page.settle();
	const table = outline(page.get('#le-board-table'));
	assert.deepEqual(table.slice(0, 9), [
		'details class=le-board-table id=le-board-table open',
		'  summary "The layout as a table"',
		'  section class=le-board-table-wrap tabindex=0 aria-label=The layout as a table',
		'    table',
		'      thead',
		'        tr',
		'          th scope=col "Key"',
		'          th scope=col "Base"',
		'          th scope=col "Shift"'
	]);
	assert.deepEqual(
		table.flatMap((line, at) => (/"(?:a|b) \(/.test(line) ? [table.slice(at, at + 3)] : [])),
		[
			['          th scope=row "a (row 3, key 2)"', '          td "a"', '          td "A"'],
			['          th scope=row "b (row 4, key 7)"', '          td "b"', '          td']
		]
	);
});

test('the tool tabs are one tab list whose panel the current tab names', async () => {
	const page = await openSource(SOURCE);
	assert.deepEqual(shown(page, '.le-tool-tabs'), [
		'div class=le-tool-tabs role=tablist aria-label=More tools',
		'  button type=button role=tab id=le-tool-tab-details class=le-tool-tab active data-tool=details aria-selected=true aria-controls=le-tool-panel tabindex=0 "Layout details"',
		'  button type=button role=tab id=le-tool-tab-versions class=le-tool-tab data-tool=versions aria-selected=false aria-controls=le-tool-panel tabindex=-1 "Versions"',
		'  button type=button role=tab id=le-tool-tab-layers class=le-tool-tab data-tool=layers aria-selected=false aria-controls=le-tool-panel tabindex=-1 "Layers"',
		'  button type=button role=tab id=le-tool-tab-modifiers class=le-tool-tab data-tool=modifiers aria-selected=false aria-controls=le-tool-panel tabindex=-1 "Modifiers"',
		'  button type=button role=tab id=le-tool-tab-dead_keys class=le-tool-tab data-tool=dead_keys aria-selected=false aria-controls=le-tool-panel tabindex=-1 "Dead keys"',
		'  button type=button role=tab id=le-tool-tab-fill class=le-tool-tab data-tool=fill aria-selected=false aria-controls=le-tool-panel tabindex=-1 "Fill from a layout"',
		'  button type=button role=tab id=le-tool-tab-navigation class=le-tool-tab data-tool=navigation aria-selected=false aria-controls=le-tool-panel tabindex=-1 "Navigation layer"',
		'  button type=button role=tab id=le-tool-tab-windows class=le-tool-tab data-tool=windows aria-selected=false aria-controls=le-tool-panel tabindex=-1 "Windows options"',
		'  button type=button role=tab id=le-tool-tab-export class=le-tool-tab data-tool=export aria-selected=false aria-controls=le-tool-panel tabindex=-1 "Export and downloads"',
		'  button type=button role=tab id=le-tool-tab-stickers class=le-tool-tab data-tool=stickers aria-selected=false aria-controls=le-tool-panel tabindex=-1 "Stickers"',
		'  button type=button role=tab id=le-tool-tab-help class=le-tool-tab data-tool=help aria-selected=false aria-controls=le-tool-panel tabindex=-1 "Help"'
	]);
	await page.openTool('stickers');
	const panel = page.get('#le-tool-panel');
	assert.deepEqual(outline(panel, ['section']), [
		'section class=le-tool-panel id=le-tool-panel role=tabpanel aria-labelledby=le-tool-tab-stickers'
	]);
	assert.deepEqual(outline(page.get('#le-tools'), ['div', 'section']), [
		'section class=le-tools id=le-tools'
	]);
	assert.deepEqual(outline(page.get('#le-tool-tab-stickers')), [
		'button type=button role=tab id=le-tool-tab-stickers class=le-tool-tab active data-tool=stickers aria-selected=true aria-controls=le-tool-panel tabindex=0 "Stickers"'
	]);
});
