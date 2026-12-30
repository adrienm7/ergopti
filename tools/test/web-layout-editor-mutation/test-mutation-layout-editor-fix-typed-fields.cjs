// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-typed-fields.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What Is Typed in the Panels Stays
 * DESCRIPTION:
 * A redraw of the same layout keeps what was typed in a panel and not applied:
 * it used to empty every field but those of the key editor. An applied, an
 * undone or another key's field starts from the layout again. « Create the
 * table » goes on with the magic key it was opened for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { onKey } = require('../lib/mutation-layout-editor-keys.cjs');

const value = (page, selector) => page.get(selector).value;

/** A page on one tool, its fields typed in and nothing applied. */
async function typedIn(tool, fields) {
	const page = await boot();
	await page.openTool(tool);
	for (const [selector, text] of Object.entries(fields)) page.type(selector, text);
	return page;
}

test('a refused modifier keeps its name and its keys', async () => {
	const page = await typedIn('modifiers', { '#le-mod-id': 'kana', '#le-mod-keys': 'NoSuchKey' });
	page.click('#le-mod-add');
	assert.equal(page.message().kind, 'error');
	assert.equal(value(page, '#le-mod-id'), 'kana');
	assert.equal(value(page, '#le-mod-keys'), 'NoSuchKey');
});

test('an added modifier leaves its fields empty for the next one', async () => {
	const page = await typedIn('modifiers', {
		'#le-mod-id': 'roya',
		'#le-mod-keys': 'IntlBackslash'
	});
	page.click('#le-mod-add');
	assert.deepEqual(plain(page.doc().modifiers), [
		{ id: 'roya', mode: 'held', keys: ['IntlBackslash'] }
	]);
	assert.equal(value(page, '#le-mod-id'), '');
	assert.equal(value(page, '#le-mod-keys'), '');
});

test('the text typed in a tool waits while another one is open', async () => {
	const page = await typedIn('modifiers', { '#le-mod-id': 'roya' });
	await page.openTool('versions');
	await page.openTool('modifiers');
	assert.equal(value(page, '#le-mod-id'), 'roya');
	page.type('#le-mod-id', '');
	await page.openTool('versions');
	await page.openTool('modifiers');
	assert.equal(value(page, '#le-mod-id'), '');
});

test('a key property typed for one key is not given to another', async () => {
	const page = await onKey('KeyD');
	page.type('#le-key-name', 'mine');
	page.click('#le-copy');
	assert.equal(value(page, '#le-key-name'), 'mine');
	await page.selectKey('KeyF');
	assert.equal(value(page, '#le-key-name'), '');
});

test('a created table leaves the key panel on « Magic key », with its name', async () => {
	const page = await onKey('KeyD');
	page.choose('#le-kind', 'magic');
	page.type('#le-magic-table', 'stars');
	page.click('#le-magic-table-add');
	assert.ok(page.doc().magic.some((table) => table.id === 'stars'));
	assert.equal(value(page, '#le-kind'), 'magic');
	assert.equal(value(page, '#le-magic-table'), 'stars');
	page.click('#le-undo');
	assert.equal(value(page, '#le-kind'), 'text');
});
