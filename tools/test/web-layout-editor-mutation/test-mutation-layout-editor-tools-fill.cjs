// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-fill.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Fill a Layer
 * DESCRIPTION:
 * The « Fill from a layout » tool: listing the layouts, the source and level
 * chosen, the question asked before every key of a layer is replaced, and what
 * the panel says when the catalog cannot be read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const NO_START = { startFrom: undefined };

/** A blank page (nothing has listed the sources yet) on the fill tool. */
async function filling(host = {}) {
	const page = await boot({ host: { ...NO_START, ...host } });
	await page.openTool('fill');
	return page;
}

async function listedPage(host) {
	const page = await filling(host);
	page.click('#le-fill-load');
	await page.settle();
	return page;
}

const textOf = (page, layerId, code) => {
	const found = page.doc().layers.find((entry) => entry.id === layerId);
	return found.keys[code] && found.keys[code].text;
};
const options = (page, id) => page.get(id).options.map((o) => [o.value, o.textContent]);

test('the layouts are listed on demand', async () => {
	const page = await filling();
	assert.equal(page.text('#le-fill h2'), 'Fill a layer from a layout');
	assert.equal(
		page.text('#le-fill .le-note'),
		'Copies one level of another layout (QWERTY, AZERTY or a catalog layout) into the ' +
			'selected layer, dead keys included.'
	);
	assert.equal(page.text('#le-fill-load'), 'List the layouts');
	assert.equal(page.$('#le-fill-source'), null);
	assert.equal(page.$('#le-fill-apply'), null);
	page.click('#le-fill-load');
	await page.settle();
	assert.equal(page.$('#le-fill-load'), null);
	assert.deepEqual(options(page, '#le-fill-source').slice(0, 2), [
		['qwerty', 'QWERTY (US)'],
		['azerty', 'AZERTY (FR)']
	]);
	assert.deepEqual(options(page, '#le-fill-level'), [
		['base', 'Base'],
		['shift', 'Shift'],
		['altgr', 'AltGr'],
		['shift_altgr', 'Shift + AltGr'],
		['command', 'Shortcuts (Ctrl / Command)']
	]);
	assert.equal(page.get('#le-fill-level').value, 'base');
	assert.deepEqual(
		page.$$('#le-fill label').map((label) => label.textContent.slice(0, 6)),
		['Layout', 'Level ']
	);
	assert.equal(page.text('#le-fill-apply'), 'Fill the layer base');
	assert.equal(page.get('#le-fill-apply').disabled, false);
	assert.equal(page.$('#le-fill .le-message'), null);
});

test('filling asks first, then replaces the layer by the chosen level, as one step', async () => {
	const page = await listedPage();
	page.choose('#le-fill-source', 'azerty');
	page.choose('#le-fill-level', 'shift');
	const before = page.source();
	page.click('#le-fill-apply');
	assert.equal(
		page.question(),
		'Every key of the layer base is replaced by the chosen level. Continue?'
	);
	page.answer(false);
	assert.equal(page.source(), before);
	page.choose('#le-fill-source', 'azerty');
	page.choose('#le-fill-level', 'shift');
	page.click('#le-fill-apply');
	page.answer(true);
	await page.settle();
	assert.equal(textOf(page, 'base', 'KeyQ'), 'A');
	assert.match(page.get('#le-undo').title, /base/);
	page.click('#le-undo');
	assert.equal(page.source(), before);
});

test('the layer shown is the one filled', async () => {
	const page = await openSource(
		layer('base', [], 'KeyQ = { text = "q" }') + layer('shift', ['shift'], 'KeyQ = { text = "Q" }'),
		{ host: NO_START }
	);
	page.click('[data-layer="shift"]');
	await page.openTool('fill');
	page.click('#le-fill-load');
	await page.settle();
	page.choose('#le-fill-source', 'azerty');
	assert.equal(page.text('#le-fill-apply'), 'Fill the layer shift');
	page.click('#le-fill-apply');
	page.answer(true);
	await page.settle();
	assert.equal(textOf(page, 'shift', 'KeyQ'), 'a');
	assert.equal(textOf(page, 'base', 'KeyQ'), 'q');
});

test('a catalog that cannot be read is said, the references still filling', async () => {
	const page = await listedPage({
		loadSources: () => Promise.reject({ code: 'registry_unavailable', path: '500' })
	});
	const error = page.get('#le-fill .le-message');
	assert.equal(error.getAttribute('class'), 'le-message error');
	assert.match(error.textContent, /\(500\)$/);
	assert.equal(options(page, '#le-fill-source')[0][0], 'qwerty');
});

test('a host without a catalog lists the built-in references alone', async () => {
	const page = await listedPage({ loadSources: undefined });
	assert.deepEqual(
		options(page, '#le-fill-source').map(([id]) => id),
		['qwerty', 'azerty']
	);
	assert.equal(page.$('#le-fill .le-message'), null);
});
