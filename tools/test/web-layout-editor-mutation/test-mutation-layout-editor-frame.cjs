// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-frame.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Frame and Tools
 * DESCRIPTION:
 * What the editor draws around the board: the tool tabs, the « Help » topics,
 * the tab strip icons, the board width, the export format the viewer keeps and
 * the elements it builds without stray words.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { texts, choices } = require('../lib/mutation-layout-editor-keys.cjs');

// ===============================
// ======= 1/ The tools ==========
// ===============================

test('the tool tabs come in their order, details first and help last', async () => {
	const page = await boot();
	assert.deepEqual(texts(page, '.le-tool-tab'), [
		'Layout details',
		'Versions',
		'Layers',
		'Modifiers',
		'Dead keys',
		'Fill from a layout',
		'Navigation layer',
		'Windows options',
		'Export and downloads',
		'Stickers',
		'Help'
	]);
});

test('« Help » explains each task under its own title, in order', async () => {
	const page = await boot();
	await page.openTool('help');
	assert.deepEqual(texts(page, '#le-help h3'), [
		'Start a layout',
		'Change a key',
		'Layers, modifiers and dead keys',
		'Undo a change',
		'Keep a version',
		'See the score while you edit',
		'Save your work',
		'Use the layout'
	]);
	for (const section of page.$$('#le-help .le-help-topic')) {
		const id = section.getAttribute('aria-labelledby');
		const topic = id.replace('le-help-', '');
		const body = section.querySelector('p').textContent;
		assert.equal(section.querySelector('h3').getAttribute('id'), id);
		assert.equal(body, page.t(`layout_editor.help.${topic}_text`));
		assert.doesNotMatch(body, /layout_editor\./);
	}
});

// ===============================
// ======= 2/ The drawing ========
// ===============================

test('each tab strip button draws its own decorative icon', async () => {
	const page = await boot();
	for (const [button, drawing] of [
		[
			'.le-layout-tab-duplicate',
			'M6 2.5h6.5a1 1 0 0 1 1 1V10M3.5 5.5h6a1 1 0 0 1 1 1v6a1 1 0 0 1-1 1h-6a1 1 0 0 1-1-1v-6a1 1 0 0 1 1-1z'
		],
		['.le-layout-tab-close', 'M4.5 4.5l7 7M11.5 4.5l-7 7'],
		['#le-tab-add', 'M8 3v10M3 8h10']
	]) {
		const svg = page.get(`${button} svg`);
		assert.equal(svg.namespaceURI, 'http://www.w3.org/2000/svg', button);
		assert.equal(svg.getAttribute('class'), 'le-tab-icon', button);
		assert.equal(svg.getAttribute('viewBox'), '0 0 16 16', button);
		assert.equal(svg.getAttribute('aria-hidden'), 'true', button);
		assert.equal(svg.getAttribute('focusable'), 'false', button);
		assert.equal(svg.querySelector('path').getAttribute('d'), drawing, button);
	}
});

test('the board is at most fourteen and a half keys of 58 pixels wide', async () => {
	const page = await boot();
	assert.equal(page.get('#le-board').style.maxWidth, '841px');
});

test('a switched-on attribute is written empty, and no stray word is drawn', async () => {
	const page = await boot();
	assert.equal(page.get('#le-undo').getAttribute('disabled'), '');
	assert.equal(page.get('#le-open-file').getAttribute('hidden'), '');
	for (const id of ['details', 'export']) {
		await page.openTool(id);
		const stray = [];
		const walk = (node) => {
			if (node.nodeType === 3 && /^(null|false|undefined)$/.test(node.textContent))
				stray.push(node.parentNode.getAttribute('class'));
			for (const child of node.childNodes) walk(child);
		};
		walk(page.get('#layout-editor'));
		assert.deepEqual(stray, [], id);
	}
});

// ===============================
// ======= 3/ Export format ======
// ===============================

test('the export format the viewer chose is kept and offered first again', async () => {
	const page = await boot();
	await page.openTool('export');
	assert.equal(page.get('#le-export-format').value, 'toml');
	page.choose('#le-export-format', 'kalamine');
	assert.equal(page.env.storage.getItem('ergopti.studio.export_format'), 'kalamine');
	const again = await boot({ storage: { 'ergopti.studio.export_format': 'cmini' } });
	await again.openTool('export');
	assert.equal(again.get('#le-export-format').value, 'cmini');
	assert.ok(choices(again, '#le-export-format').some(([id]) => id === 'cmini'));
});
