// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-second-look.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Small Differences a User Would Meet
 * DESCRIPTION:
 * A refusal that names its cause, text kept while tabs are walked, saves and
 * publications counted, the place of a shortcut in the file, a names table that
 * does not load, and the focus given back to a control of the side panel.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { applyMapping } = require('../lib/mutation-layout-editor-keys.cjs');

const BASE = layer('base', [], 'KeyA = { text = "a" }');

/** A workspace that records the name saved each time; `answer` settles each save. */
function names(answer = () => Promise.resolve()) {
	const saved = [];
	return {
		saved,
		load: () => Promise.resolve(null),
		save: (text) => answer(saved.push(/name = \\"([^"\\]*)/.exec(text)[1]))
	};
}

test('a dead key applied where the layout has none is refused with its place', async () => {
	const page = await openSource(BASE);
	await page.selectKey('KeyB');
	applyMapping(page, 'dead_key');
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'A value is missing or not valid. (layers[0].keys.KeyB.dead_key)'
	});
});

test('a modifier named as a word of the language keeps its name', async () => {
	const page = await openSource(
		'[[modifiers]]\nid = "constructor"\nmode = "held"\nkeys = ["CapsLock"]\n' +
			BASE +
			layer('extra', ['constructor'], 'KeyA = { text = "x" }')
	);
	assert.equal(page.text('[data-layer="extra"]'), 'constructor');
});

test('a first save refused is not tried again before an edit', async () => {
	const workspace = names(() => Promise.reject(new Error('quota')));
	const page = await boot({ host: { startFrom: undefined, workspace } });
	await page.advance(3000);
	assert.equal(workspace.saved.length, 1);
	assert.equal(page.get('#le-autosave').className, 'le-autosave failed');
});

test('edits close together are saved once, as the last one left them', async () => {
	const workspace = names();
	const page = await boot({ host: { startFrom: undefined, workspace } });
	await page.advance(1000);
	await page.openTool('details');
	for (const name of ['One', 'Two', 'Three', 'Four']) {
		page.type('#le-name', name);
		await page.advance(200);
	}
	await page.advance(1000);
	assert.deepEqual(workspace.saved.slice(1), ['Four']);
});

test('Home on the first tab, already chosen, keeps the text typed elsewhere', async () => {
	const page = await openSource(BASE);
	await page.selectKey('KeyA');
	page.type('#le-key-name', 'typed, not applied');
	page.get('#le-tool-tab-details').focus();
	page.press(null, 'Home');
	assert.equal(page.get('#le-key-name').value, 'typed, not applied');
	assert.equal(page.active, page.get('#le-tool-tab-details'));
});

test('a question asked from a control of the side panel gives it the focus back', async () => {
	const page = await openSource(BASE);
	await page.openTool('details');
	const control = page.document.createElement('button');
	page.get('#le-side-slot').append(control);
	page.type('#le-name', 'Edited');
	page.click('#le-new');
	await page.settle();
	control.focus();
	// A screen reader presses a button without moving the focus to it.
	page.fire('[data-start="blank"]', 'click');
	assert.ok(page.question());
	page.answer(false);
	assert.equal(page.active, control);
});

test('a names table that does not load says so instead of searching on', async () => {
	const page = await boot({ failScripts: ['unicode_names.js'] });
	await page.selectKey('KeyA');
	page.type('#le-name-search', 'arrow');
	page.click('#le-name-search-run');
	await page.settle();
	assert.equal(page.text('#le-name-results'), page.t('layout_editor.names.unavailable'));
});

test('an override applied again as it was keeps its place in the file', async () => {
	const page = await openSource(
		'[[shortcuts]]\nkey = "KeyA"\nmodifiers = ["control"]\nsend_key = "KeyC"\n' +
			'send_modifiers = ["control"]\n[remap]\nCapsLock = ""\n' +
			BASE
	);
	const before = page.source();
	await page.selectKey('KeyA');
	page.click('.le-shortcut-edit');
	page.click('#le-shortcut-add');
	assert.equal(page.source(), before);
});

test('a warning of the store that comes late is shown when it comes', async () => {
	let answer;
	const workspace = names();
	workspace.persist = () => new Promise((resolve) => (answer = resolve));
	const page = await boot({ host: { startFrom: undefined, workspace } });
	await page.advance(1000);
	const saved = page.text('#le-autosave');
	answer(false);
	await page.settle();
	const warning = page.t('layout_editor.tabs.autosave.not_persistent');
	assert.equal(page.text('#le-autosave'), `${saved} ${warning}`);
});

for (const id of ['compare', 'optimize']) {
	test(`« ${id} » leaves no publication behind that a later edit outruns`, async () => {
		const page = await boot({ host: { compare: () => {}, optimize: () => {} } });
		await page.advance(1000);
		const sent = [];
		page.window.addEventListener('ergopti-studio:editor-layouts', (event) =>
			sent.push(plain(event.detail)[0].name)
		);
		await page.openTool('details');
		page.type('#le-name', 'One');
		page.fire(`#la-panel-${id}`, 'click');
		await page.advance(200);
		page.type('#le-name', 'Two');
		await page.advance(150);
		page.type('#le-name', 'Three');
		await page.advance(1000);
		assert.deepEqual(sent, ['One', 'Three']);
	});
}
