// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-magic-create.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Creating a Magic Table From a Key
 * DESCRIPTION:
 * « Create the table » makes the table and leaves the key as it was being
 * edited: « Magic key » stays chosen, with the table's name and the key's text.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

/** KeyA, a text key, turned into a magic key and not applied. */
async function choosing() {
	const page = await openSource(layer('base', [], 'KeyA = { text = "a" }, KeyB = { text = "b" }'));
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'magic');
	page.type('#le-magic-table', 'star');
	page.type('#le-magic-own-text', '*');
	return page;
}

const shown = (page) => [
	page.get('#le-kind').value,
	page.get('#le-magic-table').value,
	page.get('#le-magic-own-text').value
];

test('the kind, the name and the text stay once the table is created', async () => {
	const page = await choosing();
	page.click('#le-magic-table-add');
	assert.deepEqual(
		page.doc().magic.map((entry) => entry.id),
		['star']
	);
	assert.deepEqual(shown(page), ['magic', 'star', '*']);
	page.click('#le-apply');
	assert.equal(page.doc().layers[0].keys.KeyA.magic, 'star');
});

test('a refused table keeps them too, and so does an undo of the created one', async () => {
	const page = await choosing();
	page.type('#le-magic-table', 'Not An Id');
	page.click('#le-magic-table-add');
	assert.equal(page.message().kind, 'error');
	assert.deepEqual(shown(page), ['magic', 'Not An Id', '*']);
	page.type('#le-magic-table', 'star');
	page.click('#le-magic-table-add');
	page.click('#le-undo');
	assert.equal(page.doc().magic, undefined);
	assert.deepEqual(shown(page), ['magic', 'star', '*']);
});

test('another key chosen since starts from its own mapping', async () => {
	const page = await choosing();
	page.click('#le-magic-table-add');
	await page.selectKey('KeyB');
	assert.equal(page.get('#le-kind').value, 'text');
	assert.equal(page.get('#le-text').value, 'b');
});
