// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Names That Said the Wrong Thing
 * DESCRIPTION:
 * A page that knows no system names the Win/⌘ key as every system prints it, not
 * by its code. The modifier field suggests a key the drivers see. « Compare »
 * names a saved version's dead keys as that version did.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { shared } = require('../../lib/paths.cjs');
const KEYS = require(shared('layouts', 'data', 'keycodes', 'physical_keys.json'));
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { applyMapping } = require('../lib/mutation-layout-editor-keys.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

test('the website names the Win key as each system prints it', async () => {
	const page = await boot();
	await page.selectKey('MetaLeft');
	const titles = page.$$('h2').map((node) => node.textContent);
	assert.ok(titles.includes('Win / ⌘ / Super'), titles.join(' | '));
	const label = page
		.get('#le-board [data-code="MetaRight"] .keyviz-button')
		.getAttribute('aria-label');
	assert.ok(!label.includes('MetaRight'), label);
});

test('the modifier field suggests a key a layout can bind', async () => {
	const page = await boot();
	await page.openTool('modifiers');
	const suggested = page.get('#le-mod-keys').getAttribute('placeholder');
	assert.ok(Object.keys(KEYS.keys).includes(suggested), suggested);
});

test('a saved version names a dead key the layout has lost', async () => {
	const page = await openSource(
		layer('base', [], 'KeyA = { dead_key = "acute" }') +
			'[[dead_keys]]\nid = "acute"\nname = "Old accent"\nterminator = "´"\nrules = []\n'
	);
	await page.openTool('versions');
	page.click('#le-version-save');
	await page.settle();
	await page.selectKey('KeyA');
	applyMapping(page, 'text', { '#le-text': 'a' });
	await page.openTool('dead_keys');
	page.click('[data-dead="acute"]');
	page.click('#le-dead-remove');
	assert.equal(page.doc().dead_keys, undefined);
	await page.openTool('versions');
	page.click('#le-version-diff-0');
	const before = page.get('#le-version-diff-table tbody tr').children[2].textContent;
	assert.ok(before.includes('Old accent'), before);
});
