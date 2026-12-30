// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-arrivals.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What Arrives While the User Is at Work
 * DESCRIPTION:
 * The start layout that arrives after an edit, a layout another Studio tool
 * sends while a name is typed, an undo pressed while a field is edited, and
 * layouts whose names hold no letter an identifier can keep.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { SAMPLES, typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');
const { mapping } = require('../lib/mutation-layout-editor-keys.cjs');

const BASE = layer('base', [], 'KeyA = { text = "a" }, KeyB = { text = "b" }');

const names = (page) => page.tabs().map((tab) => tab.name);

/** Types a layout name without leaving its field, which a browser commits on blur. */
async function typingName(page, text) {
	await page.openTool('details');
	const field = page.get('#le-name');
	field.focus();
	field.value = text;
	field.addEventListener('blur', () => page.fire(field, 'change'), { once: true });
}

/** The shown layout as another Studio tool sends one. */
function sent(page, changes) {
	page.window.__sent = page.editor.current();
	const layout = page.run('LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc(__sent)');
	return Object.assign({}, layout, changes);
}

/** A page whose start layouts arrive only when the test says so. */
async function lateStart(startFrom) {
	let arrive;
	const page = await boot({
		host: (standard) => ({
			...standard,
			startFrom: startFrom || standard.startFrom,
			workspace: undefined,
			loadSources: () => new Promise((resolve) => (arrive = () => resolve(standard.loadSources())))
		})
	});
	page.arrive = async () => {
		arrive();
		await page.settle();
	};
	return page;
}

// ====================================
// ======= 1/ The start layout ========
// ====================================

test('the start layout replaces the untouched blank one when it arrives', async () => {
	const page = await lateStart();
	assert.equal(page.doc().layout.id, 'my_layout');
	await page.arrive();
	assert.equal(page.doc().layout.id, 'ergopti_custom');
});

test('a layout edited, even one undone, is kept when the start layout arrives', async () => {
	const page = await lateStart();
	await typeOnKey(page, 'KeyA', 'é');
	page.click('#le-undo');
	await page.arrive();
	assert.equal(page.doc().layout.id, 'my_layout');
	page.click('#le-redo');
	assert.deepEqual(mapping(page, 'KeyA'), { text: 'é' });
});

test('a start layout the lists do not hold leaves the blank one, without a word', async () => {
	const page = await lateStart('nowhere');
	await page.arrive();
	assert.equal(page.doc().layout.id, 'my_layout');
	assert.equal(page.message(), null);
});

test('« + » lists the layouts to start from, though none was read before', async () => {
	const page = await openSource(BASE);
	page.click('#le-tab-add');
	assert.ok(page.$('#le-start'));
	await page.settle();
	assert.ok(page.get('#le-start-layout').options.length > 10);
	assert.equal(page.text('[data-start="ergopti"]'), 'Ergopti');
});

// ====================================
// ======= 2/ Another tool's layout ===
// ====================================

test('a layout another tool sends opens in its own tab and changes no other', async () => {
	const page = await openSource(BASE);
	await page.openTool('export');
	await typeOnKey(page, 'KeyA', 'é');
	await page.editor.openLayout(sent(page, { name: 'First' }));
	page.click('[data-close-tab="1"]');
	page.answer(true);
	await typingName(page, 'Typed');
	await page.editor.openLayout(sent(page, { name: 'Sent' }));
	await page.settle();
	assert.deepEqual(names(page), ['Typed •', 'Sent •']);
	assert.equal(page.tabs()[1].current, true);
	assert.equal(page.message(), null);
});

test('an unsaved layout stays marked when another tool sends one', async () => {
	const page = await openSource(BASE);
	await typeOnKey(page, 'KeyA', 'é');
	await page.editor.openLayout(sent(page, { name: 'Sent' }));
	assert.deepEqual(names(page), ['Bench •', 'Sent •']);
});

test('an install asked by another tool keeps the export format chosen before', async () => {
	const page = await openSource(BASE, {
		host: { platform: 'macos', install: () => Promise.resolve({}) }
	});
	await page.openTool('export');
	page.choose('#le-export-format', 'kalamine');
	await page.editor.openLayout(sent(page), { action: 'install' });
	assert.equal(page.question(), page.t('layout_editor.install_confirm'));
	assert.equal(page.get('#le-export-format').value, 'kalamine');
});

// ====================================
// ======= 3/ Names without a letter ==
// ====================================

test('a layout named without a letter still gets an identifier', async () => {
	const page = await openSource(BASE);
	await page.editor.openLayout(sent(page, { id: '★', name: '★' }));
	assert.equal(page.message(), null);
	assert.deepEqual([page.doc().layout.id, page.doc().layout.name], ['layout', '★']);
	await page.openFile('☆.kb', SAMPLES.rows);
	assert.equal(page.doc().layout.id.startsWith('layout'), true);
	assert.equal(page.doc().layout.name, '☆');
});

// ====================================
// ======= 4/ Undo and the console ====
// ====================================

test('Undo takes back the name still being typed, not the edit before it', async () => {
	const page = await openSource(BASE);
	await typeOnKey(page, 'KeyA', 'é');
	await typingName(page, 'Typed');
	// As Safari does: pressing a button leaves the focus in the field.
	page.fire('#le-undo', 'click');
	assert.equal(page.doc().layout.name, 'Bench');
	assert.deepEqual(mapping(page, 'KeyA'), { text: 'é' });
});

test('a tab that cannot be analyzed is said once in the console, not at each edit', async () => {
	const page = await boot();
	await page.advance(1000);
	page.run("LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc = () => { throw new Error('no rows'); };");
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(1000);
	page.editor.render();
	await page.advance(1000);
	const said = page.env.console.filter(({ text }) => /tab 0 is not analy.ed/.test(text));
	assert.equal(said.length, 1);
});
