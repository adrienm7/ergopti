// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-panel-drafts.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What Is Typed in a Panel Stays
 * DESCRIPTION:
 * A redraw of the same layout, key and dead key (a refused edit, another tool
 * chosen on the board, a copy) keeps what a panel holds and nobody applied. An
 * applied edit, another key or another dead key starts the panel again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { onKey } = require('../lib/mutation-layout-editor-keys.cjs');

const DEAD_KEYS = `
[[dead_keys]]
id = "acute"
name = "Acute"
terminator = "'"
rules = [{ input = "e", text = "é" }]

[[dead_keys]]
id = "grave"
name = "Grave"
terminator = "\`"
rules = [{ input = "e", text = "è" }]
${layer('base', [], 'KeyA = { dead_key = "acute" }, KeyB = { dead_key = "grave" }')}`;

const value = (page, selector) => page.get(selector).value;

/** Redraws the page and changes nothing it edits. */
const redraw = (page) => page.click('#le-copy');

/** The tool of a layout, KeyD chosen. */
async function tool(name) {
	const page = await onKey('KeyD');
	await page.openTool(name);
	return page;
}

test('a refused modifier keeps its id, its mode and its keys', async () => {
	const page = await tool('modifiers');
	page.type('#le-mod-id', 'Not An Id');
	page.choose('#le-mod-mode', 'locked');
	page.type('#le-mod-keys', 'CapsLock');
	page.click('#le-mod-add');
	assert.equal(page.message().kind, 'error');
	assert.equal(value(page, '#le-mod-id'), 'Not An Id');
	assert.equal(value(page, '#le-mod-mode'), 'locked');
	assert.equal(value(page, '#le-mod-keys'), 'CapsLock');
});

test('a modifier added leaves its fields empty', async () => {
	const page = await tool('modifiers');
	page.type('#le-mod-id', 'thumb');
	page.type('#le-mod-keys', 'CapsLock');
	page.click('#le-mod-add');
	assert.equal(page.message(), null);
	assert.equal(value(page, '#le-mod-id'), '');
	assert.equal(value(page, '#le-mod-keys'), '');
});

test('the Windows panel keeps its texts and its checked modifiers', async () => {
	const page = await tool('windows');
	page.type('#le-win-flags', 'kllf_x');
	page.type('#le-win-locale', 'de-DE');
	page.type('#le-nls-function', 'kana');
	page.check('#le-windows input[value="shift"]', true);
	redraw(page);
	assert.equal(value(page, '#le-win-flags'), 'kllf_x');
	assert.equal(value(page, '#le-win-locale'), 'de-DE');
	assert.equal(value(page, '#le-nls-function'), 'kana');
	assert.equal(page.get('#le-windows input[value="shift"]').checked, true);
	assert.equal(page.get('#le-windows input[value="control"]').checked, false);
});

test("the key's own groups keep their fields, and another key starts again", async () => {
	const page = await onKey('KeyD');
	page.type('#le-key-name', 'Thumb');
	page.type('#le-tap-text', 'x');
	redraw(page);
	assert.equal(value(page, '#le-key-name'), 'Thumb');
	assert.equal(value(page, '#le-tap-text'), 'x');
	await page.selectKey('KeyF');
	assert.equal(value(page, '#le-key-name'), '');
	assert.equal(value(page, '#le-tap-text'), '');
});

test('another layer or another system starts the fields again', async () => {
	const page = await onKey('KeyD');
	page.type('#le-key-name', 'Thumb');
	page.choose('#le-scope', 'linux');
	assert.equal(value(page, '#le-key-name'), '');
	page.type('#le-key-name', 'Thumb');
	page.click('#le-layerbar [data-layer="shift"]');
	assert.equal(value(page, '#le-key-name'), '');
});

test("a dead key's rule under way stays, and is not another dead key's", async () => {
	const page = await openSource(DEAD_KEYS);
	await page.selectKey('KeyA');
	await page.openTool('dead_keys');
	page.click('[data-dead="acute"]');
	page.type('#le-rule-input', 'a');
	page.type('#le-rule-output', 'á');
	page.choose('#le-rule-next', 'grave');
	redraw(page);
	assert.equal(value(page, '#le-rule-input'), 'a');
	assert.equal(value(page, '#le-rule-output'), 'á');
	assert.equal(value(page, '#le-rule-next'), 'grave');
	page.click('[data-dead="grave"]');
	assert.equal(value(page, '#le-rule-input'), '');
	assert.equal(value(page, '#le-rule-next'), '');
});

test("a magic key's rule under way stays", async () => {
	const page = await openSource(`
[[magic]]
id = "star"
rules = [{ after = "a", types = "b" }]
${layer('base', [], 'KeyA = { magic = "star" }')}`);
	await page.selectKey('KeyA');
	page.type('#le-magic-after', 'q');
	page.type('#le-magic-types', 'u');
	page.click('#le-copy');
	assert.equal(value(page, '#le-magic-after'), 'q');
	assert.equal(value(page, '#le-magic-types'), 'u');
	page.click('#le-magic-add');
	assert.equal(value(page, '#le-magic-after'), '');
});

test('a panel opened by the redraw keeps what it was drawn with', async () => {
	const page = await tool('modifiers');
	await page.openTool('windows');
	assert.equal(value(page, '#le-win-locale'), '');
	await page.openTool('dead_keys');
	assert.equal(value(page, '#le-dead-id'), '');
});

test('a panel opened keeps the text its first field was drawn with', async () => {
	const page = await openSource(`${DEAD_KEYS}
[exports.windows]
locale = "fr-FR"
layout_id = "0000040c"
dll_name = "ergotest"
`);
	await page.openTool('windows');
	assert.equal(value(page, '#le-win-locale'), 'fr-FR');
});

test('a chosen file is not written into the new field, which a browser refuses', async () => {
	const page = await openSource(`
[[magic]]
id = "star"
rules = [{ after = "a", types = "b" }]
${layer('base', [], 'KeyA = { magic = "star" }')}`);
	await page.selectKey('KeyA');
	page.get('#le-magic-file').value = 'C:\\fakepath\\rules.json';
	redraw(page);
	assert.equal(value(page, '#le-magic-file'), '');
});
