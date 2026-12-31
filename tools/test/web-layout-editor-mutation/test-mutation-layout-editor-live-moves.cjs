// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-live-moves.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Best Moves and Tab Names
 * DESCRIPTION:
 * A best swap or cycle of the analysis applied to the layout, on a layout with
 * and without a Shift layer, and the name field of a tab beyond the plain
 * rename of the shown one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer } = require('../lib/mutation-layout-editor-tools.cjs');

const HEAD = [
	'format = "ergopti-layout"\nversion = 1\n',
	'[layout]\nid = "bench"\nname = "Bench"\n[physical]\nbase = "iso"\n'
].join('');
const BASE = layer(
	'base',
	[],
	'KeyA = { text = "a" }, KeyS = { text = "s" }, KeyD = { text = "d" }'
);
const SHIFT = layer(
	'shift',
	['shift'],
	'KeyA = { text = "A" }, KeyS = { text = "S" }, KeyD = { text = "D" }'
);

// The page mounted again, keeping the listener the analysis panel applies with.
const CAPTURE = `
	const create = LAYOUT_ANALYSIS_PANEL.create;
	LAYOUT_ANALYSIS_PANEL.create = (options) => {
		window.__swap = options.onSwap;
		return create(options);
	};
	const root = document.getElementById('layout-editor');
	root.replaceChildren();
	window.__editor = LayoutEditorPage.mount(root, { initial: window.__initial });
`;

async function mounted(source) {
	const page = await boot();
	page.window.__initial = source;
	page.run(CAPTURE);
	await page.settle();
	page.swap = (codes) => page.run(`__swap(${JSON.stringify(codes)})`);
	page.texts = (id) => {
		const layers = page.run('__editor.current().layers');
		const found = layers.find((each) => each.id === id);
		return ['KeyA', 'KeyS', 'KeyD'].map((code) => found.keys[code].text).join('');
	};
	page.step = () => page.get('#le-undo').getAttribute('aria-label').split(' (')[0];
	return page;
}

// =================================
// ======= 1/ Best moves ===========
// =================================

test('a swap exchanges two keys and their capitals in one step', async () => {
	const page = await mounted(HEAD + BASE + SHIFT);
	page.swap(['KeyA', 'KeyS']);
	assert.equal(page.texts('base'), 'sad');
	assert.equal(page.texts('shift'), 'SAD');
	assert.equal(page.step(), 'Undo: move a ↔ s');
});

test('a cycle of three carries each key to the next, the last to the first', async () => {
	const page = await mounted(HEAD + BASE + SHIFT);
	page.swap(['KeyA', 'KeyS', 'KeyD']);
	assert.equal(page.texts('base'), 'das');
	assert.equal(page.texts('shift'), 'DAS');
	assert.equal(page.step(), 'Undo: move a → s → d');
});

test('a layout without a Shift layer moves its base characters alone', async () => {
	const page = await mounted(HEAD + BASE);
	page.swap(['KeyA', 'KeyS']);
	assert.equal(page.texts('base'), 'sad');
	assert.equal(page.message(), null);
});

test('a move of one key or of four is refused and changes nothing', async () => {
	const page = await mounted(HEAD + BASE + SHIFT);
	for (const codes of [['KeyA'], ['KeyA', 'KeyS', 'KeyD', 'KeyF']]) {
		assert.throws(() => page.swap(codes), {
			message: `layout editor: a best move has 2 or 3 keys, not ${codes.length}`
		});
	}
	assert.equal(page.texts('base'), 'asd');
	assert.equal(page.get('#le-undo').disabled, true);
});

// ==================================
// ======= 2/ Tab names =============
// ==================================

/** Two tabs, the second shown: the opened layout and a copy of it. */
async function twoTabs() {
	const page = await boot({ host: { startFrom: undefined, initial: HEAD + BASE } });
	page.click('[data-duplicate-tab="0"]');
	page.names = () => page.tabs().map((tab) => tab.name);
	return page;
}

test('renaming a tab that is not shown shows it and renames its layout', async () => {
	const page = await twoTabs();
	const before = page.names();
	page.press('[data-tab="0"]', 'F2');
	page.type('#le-tab-rename', 'Zed', { change: false });
	page.press('#le-tab-rename', 'Enter');
	assert.deepEqual(page.names(), ['Zed •', before[1]]);
	assert.equal(page.tabs()[0].current, true);
	assert.equal(page.doc().layout.name, 'Zed');
	page.click('[data-tab="1"]');
	assert.equal(page.doc().layout.name, 'Bench (copy)');
});

test('a name field left after Enter or Escape renames nothing more', async () => {
	const page = await twoTabs();
	for (const key of ['Enter', 'Escape']) {
		page.dblclick('[data-tab="1"]');
		const field = page.get('#le-tab-rename');
		field.value = key;
		page.press(field, key);
		field.value = 'Late';
		page.fire(field, 'keydown', { key: 'Enter' });
		assert.equal(page.doc().layout.name, 'Enter', key);
	}
});

test('the name field is a text field with its own class, focused with its text selected', async () => {
	const page = await twoTabs();
	// A browser's select() selects the text; it need not move the focus.
	const selected = [];
	const proto = Object.getPrototypeOf(page.get('#le-undo'));
	proto.select = function select() {
		selected.push(this.id);
	};
	page.dblclick('[data-tab="1"]');
	const field = page.get('#le-tab-rename');
	assert.equal(field.type, 'text');
	assert.equal(field.getAttribute('class'), 'le-layout-tab-rename');
	assert.equal(page.active, field);
	assert.deepEqual(selected, ['le-tab-rename']);
});

test('a field being typed in is committed before its tab turns into a name field', async () => {
	const page = await twoTabs();
	await page.openTool('details');
	const name = page.get('#le-name');
	name.focus();
	name.value = 'Typed';
	// A browser fires « change » when an edited field loses the focus.
	name.addEventListener('blur', () => page.fire(name, 'change'), { once: true });
	page.fire('[data-tab="0"]', 'dblclick');
	assert.equal(page.active, page.get('#le-tab-rename'));
	page.press('#le-tab-rename', 'Escape');
	page.click('[data-tab="1"]');
	assert.equal(page.doc().layout.name, 'Typed');
});

test('renaming the shown tab keeps the chosen key', async () => {
	const page = await twoTabs();
	await page.selectKey('KeyS');
	page.dblclick('[data-tab="1"]');
	page.type('#le-tab-rename', 'Zed', { change: false });
	page.press('#le-tab-rename', 'Enter');
	assert.ok(page.key('KeyS').classList.contains('le-selected'));
});

test('renaming another tab keeps the unsaved mark of the one left', async () => {
	const page = await boot({ host: { startFrom: undefined, initial: HEAD + BASE } });
	page.click('#le-tab-add');
	await page.settle();
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'text');
	page.type('#le-text', 'q');
	page.click('#le-apply');
	page.press('[data-tab="0"]', 'F2');
	page.type('#le-tab-rename', 'mutated', { change: false });
	page.press('#le-tab-rename', 'Enter');
	assert.deepEqual(
		page.tabs().map((tab) => tab.name),
		['mutated •', 'My layout •']
	);
});

// ============================================
// ======= 3/ Scopes and names ================
// ============================================

const DEAD = [
	'[[dead_keys]]\nid = "acute"\nname = "Acute"\nterminator = "´"\n',
	'rules = [{ input = "a", text = "á" }]\n'
].join('');
const WITH_DEAD = layer(
	'base',
	[],
	'KeyA = { text = "a" }, KeyS = { text = "s" }, KeyD = { dead_key = "acute" }'
);

test('a move names a dead key by its accent', async () => {
	const page = await mounted(HEAD + DEAD + WITH_DEAD);
	page.swap(['KeyA', 'KeyD']);
	assert.equal(page.step(), 'Undo: move a ↔ ´');
});

test('a move at one system’s scope overrides there and names what that system types', async () => {
	const page = await mounted(HEAD + BASE + SHIFT);
	page.choose('#le-scope', 'windows');
	page.swap(['KeyA', 'KeyS']);
	const base = () => page.run('__editor.current().layers').find((each) => each.id === 'base');
	assert.equal(base().keys.KeyA.text, 'a');
	assert.equal(base().platform_keys.windows.KeyA.text, 's');
	page.swap(['KeyA', 'KeyS']);
	assert.equal(page.step(), 'Undo: move s ↔ a');
});

test('a document opened by the host leaves a field outside the editor focused', async () => {
	const page = await boot();
	const outside = page.document.createElement('input');
	page.document.body.append(outside);
	outside.focus();
	page.editor.open('bench.toml', HEAD + BASE);
	await page.settle();
	assert.equal(page.doc().layout.id, 'bench');
	assert.equal(page.active, outside);
});
