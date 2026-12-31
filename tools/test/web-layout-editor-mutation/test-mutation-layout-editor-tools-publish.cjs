// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-publish.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Publication to the Studio
 * DESCRIPTION:
 * The open tabs the editor hands to the Comparer and the Optimizer: when they
 * are sent, under which ids, what happens to a tab that cannot be analyzed,
 * and what « Compare » and « Optimize » receive.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');

const STORED = 'ergopti.studio.editor_layouts.v1';
const DELAY = 300;
const NAME = 'My layout (based on Ergopti)';

/** A page whose host records what it is asked, and every publication made. */
async function publishing() {
	const got = [];
	const page = await boot({
		host: {
			compare: (layout) => void got.push(['compare', plain(layout)]),
			optimize: (layout) => void got.push(['optimize', plain(layout)])
		}
	});
	const sent = [];
	page.window.addEventListener('ergopti-studio:editor-layouts', (event) =>
		sent.push(plain(event.detail).map(({ id, name }) => [id, name]))
	);
	return { page, got, sent };
}

/** Renames the shown layout through its details, as one edit. */
async function rename(page, name) {
	await page.openTool('details');
	page.type('#le-name', name);
}

/** Opens another tab holding a layout of the same id. */
async function openAgain(page) {
	const layout = page.run(
		'LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc(window.layoutEditor.current())'
	);
	await page.editor.openLayout(layout);
}

const hand = (page, id) => page.fire(`#la-panel-${id}`, 'click');

test('the open tabs are sent once the delay has passed, under an editor_ id', async () => {
	const { page, sent } = await publishing();
	await page.advance(DELAY - 1);
	assert.deepEqual(sent, []);
	await page.advance(1);
	assert.deepEqual(sent, [[['editor_ergopti_custom', NAME]]]);
	const [stored] = JSON.parse(page.env.storage.items.get(STORED));
	assert.equal(stored.id, 'editor_ergopti_custom');
	assert.ok(stored.rows.KeyA);
});

test('edits close together are sent once, and an unchanged list not again', async () => {
	const { page, sent } = await publishing();
	await page.advance(DELAY);
	await rename(page, 'One');
	await page.advance(DELAY - 100);
	await rename(page, 'Two');
	await page.advance(DELAY - 1);
	assert.equal(sent.length, 1);
	await page.advance(1);
	assert.deepEqual(sent[1], [['editor_ergopti_custom', 'Two']]);
	page.editor.render();
	await page.advance(DELAY);
	assert.equal(sent.length, 2);
});

test('tabs of the same layout id are numbered apart', async () => {
	const { page, sent } = await publishing();
	await openAgain(page);
	await openAgain(page);
	await page.advance(DELAY);
	assert.deepEqual(
		sent[sent.length - 1].map(([id]) => id),
		['editor_ergopti_custom', 'editor_ergopti_custom_2', 'editor_ergopti_custom_3']
	);
});

test('a tab that cannot be analyzed is left out, and the console says why', async () => {
	for (const [thrown, reason] of [
		["{ code: 'source_platform' }", 'source_platform'],
		["new Error('no rows')", 'no rows']
	]) {
		const { page, sent } = await publishing();
		page.run(`LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc = () => { throw ${thrown}; };`);
		await page.advance(DELAY);
		assert.deepEqual(sent, [[]]);
		const said = page.env.console.map((entry) => JSON.stringify(entry));
		assert.ok(
			// The page's log spells it the British way; either spelling is accepted.
			said.some((line) => new RegExp(`tab 0 is not analy.ed \\(${reason}\\)`).test(line)),
			said.join('\n')
		);
	}
});

test('« Compare » and « Optimize » receive the entry the other pages list', async () => {
	const { page, got, sent } = await publishing();
	await page.advance(DELAY);
	for (const id of ['compare', 'optimize']) {
		await rename(page, `Named for ${id}`);
		hand(page, id);
		// Sent at once, without waiting for the delay, so the other page finds it.
		assert.deepEqual(sent[sent.length - 1], [['editor_ergopti_custom', `Named for ${id}`]]);
		const [asked, layout] = got[got.length - 1];
		assert.equal(asked, id);
		assert.equal(layout.id, 'editor_ergopti_custom');
		assert.equal(layout.name, `Named for ${id}`);
	}
	const count = sent.length;
	await page.advance(DELAY);
	assert.equal(sent.length, count);
});

test('the shown tab is the one compared and optimized', async () => {
	const { page, got } = await publishing();
	await openAgain(page);
	hand(page, 'compare');
	hand(page, 'optimize');
	assert.deepEqual(
		got.map(([, layout]) => layout.id),
		['editor_ergopti_custom_2', 'editor_ergopti_custom_2']
	);
});

test('a tab that was not sent is compared as a copy, and cannot be optimized', async () => {
	const { page, got } = await publishing();
	page.run("LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc = () => { throw new Error('no'); };");
	await page.advance(DELAY);
	hand(page, 'compare');
	assert.equal(got.length, 1);
	assert.equal(got[0][1].id, 'ergopti_custom');
	const said = page.env.console.map((entry) => JSON.stringify(entry));
	assert.ok(
		said.some((line) => line.includes('compared as a copy')),
		said.join('\n')
	);
	assert.throws(
		() => hand(page, 'optimize'),
		/the shown tab \(ergopti_custom\) is not published to the Optimiser/
	);
	assert.equal(got.length, 1);
});

test('a host without them gets neither button', async () => {
	const page = await boot();
	assert.equal(page.$('#la-panel-compare'), null);
	assert.equal(page.$('#la-panel-optimize'), null);
});
