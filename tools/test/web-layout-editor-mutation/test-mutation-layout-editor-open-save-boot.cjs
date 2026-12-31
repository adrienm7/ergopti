// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-open-save-boot.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page Boot
 * DESCRIPTION:
 * The website's editor page, booted with its real scripts: what it opens on,
 * what « Save » downloads, and the tabs a reload brings back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

// ============================
// ======= 1/ Opening =========
// ============================

test('the page opens on a copy of Ergopti in one tab, with no message', async () => {
	const page = await boot();
	assert.deepEqual(page.tabs(), [{ name: 'My layout (based on Ergopti)', current: true }]);
	assert.equal(page.doc().layout.id, 'ergopti_custom');
	assert.equal(page.message(), null);
	assert.equal(page.question(), null);
});

test('a host with nothing to start from opens a blank layout', async () => {
	const page = await boot({ host: { startFrom: undefined } });
	assert.deepEqual(page.tabs(), [{ name: 'My layout', current: true }]);
	assert.equal(page.doc().layout.id, 'my_layout');
});

// ====================================
// ======= 2/ Saving and reload =======
// ====================================

test('Save downloads the shown layout as its TOML source', async () => {
	const page = await boot();
	page.click('#le-save');
	await page.settle();
	assert.deepEqual(page.message(), { kind: 'ok', text: 'ergopti_custom.toml saved.' });
	const [download] = page.downloads;
	assert.equal(download.name, 'ergopti_custom.toml');
	assert.equal(await download.text(), page.source());
});

test('a reload brings the tabs back with their unsaved key', async () => {
	const page = await boot();
	await page.selectKey('KeyA');
	page.type('#le-text', 'é');
	page.click('#le-apply');
	await page.advance(1000);
	assert.equal(page.text('#le-autosave'), 'Every tab is saved on this device');
	const reloaded = await boot({ database: page.env.database, storage: page.env.storage });
	assert.deepEqual(reloaded.tabs(), [{ name: 'My layout (based on Ergopti) •', current: true }]);
	assert.equal(reloaded.source(), page.source());
});
