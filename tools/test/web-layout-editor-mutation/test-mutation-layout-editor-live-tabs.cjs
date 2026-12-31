// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-live-tabs.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What a Change of Layout Leaves Behind
 * DESCRIPTION:
 * Which layout the analysis is told it reads, what opening a file or showing
 * another tab forgets, and what the field being typed in keeps when its
 * document is left.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { exported } = require('../lib/mutation-layout-editor-open-save.cjs');
const { layer } = require('../lib/mutation-layout-editor-tools.cjs');

const source = (id) =>
	[
		'format = "ergopti-layout"\nversion = 1\n',
		`[layout]\nid = "${id}"\nname = "${id}"\n[physical]\nbase = "iso"\n`,
		layer('base', [], 'KeyA = { text = "a" }')
	].join('');

// The page mounted again, keeping the layout number the analysis is updated with.
const CAPTURE = `
	window.__lineages = [];
	const create = LAYOUT_ANALYSIS_PANEL.create;
	LAYOUT_ANALYSIS_PANEL.create = (options) => {
		const panel = create(options);
		const update = panel.update.bind(panel);
		panel.update = (doc, lineage) => { __lineages.push(lineage); update(doc, lineage); };
		return panel;
	};
	const root = document.getElementById('layout-editor');
	root.replaceChildren();
	window.__editor = LayoutEditorPage.mount(root, { initial: window.__initial });
`;

async function mounted() {
	const page = await boot();
	page.window.__initial = source('first');
	page.run(CAPTURE);
	await page.settle();
	page.lineage = () => page.run('__lineages[__lineages.length - 1]');
	page.open = async (id) => {
		page.window.__text = source(id);
		page.run('__editor.open("file.toml", __text)');
		await page.settle();
	};
	return page;
}

async function typeOn(page, code, text) {
	await page.selectKey(code);
	page.choose('#le-kind', 'text');
	page.type('#le-text', text);
	page.click('#le-apply');
}

// ====================================
// ======= 1/ Which layout ============
// ====================================

test('a tab keeps its layout number through edits, a new layout gets one of its own', async () => {
	const page = await mounted();
	const first = page.lineage();
	await typeOn(page, 'KeyB', 'q');
	assert.equal(page.lineage(), first);
	const seen = [first];
	page.click('#le-tab-add');
	await page.settle();
	seen.push(page.lineage());
	await page.open('second');
	seen.push(page.lineage());
	page.click('#le-tab-add');
	await page.settle();
	seen.push(page.lineage());
	await page.open('third');
	seen.push(page.lineage());
	assert.equal(new Set(seen).size, seen.length, seen.join(' '));
	page.click('[data-tab="0"]');
	assert.equal(page.lineage(), first);
});

// =========================================
// ======= 2/ What is forgotten ============
// =========================================

test('an opened file is one step Undo takes back, unmarked, with no key chosen', async () => {
	const page = await mounted();
	await page.selectKey('KeyA');
	await page.open('second');
	assert.deepEqual(
		page.tabs().map((tab) => tab.name),
		['second']
	);
	assert.equal(page.$('.le-selected'), null);
	assert.equal(page.$('#le-convert-approximate'), null);
	page.click('#le-undo');
	assert.equal(page.run('__editor.current().layout.id'), 'first');
});

test('another tab shows no chosen key and no « Start from »', async () => {
	const page = await mounted();
	page.click('#le-tab-add');
	await page.settle();
	assert.ok(page.$('#le-start'));
	await page.selectKey('KeyA');
	page.click('[data-tab="0"]');
	assert.equal(page.$('#le-start'), null);
	assert.equal(page.$('.le-selected'), null);
});

test('clicking the tab shown keeps what is chosen', async () => {
	const page = await mounted();
	await page.selectKey('KeyA');
	page.click('[data-tab="0"]');
	assert.ok(page.$('.le-selected'));
});

// ================================================
// ======= 3/ The field being typed in ============
// ================================================

/** The name field of « Details », holding a typed text not committed yet. */
async function typing(page, value) {
	await page.openTool('details');
	const name = page.get('#le-name');
	name.focus();
	name.value = value;
	// A browser fires « change » when an edited field loses the focus.
	name.addEventListener('blur', () => page.fire(name, 'change'), { once: true });
}

test('a typed name is committed before the layout is duplicated', async () => {
	const page = await mounted();
	await typing(page, 'Typed');
	page.fire('[data-duplicate-tab="0"]', 'click');
	assert.deepEqual(
		page.tabs().map((tab) => tab.name),
		['Typed •', 'Typed (copy) •']
	);
});

test('a typed name is committed before « + » opens a tab', async () => {
	const page = await mounted();
	await typing(page, 'Typed');
	page.fire('#le-tab-add', 'click');
	await page.settle();
	page.click('[data-tab="0"]');
	assert.equal(page.run('__editor.current().layout.name'), 'Typed');
});

test('an empty tab name keeps its field while the refusal is shown', async () => {
	const page = await mounted();
	page.dblclick('[data-tab="0"]');
	page.type('#le-tab-rename', ' ', { change: false });
	page.press('#le-tab-rename', 'Enter');
	await page.advance(10);
	assert.ok(page.$('#le-tab-rename'));
	assert.equal(page.message().kind, 'error');
});

test('a typed name stays with its own layout when a file is opened', async () => {
	const page = await mounted();
	await typing(page, 'Typed');
	await page.open('second');
	assert.equal(page.run('__editor.current().layout.name'), 'second');
	page.click('#le-undo');
	assert.equal(page.run('__editor.current().layout.name'), 'Typed');
});

test('a typed name stays with its own layout when another tab is shown', async () => {
	const page = await mounted();
	page.click('#le-tab-add');
	await page.settle();
	await typing(page, 'Typed');
	page.fire('[data-tab="0"]', 'click');
	assert.equal(page.run('__editor.current().layout.name'), 'first');
	page.click('[data-tab="1"]');
	assert.equal(page.run('__editor.current().layout.name'), 'Typed');
});

test('a start copy that loses something says what it lost', async () => {
	const first = await exported(await boot(), 'macos_iso');
	// A file the exact conversion refuses, so the copy is the approximate one.
	const refused = first.bytes.toString().replace('defaultIndex="0"', 'defaultIndex="1"');
	const page = await boot({
		host: {
			startFrom: 'odd',
			loadSources: () =>
				Promise.resolve([{ id: 'odd', name: 'Odd', convention: 'iso', text: refused }])
		}
	});
	await page.until(() => page.$('#le-lost'));
	assert.match(page.text('#le-lost'), /Left and right modifiers are merged/);
	assert.equal(page.tabs()[0].name, 'My layout (based on Odd)');
});

// ============================================
// ======= 4/ Closing and saving ==============
// ============================================

/** Two tabs: « first » and a blank one, the blank one shown. */
async function two() {
	const page = await mounted();
	page.click('#le-tab-add');
	await page.settle();
	return page;
}

const names = (page) => page.tabs().map((tab) => tab.name);

test('closing another tab commits the typed name and keeps the shown layout', async () => {
	const page = await two();
	await typing(page, 'Typed');
	page.fire('[data-close-tab="0"]', 'click');
	assert.deepEqual(names(page), ['Typed •']);
	assert.equal(page.tabs()[0].current, true);
});

test('closing a tab after the shown one leaves the shown one in place, still unsaved', async () => {
	const page = await two();
	page.click('[data-tab="0"]');
	await typeOn(page, 'KeyB', 'q');
	page.click('[data-close-tab="1"]');
	assert.deepEqual(names(page), ['first •']);
	assert.equal(page.tabs()[0].current, true);
});

test('closing a tab before the shown one keeps the shown layout', async () => {
	const page = await two();
	page.click('#le-tab-add');
	await page.settle();
	page.click('[data-tab="1"]');
	await page.open('middle');
	page.click('[data-close-tab="0"]');
	assert.equal(page.run('__editor.current().layout.id'), 'middle');
	assert.equal(page.tabs()[0].current, true);
});

test('closing the shown tab never hands its typed name to another layout', async () => {
	const page = await two();
	await typing(page, 'Typed');
	page.fire('[data-close-tab="1"]', 'click');
	assert.deepEqual(names(page), ['first']);
});

const REFUSAL = `Object.assign(new Error('full'), { code: 'zzz_store' })`;

test('tabs that cannot be packed or stored say why', async () => {
	const page = await boot();
	page.run(`LayoutEditorWorkspace.backup = () => { throw ${REFUSAL}; };`);
	page.click('#le-tabs-export');
	assert.deepEqual(page.message(), { kind: 'error', text: 'Refused (zzz_store).' });
	page.run(`LayoutEditorWorkspace.serialize = () => { throw ${REFUSAL}; };`);
	await typeOn(page, 'KeyB', 'q');
	await page.advance(5000);
	assert.equal(page.get('#le-autosave').getAttribute('class'), 'le-autosave failed');
	assert.match(page.text('#le-autosave'), /Refused \(zzz_store\)\./);
});
