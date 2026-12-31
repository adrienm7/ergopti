// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-version-dead-keys.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — A Saved Version's Own Dead Keys
 * DESCRIPTION:
 * « Compare » names each side's dead keys from that side: a dead key the layout
 * renamed or lost since keeps the name the version gave it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const DEAD = `
[[dead_keys]]
id = "acute"
name = "Accent of the version"
terminator = "'"
rules = [{ input = "e", text = "é" }]
${layer('base', [], 'KeyA = { dead_key = "acute" }')}`;

test('a dead key removed since is still said by its name', async () => {
	const page = await openSource(DEAD);
	await page.openTool('versions');
	page.click('#le-version-save');
	await page.settle();
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'text');
	page.type('#le-text', 'a');
	page.click('#le-apply');
	await page.openTool('dead_keys');
	page.click('[data-dead="acute"]');
	page.click('#le-dead-remove');
	assert.deepEqual(page.doc().dead_keys || [], []);
	await page.openTool('versions');
	page.click('#le-version-diff-0');
	const cells = [...page.get('#le-version-diff-table tbody tr').children].map((c) => c.textContent);
	assert.equal(cells[2], page.t('layout_editor.board.dead_key', { name: 'Accent of the version' }));
	assert.equal(cells[3], 'a');
});
