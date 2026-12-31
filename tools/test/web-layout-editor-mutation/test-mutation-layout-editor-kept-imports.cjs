// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-kept-imports.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — A Kept Import That Carries Layers
 * DESCRIPTION:
 * An imported .keylayout is kept as it is, even where its file also holds layers:
 * no key, table or preview says a layer of it. And Undo back to such an import
 * leaves nothing typed before in the preview.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, strike, key, output } = require('../lib/mutation-layout-editor-tools.cjs');
const { exported } = require('../lib/mutation-layout-editor-open-save.cjs');

const HOLD =
	'[[tap_holds]]\nkey = "Space"\ntap = { text = "t" }\nhold_modifier = "shift"\n' +
	'threshold_ms = 180\n';

/** A page showing an imported .keylayout, kept as it is. */
async function kept() {
	const file = await exported(await boot(), 'macos_iso');
	const page = await boot();
	await page.openFile('k.keylayout', file.bytes);
	return page;
}

test('the layers beside a kept import are shown on no key and in no table', async () => {
	const page = await kept();
	const layers = layer('base', [], 'KeyQ = { text = "Z" }, AudioVolumeUp = { text = "V" }');
	await page.openFile('b.toml', page.source() + layers);
	assert.ok(page.doc().imported_keylayout);
	assert.equal(page.doc().layers.length, 1);
	const name = page.get('#le-board [data-code="KeyQ"] .keyviz-button').getAttribute('aria-label');
	assert.equal(name, 'row 2, key 2');
	assert.equal(page.text('.le-media [data-code="AudioVolumeUp"]'), '♪+ Volume +');
	const box = page.get('#le-board-table');
	box.open = true;
	page.fire(box, 'toggle');
	assert.equal(page.$$('#le-board-table thead th').length, 1);
});

for (const [when, press] of [
	['typed before', (page) => strike(page, 'Space')],
	[
		'still held',
		(page) => {
			strike(page, 'Space');
			key(page, 'keydown', 'Space');
		}
	]
]) {
	test(`Undo back to a kept import leaves the preview empty, a key ${when} or not`, async () => {
		const blank = (await boot({ host: { startFrom: undefined } })).source();
		const page = await kept();
		await page.openFile('b.toml', blank + HOLD);
		press(page);
		assert.equal(output(page), 't');
		page.click('#le-undo');
		await page.advance(300);
		assert.equal(output(page), '');
	});
}

test('a kept import has no navigation layer to show: the tool opens and says so', async () => {
	const page = await kept();
	const before = page.source();
	page.editor.showNav({});
	await page.settle();
	assert.ok(page.$('#le-navigation'));
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /^This layout has no navigation layer yet/);
	assert.equal(page.source(), before);
});

test('a kept import restored with the tabs keeps its name', async () => {
	const first = await kept();
	await first.advance(1000);
	// Taken for unsaved, the tab would be left alone whatever it holds.
	const stored = JSON.parse(first.stored());
	for (const tab of stored.tabs) tab.dirty = false;
	const page = await boot({ workspace: JSON.stringify(stored) });
	assert.ok(page.doc().imported_keylayout);
	assert.deepEqual(page.tabs(), first.tabs());
	assert.equal(page.source(), first.source());
	assert.equal(page.message(), null);
});
