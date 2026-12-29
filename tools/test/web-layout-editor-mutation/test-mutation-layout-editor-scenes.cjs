// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-scenes.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Edits a User Could Lose or Misread
 * DESCRIPTION:
 * An import that arrives while a field is typed in or a layout is unsaved, a
 * save refused while another edit waits, moves made for one system, and what
 * the table and the comparison say of a dead key or of one system's key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');
const {
	onKey,
	applyMapping,
	mapping,
	undoStep
} = require('../lib/mutation-layout-editor-keys.cjs');

const BASE = layer('base', [], 'KeyA = { text = "a" }, KeyB = { text = "b" }');
const DEAD =
	layer('base', [], 'KeyA = { dead_key = "acute" }, KeyB = { text = "b" }') +
	'[[dead_keys]]\nid = "acute"\nname = "Acute accent"\nterminator = "´"\n' +
	'rules = [{ input = "a", text = "á" }]\n';

const names = (page) => page.tabs().map((tab) => tab.name);

/** Two files given to « Import… », the focus left where it was. */
async function importTwo(page) {
	const source = page.source();
	const file = (name) => ({
		name: `${name}.toml`,
		content: source.replace(/name = "[^"]*"/, `name = "${name}"`)
	});
	await page.chooseFiles('#le-tabs-import-file', [file('One'), file('Two')]);
}

/** Drags one board key onto another with the pointer, as keyviz reads it. */
function drag(page, from, to) {
	const key = (code) => page.get(`#le-board [data-code="${code}"]`);
	page.document.elementFromPoint = () => key(to);
	const start = { button: 0, clientX: 0, clientY: 0 };
	const end = { clientX: 100, clientY: 100 };
	page.fire(key(from).querySelector('.keyviz-button'), 'pointerdown', start);
	page.fire(key(to), 'pointermove', end);
	page.fire(key(to), 'pointerup', end);
}

/** The cells of each row of the board's table, once unfolded. */
async function tableRows(page) {
	const box = page.get('#le-board-table');
	box.open = true;
	page.fire(box, 'toggle');
	await page.settle();
	return page
		.$$('#le-board-table tbody tr')
		.map((row) => row.childNodes.map((cell) => cell.textContent));
}

// ===================================
// ======= 1/ Imports and saves ======
// ===================================

test('an import keeps the unsaved mark of the layout it leaves', async () => {
	const page = await openSource(BASE);
	await typeOnKey(page, 'KeyA', 'é');
	await importTwo(page);
	assert.deepEqual(names(page), ['Bench •', 'One', 'Two']);
});

test('a name typed when an import arrives names its own layout', async () => {
	const page = await openSource(BASE);
	await page.openTool('details');
	const field = page.get('#le-name');
	field.focus();
	field.value = 'Typed';
	// A browser fires « change » when an edited field loses the focus.
	field.addEventListener('blur', () => page.fire(field, 'change'), { once: true });
	await importTwo(page);
	assert.deepEqual(names(page), ['Typed •', 'One', 'Two']);
});

test('an edit made while a save fails is saved as soon as it has failed', async () => {
	const saves = [];
	const save = (text) =>
		new Promise((resolve, reject) => {
			saves.push({ text, reject });
			if (saves.length !== 2) resolve();
		});
	const page = await boot({ host: { workspace: { load: async () => null, save } } });
	await page.advance(1000);
	await typeOnKey(page, 'KeyA', 'é');
	await page.advance(1000);
	await typeOnKey(page, 'KeyB', 'ç');
	await page.advance(1000);
	assert.equal(saves.length, 2);
	saves[1].reject(new Error('quota'));
	await page.settle();
	assert.equal(saves.length, 3);
	assert.ok(saves[2].text.includes('ç'));
	assert.equal(page.get('#le-autosave').className, 'le-autosave saved');
});

// ===================================
// ======= 2/ One system's keys ======
// ===================================

test('a key dragged while editing for macOS moves on macOS alone', async () => {
	const page = await openSource(BASE);
	page.choose('#le-scope', 'macos');
	drag(page, 'KeyA', 'KeyB');
	assert.deepEqual(mapping(page, 'KeyA'), { text: 'a' });
	assert.deepEqual(mapping(page, 'KeyA', 'base', 'macos'), { text: 'b' });
	assert.deepEqual(mapping(page, 'KeyB', 'base', 'macos'), { text: 'a' });
	assert.equal(undoStep(page), 'move a ↔ b');
});

test('the board and its table show what a key does on the system edited', async () => {
	const page = await openSource(BASE);
	await page.selectKey('KeyA');
	page.choose('#le-scope', 'macos');
	applyMapping(page, 'text', { '#le-text': 'é' });
	const spoken = () =>
		page.get('#le-board [data-code="KeyA"] .keyviz-button').getAttribute('aria-label');
	const cell = async () => {
		const rows = await tableRows(page);
		return rows.find(([name]) => name.endsWith('(row 3, key 2)'))[1];
	};
	assert.equal(await cell(), 'é');
	assert.match(spoken(), /^é.*Base é/);
	page.choose('#le-scope', 'linux');
	assert.equal(await cell(), 'a');
	assert.match(spoken(), /^a.*Base a/);
});

// ===================================
// ======= 3/ In words ===============
// ===================================

test('the table says a dead key by its name and leaves an unmapped key empty', async () => {
	const page = await openSource(DEAD);
	const rows = await tableRows(page);
	const said = (place) => rows.find(([name]) => name.endsWith(`(${place})`))[1];
	assert.equal(said('row 3, key 2'), 'dead key Acute accent');
	assert.equal(said('row 3, key 3'), '');
});

test('a comparison says a dead key by its name', async () => {
	const page = await openSource(DEAD);
	await page.openTool('versions');
	page.click('#le-version-save');
	await page.settle();
	await page.selectKey('KeyA');
	applyMapping(page, 'text', { '#le-text': 'é' });
	page.click('#le-version-diff-0');
	const cells = page.$$('#le-version-diff-table tbody td').map((cell) => cell.textContent);
	assert.deepEqual(cells, ['Base', 'dead key Acute accent', 'é']);
});

test('a table told to stay as it is draws nothing again', async () => {
	const page = await openSource(BASE);
	const box = page.get('#le-board-table');
	page.fire(box, 'toggle');
	assert.equal(page.get('#le-board-table'), box);
});

test('the rules an import left out are said under their own table alone', async () => {
	const page = await onKey('KeyB');
	applyMapping(page, 'magic', { '#le-magic-table': 'other' });
	await page.selectKey('Tab');
	applyMapping(page, 'magic', { '#le-magic-table': 'one' });
	page.click('#le-magic-import');
	const content = JSON.stringify({ essentialCorrections: [{ keys: 'ab$', text: 'abc' }] });
	await page.chooseFiles('#le-magic-file', [{ name: 'clever.json', content }]);
	assert.ok(page.$('#le-magic-imported'));
	await page.selectKey('KeyB');
	assert.equal(page.$('#le-magic-imported'), null);
	await page.selectKey('Tab');
	assert.ok(page.$('#le-magic-imported'));
});

test('picking the key itself as the one to act as changes nothing', async () => {
	const page = await onKey('KeyC');
	page.click('#le-shortcut-key-pick');
	page.click(page.key('KeyC'));
	assert.equal(page.get('#le-undo').disabled, true);
	assert.equal(page.message(), null);
	assert.equal(page.get('#le-shortcut-key-pick').getAttribute('aria-pressed'), 'false');
});
