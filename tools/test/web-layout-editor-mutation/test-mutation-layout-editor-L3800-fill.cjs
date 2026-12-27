// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-L3800-fill.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Fill and Windows Panels
 * DESCRIPTION:
 * The « Fill a layer » tool as it is drawn, before and after the layouts are
 * listed, and the flags and special-function keys the Windows tool opens with.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { outline, choices, undoStep } = require('../lib/mutation-l3800-panels.cjs');

const NO_START = { startFrom: undefined };
const TITLE = ['h2', 'Fill a layer from a layout'];
const NOTE = [
	'p class=le-note',
	'Copies one level of another layout (QWERTY, AZERTY or a catalog layout) into the ' +
		'selected layer, dead keys included.'
];
const panel = (page) => outline(page.get('#le-fill'));

async function filling(host = {}) {
	const page = await boot({ host: { ...NO_START, ...host } });
	await page.openTool('fill');
	return page;
}

async function listed(host) {
	const page = await filling(host);
	page.click('#le-fill-load');
	await page.settle();
	return page;
}

test('before the layouts are listed the panel offers to list them', async () => {
	const page = await filling();
	assert.deepEqual(panel(page), [
		'section class=le-panel id=le-fill',
		TITLE,
		NOTE,
		['button type=button id=le-fill-load', 'List the layouts']
	]);
});

test('once listed, the panel takes a layout, a level and fills the layer shown', async () => {
	const page = await listed();
	const [name, title, note, source, level, apply, ...more] = panel(page);
	assert.deepEqual([name, title, note], ['section class=le-panel id=le-fill', TITLE, NOTE]);
	assert.deepEqual(source.slice(0, 2), ['label class=le-field', 'Layout']);
	assert.equal(source[2][0], 'select id=le-fill-source holds:qwerty');
	assert.deepEqual(level.slice(0, 2), ['label class=le-field', 'Level taken']);
	assert.deepEqual(level[2], [
		'select id=le-fill-level holds:base',
		['option value=base', 'Base'],
		['option value=shift', 'Shift'],
		['option value=altgr', 'AltGr'],
		['option value=shift_altgr', 'Shift + AltGr'],
		['option value=command', 'Shortcuts (Ctrl / Command)']
	]);
	assert.deepEqual(apply, ['button type=button id=le-fill-apply', 'Fill the layer base']);
	assert.deepEqual(more, []);
});

test('a catalog refused is said above the choices', async () => {
	const page = await listed({
		loadSources: () => Promise.reject({ code: 'registry_unavailable', path: '500' })
	});
	const [, , , error, source] = panel(page);
	assert.equal(error[0], 'p class=le-message error');
	assert.match(error[1], /\(500\)$/);
	assert.equal(source[2][0], 'select id=le-fill-source holds:qwerty');
});

test('a host with no catalog lists the built-in references and says nothing', async () => {
	const page = await listed({ loadSources: undefined });
	assert.deepEqual(
		choices(page, '#le-fill-source').map(([id]) => id),
		['qwerty', 'azerty']
	);
	assert.equal(page.$('#le-fill .le-message'), null);
});

test('filling is one step, named after the layer', async () => {
	const page = await listed();
	page.click('#le-fill-apply');
	page.answer(true);
	await page.settle();
	assert.equal(undoStep(page), 'fill level base');
});

const WINDOWS = `
[windows]
flags = ["kllf_altgr", "kllf_shiftlock"]
`;

test('the Windows tool opens on the flags of the layout, or on none', async () => {
	const page = await openSource(layer('base', [], 'KeyA = { text = "a" }') + WINDOWS);
	await page.openTool('windows');
	const field = () => outline(page.get('#le-win-flags'));
	assert.deepEqual(field(), [
		'input type=text id=le-win-flags placeholder=kllf_altgr holds:kllf_altgr, kllf_shiftlock'
	]);
	const bare = await boot();
	await bare.openTool('windows');
	assert.equal(bare.get('#le-win-flags').value, '');
	assert.equal(plain(bare.doc().windows), undefined);
});

test('a special function is put on a physical key, named as on the board', async () => {
	const page = await boot();
	await page.openTool('windows');
	const keys = choices(page, '#le-nls-key');
	assert.equal(keys.length, 111);
	assert.deepEqual(keys[0], ['Escape', 'Esc']);
	assert.equal(
		keys.some(([value]) => value === 'MouseLeft'),
		false
	);
});
