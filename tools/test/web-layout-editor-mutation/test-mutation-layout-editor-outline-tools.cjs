// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-outline-tools.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What the Tool Panels Are Made Of
 * DESCRIPTION:
 * The versions, the Windows options, the modifiers, the layout details, a magic
 * key's rules and the mapping of a key, as a screen reader and the stylesheet
 * meet them: headings, labels, lists, tables, buttons and words.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { outline } = require('../lib/mutation-l3800-outline.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');
const { applyMapping, choices } = require('../lib/mutation-layout-editor-keys.cjs');

const SOURCE = layer('base', [], 'KeyA = { text = "a" }, KeyB = { text = "b" }');

const shown = (page, selector, closed = ['select']) => outline(page.get(selector), closed);

async function tool(id, source = SOURCE) {
	const page = await openSource(source);
	await page.openTool(id);
	return page;
}

async function saveVersion(page, name) {
	page.type('#le-version-name', name);
	page.click('#le-version-save');
	await page.settle();
}

test('the versions panel says how versions are kept, then lists each saved one', async () => {
	const page = await tool('versions');
	assert.deepEqual(shown(page, '#le-versions'), [
		'section class=le-panel le-versions id=le-versions',
		'  h2 "Versions"',
		'  p class=le-note "Save named versions of this layout beside Undo: compare one with the layout key by key, or restore it. A restore is one step that Undo takes back."',
		'  p class=le-note "The versions are kept with this tab on this device, at most 20."',
		'  p class=le-buttons',
		'    label class=le-inline "Version name"',
		'      input type=text id=le-version-name maxlength=80 placeholder=Version 1',
		'    button type=button id=le-version-save class=primary "Save this version"',
		'  p class=le-note id=le-versions-empty "No saved version yet."'
	]);
	await saveVersion(page, 'One');
	assert.deepEqual(shown(page, '#le-versions .le-board-table-wrap'), [
		'section class=le-board-table-wrap tabindex=0 aria-label=Saved versions',
		'  table id=le-versions-table',
		'    caption class=theme-sr-only "Saved versions"',
		'    thead',
		'      tr',
		'        th scope=col "Name"',
		'        th scope=col "Made from"',
		'        th scope=col "Saved on"',
		'        th scope=col "Actions"',
		'    tbody',
		'      tr class=le-version-base',
		'        th scope=row class=le-version-node style=--le-version-depth: 0 "One"',
		'          small class=le-version-current " (the layout comes from it)"',
		'        td "the start"',
		'        td',
		'          time datetime=2026-01-15T12:00:00.000Z "Jan 15, 2026, 1:00 PM"',
		'        td class=le-version-actions',
		'          button type=button id=le-version-diff-0 aria-label=Compare « One » with the layout aria-pressed=false "Compare"',
		'          button type=button id=le-version-restore-0 aria-label=Restore « One » "Restore"',
		'          button type=button id=le-version-delete-0 aria-label=Delete « One » "Delete"'
	]);
});

test('without a stored workspace, the versions panel says they last as long as the page', async () => {
	const page = await openSource(SOURCE, { host: { workspace: null } });
	await page.openTool('versions');
	assert.equal(
		page.$$('#le-versions > p')[1].textContent,
		page.t('layout_editor.versions.kept_session', { max: 20 })
	);
});

test('a comparison is a table of the changed keys under its title', async () => {
	const page = await tool('versions');
	await saveVersion(page, 'One');
	await typeOnKey(page, 'KeyA', 'é');
	await page.openTool('versions');
	page.click('#le-version-diff-0');
	assert.deepEqual(shown(page, '#le-version-diff'), [
		'section class=le-version-diff id=le-version-diff',
		'  h3 id=le-version-diff-title "« One » against the layout"',
		'  p class=le-note "Keys mapped differently: 1."',
		'  section class=le-board-table-wrap tabindex=0 aria-labelledby=le-version-diff-title',
		'    table id=le-version-diff-table',
		'      thead',
		'        tr',
		'          th scope=col "Key"',
		'          th scope=col "Layer"',
		'          th scope=col "In the version"',
		'          th scope=col "Now"',
		'      tbody',
		'        tr',
		'          th scope=row "é"',
		'          td "Base"',
		'          td "a"',
		'          td "é"'
	]);
});

test('the Windows options are labeled fields, then the special functions of the keys', async () => {
	const page = await tool('windows');
	assert.deepEqual(shown(page, '#le-windows'), [
		'section class=le-panel id=le-windows',
		'  h2 "Windows options"',
		'  p class=le-note "The Windows .klc needs a language tag, a language LCID and a DLL name."',
		'  label class=le-field "Language tag"',
		'    input type=text id=le-win-locale placeholder=fr-FR',
		'  label class=le-field "Language LCID (0000xxxx)"',
		'    input type=text id=le-win-layout-id placeholder=0000040c',
		'  label class=le-field "DLL name (8 lowercase letters or digits at most)"',
		'    input type=text id=le-win-dll-name placeholder=kbdmine',
		'  button type=button id=le-win-klc-apply "Apply"',
		'  p class=le-note "Layout flags and NLS special functions only apply to the Windows layout."',
		'  label class=le-field "Layout flags (comma separated)"',
		'    input type=text id=le-win-flags placeholder=kllf_altgr',
		'  button type=button id=le-win-flags-apply "Apply"',
		'  ul class=le-list id=le-nls-list',
		'  select id=le-nls-key',
		'  p class=le-checks',
		'    label class=le-check "shift"',
		'      input type=checkbox value=shift',
		'    label class=le-check "control"',
		'      input type=checkbox value=control',
		'    label class=le-check "alt"',
		'      input type=checkbox value=alt',
		'    label class=le-check "meta"',
		'      input type=checkbox value=meta',
		'    label class=le-check "caps_lock"',
		'      input type=checkbox value=caps_lock',
		'    label class=le-check "kana"',
		'      input type=checkbox value=kana',
		'  label class=le-field "NLS function"',
		'    input type=text id=le-nls-function placeholder=kana_toggle',
		'  label class=le-field "Key passed to the function"',
		'    select id=le-nls-parameter',
		'  button type=button id=le-nls-add "Add"'
	]);
	assert.equal(page.get('#le-nls-parameter').value, '');
	page.type('#le-nls-function', 'kana_toggle');
	page.choose('#le-nls-key', 'KeyA');
	page.click('#le-nls-add');
	assert.deepEqual(shown(page, '#le-nls-list'), [
		'ul class=le-list id=le-nls-list',
		'  li "a → kana_toggle "',
		'    button type=button class=danger "Remove"'
	]);
});

test('the modifiers are listed with their mode and keys, held by default', async () => {
	const page = await tool('modifiers');
	assert.deepEqual(shown(page, '#le-modifiers'), [
		'section class=le-panel id=le-modifiers',
		'  h2 "Modifiers"',
		'  p class=le-note "Add your own modifiers (Kana, Roya, Loya…), held or locked, then layers that use them."',
		'  ul class=le-list',
		'  input type=text id=le-mod-id placeholder=modifier identifier',
		'  select id=le-mod-mode',
		'  input type=text id=le-mod-keys placeholder=IntlBackslash',
		'  button type=button id=le-mod-add "Add"'
	]);
	assert.deepEqual(choices(page, '#le-mod-mode'), [
		['held', 'held'],
		['locked', 'locked']
	]);
	assert.equal(page.get('#le-mod-mode').value, 'held');
	page.type('#le-mod-id', 'roya');
	page.type('#le-mod-keys', 'ScrollLock');
	page.click('#le-mod-add');
	assert.deepEqual(shown(page, '#le-modifiers ul'), [
		'ul class=le-list',
		'  li "roya (held): ScrollLock "',
		'    button type=button class=danger "Remove"'
	]);
});

test('the layout details are labeled fields, the import convention among them', async () => {
	const page = await tool('details');
	assert.deepEqual(shown(page, '#le-meta'), [
		'section class=le-panel le-meta id=le-meta',
		'  h2 "Layout details"',
		'  div class=le-form-grid',
		'    label class=le-field "Name"',
		'      input type=text id=le-name',
		'    label class=le-field "Author"',
		'      input type=text id=le-author',
		'    label class=le-field le-wide "Description"',
		'      input type=text id=le-description',
		'    label class=le-field "Target keyboard"',
		'      select id=le-keyboard',
		'    label class=le-field "Imported .keylayout keyboard:"',
		'      select id=le-import-convention',
		'  p class=le-note "Identifier: bench"'
	]);
	for (const select of page.$$('#le-meta select'))
		assert.ok(select.options.length > 1, select.getAttribute('id'));
	assert.deepEqual(choices(page, '#le-import-convention'), [
		['iso', 'ISO'],
		['ansi', 'ANSI']
	]);
	assert.deepEqual(
		page
			.$$('#le-meta select')
			.map((select) => [select.value, ...select.options.map((option) => option.textContent)]),
		[
			['', 'ISO', 'JIS', 'ABNT'],
			['iso', 'ISO', 'ANSI']
		]
	);
});

test('the mapping of a key is a group of choices, two options and its buttons', async () => {
	const page = await openSource(SOURCE);
	await page.selectKey('KeyA');
	assert.deepEqual(shown(page, '#le-inspector .le-group', ['select', 'details']), [
		'section class=le-group',
		'  h3 "On the layer base (Every OS)"',
		'  select id=le-kind',
		'  div class=le-mapping-fields',
		'    input type=text id=le-text',
		'    details class=le-palette',
		'  p class=le-checks',
		'    label class=le-check "Fill the other case on the Shift layer"',
		'      input type=checkbox id=le-auto-case',
		'    label class=le-check "Replace a mapping already there"',
		'      input type=checkbox id=le-case-overwrite',
		'  button type=button id=le-apply class=primary "Apply"',
		'  button type=button id=le-copy "Copy"',
		'  button type=button id=le-paste disabled "Paste"',
		'  p class=le-inline le-swap',
		'    label for=le-swap-target "Swap with the key"',
		'    select id=le-swap-target',
		'    button type=button id=le-swap "Swap"',
		'  p class=le-note "Drag a key onto another to swap them; hold Ctrl while dropping to copy. Ctrl+C and Ctrl+V copy and paste on a selected key."'
	]);
	assert.deepEqual(choices(page, '#le-kind'), [
		['none', 'Nothing (system behavior)'],
		['text', 'Types text'],
		['dead_key', 'Dead key'],
		['action', 'Action'],
		['key', 'Sends another key'],
		['disabled', 'Disabled'],
		['repeat', 'Repeat key'],
		['magic', 'Magic key of the layout']
	]);
	page.choose('#le-scope', 'macos');
	assert.equal(page.text('#le-inspector .le-group h3'), 'On the layer base (macOS only)');
});

test('each kind of mapping shows its own labeled fields', async () => {
	const page = await openSource(SOURCE);
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'key');
	assert.deepEqual(shown(page, '.le-mapping-fields'), [
		'div class=le-mapping-fields',
		'  select id=le-send-key',
		'  p class=le-checks',
		'    label class=le-check "shift"',
		'      input type=checkbox value=shift',
		'    label class=le-check "control"',
		'      input type=checkbox value=control',
		'    label class=le-check "alt"',
		'      input type=checkbox value=alt',
		'    label class=le-check "meta"',
		'      input type=checkbox value=meta',
		'    label class=le-check "caps_lock"',
		'      input type=checkbox value=caps_lock',
		'    label class=le-check "kana"',
		'      input type=checkbox value=kana'
	]);
	page.choose('#le-kind', 'repeat');
	assert.deepEqual(shown(page, '.le-mapping-fields'), [
		'div class=le-mapping-fields',
		'  p class=le-context-field',
		'    label for=le-repeat "What the key types again"',
		'    select id=le-repeat class=le-context-target',
		'  p class=le-context-field',
		'    label for=le-repeat-own-text "Own character, typed when there is nothing to repeat"',
		'    input type=text id=le-repeat-own-text class=le-context-target size=4 autocomplete=off'
	]);
	page.choose('#le-kind', 'magic');
	assert.deepEqual(shown(page, '.le-mapping-fields'), [
		'div class=le-mapping-fields',
		'  p class=le-context-field',
		'    label for=le-magic-table "Table of rules"',
		'    input type=text id=le-magic-table class=le-context-target list=le-magic-tables autocomplete=off',
		'  datalist id=le-magic-tables',
		'  p class=le-context-field',
		'    label for=le-magic-own-text "Own character, typed where no rule applies (the ★ key)"',
		'    input type=text id=le-magic-own-text class=le-context-target size=4 autocomplete=off',
		'  button type=button id=le-magic-table-add class=le-context-target "Create the table"',
		'  p class=le-note "After the text typed, the magic key types the text of the rule that matches. A table exists without any key: create it here, or name it on a key."'
	]);
	page.choose('#le-kind', 'dead_key');
	assert.deepEqual(shown(page, '.le-mapping-fields'), [
		'div class=le-mapping-fields',
		'  p class=le-note "Create a dead key first, in the Dead keys panel."'
	]);
	page.choose('#le-kind', 'repeat');
	assert.deepEqual(choices(page, '#le-repeat'), [
		['1', 'The last character typed'],
		['2', 'The character before the last one (skip-repeat)']
	]);
	assert.equal(page.get('#le-repeat').value, '1');
});

test('a magic key shows its table of rules, then a form for each part of it', async () => {
	const page = await openSource(SOURCE);
	await page.selectKey('KeyA');
	applyMapping(page, 'magic', { '#le-magic-table': 'star' });
	assert.deepEqual(shown(page, '#le-magic'), [
		'section class=le-magic id=le-magic aria-labelledby=le-magic-title',
		'  h4 id=le-magic-title "Rules of the table star"',
		'  table class=le-rules id=le-magic-rules',
		'    thead',
		'      tr',
		'        th scope=col "After"',
		'        th scope=col "Types"',
		'        th scope=col "Actions"',
		'    tbody',
		'      tr',
		'        td colspan=3 "No rule yet."',
		'  p class=le-context-field',
		'    label for=le-magic-after "After"',
		'    input type=text id=le-magic-after class=le-context-target size=4 autocomplete=off',
		'  p class=le-context-field',
		'    label for=le-magic-types "Types"',
		'    input type=text id=le-magic-types class=le-context-target size=4 autocomplete=off',
		'  button type=button class=le-context-target id=le-magic-add "Add the rule"',
		'  p class=le-context-field',
		'    label for=le-magic-fallback "Text when no rule matches"',
		'    input type=text id=le-magic-fallback class=le-context-target size=4 autocomplete=off',
		'  button type=button class=le-context-target id=le-magic-fallback-apply "Use this text"',
		'  input type=file id=le-magic-file aria-label=Import Kawalyzer rules accept=.json,application/json hidden',
		'  button type=button class=le-context-target id=le-magic-import "Import Kawalyzer rules"'
	]);
	assert.equal(page.get('#le-magic-fallback').value, '');
	page.type('#le-magic-after', 'a');
	page.type('#le-magic-types', 'uto');
	page.click('#le-magic-add');
	assert.deepEqual(shown(page, '#le-magic-rules tbody'), [
		'tbody',
		'  tr',
		'    td "a"',
		'    td "uto"',
		'    td',
		'      button type=button class=le-context-target danger data-after=a aria-label=Remove the rule after a "Remove"'
	]);
	assert.deepEqual(shown(page, '#le-magic-text-rules'), [
		'p class=le-note id=le-magic-text-rules role=status "1 rule(s) of this table type a text. The analysis counts one press for each, from the corpus\'s three-character counts."'
	]);
	assert.deepEqual(shown(page, '#le-magic-tables-list'), [
		'ul class=le-magic-tables-list id=le-magic-tables-list',
		'  li "star"',
		'    button type=button class=le-context-target danger data-table=star aria-label=Remove the table star disabled title=A key still types this table. "Remove"'
	]);
	page.click('#le-magic-import');
	assert.equal(page.pickers.at(-1).id, 'le-magic-file');
});
