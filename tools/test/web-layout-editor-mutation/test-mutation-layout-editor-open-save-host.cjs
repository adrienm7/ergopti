// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-open-save-host.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Names, Differences and Host Actions
 * DESCRIPTION:
 * The default names follow the language when it arrives, versions compare
 * across layers and OSes, and the host's navigation and close actions run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');
const { shared } = require('../../lib/paths.cjs');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const NAV = fs.readFileSync(shared('layouts', 'data', 'layers.recommended.toml'), 'utf8');
const NAME = 'My layout (based on Ergopti)';

const applied = (page) => {
	page.document.dispatchEvent(new page.window.Event('i18n:applied'));
};

/** The page's nav layer, imported through « Navigation ». */
async function importNav(page) {
	await page.openTool('navigation');
	page.choose('#le-nav-hold', 'CapsLock');
	page.click('#le-nav-import');
	await page.chooseFiles('#le-nav-file', [{ name: 'layers.toml', content: NAV }]);
}

async function saveVersion(page, name) {
	await page.openTool('versions');
	page.type('#le-version-name', name);
	page.click('#le-version-save');
}

const diffRows = (page) =>
	page
		.$$('#le-version-diff-table tbody tr')
		.map((row) => row.children.map((cell) => cell.textContent));

// ====================================
// ======= 1/ The language arrives ====
// ====================================

test('a blank layout made before the language arrives takes its translated name', async () => {
	const page = await boot();
	const strings = page.window._i18n_strings;
	const translated = strings['layout_editor.default_name'];
	delete strings['layout_editor.default_name'];
	page.click('#le-tab-add');
	await page.settle();
	assert.equal(page.doc().layout.name, 'layout_editor.default_name');
	strings['layout_editor.default_name'] = translated;
	applied(page);
	assert.equal(page.doc().layout.name, 'My layout');
	assert.equal(page.get('#le-undo').disabled, true);
});

test('the start copy takes its translated name when the language arrives late', async () => {
	let give;
	const workspace = {
		load: () => new Promise((resolve) => (give = resolve)),
		save: async () => {}
	};
	const page = await boot({ host: { workspace } });
	const strings = page.window._i18n_strings;
	const translated = strings['layout_editor.start.copy_name'];
	delete strings['layout_editor.start.copy_name'];
	give(null);
	await page.settle();
	assert.equal(page.doc().layout.name, 'layout_editor.start.copy_name');
	strings['layout_editor.start.copy_name'] = translated;
	applied(page);
	assert.equal(page.doc().layout.name, NAME);
	assert.equal(page.get('#le-undo').disabled, true);
});

test('a layout the user touched keeps its name when the language arrives', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	page.window._i18n_strings['layout_editor.start.copy_name'] = 'Copie de {name}';
	applied(page);
	assert.equal(page.doc().layout.name, NAME);
});

test('a catalog that cannot be listed leaves the blank layout and says so in « Start from »', async () => {
	const page = await boot({
		host: {
			loadSources: async () => Promise.reject({ code: 'registry_unavailable', path: '503' })
		}
	});
	assert.deepEqual(page.tabs(), [{ name: 'My layout', current: true }]);
	page.click('#le-new');
	await page.settle();
	assert.match(page.text('#le-start'), /\(503\)/);
});

// ====================================
// ======= 2/ Version differences =====
// ====================================

test('a layer the layout gained is listed key by key, from nothing', async () => {
	const page = await boot();
	await saveVersion(page, 'bare');
	await importNav(page);
	await page.openTool('versions');
	page.click('#le-version-diff-0');
	const rows = diffRows(page);
	assert.ok(rows.length > 5);
	for (const row of rows) {
		assert.equal(row[2], 'nothing');
		assert.notEqual(row[3], 'nothing');
	}
});

test('a layer the layout lost is named as the version had it', async () => {
	const page = await boot();
	await importNav(page);
	await saveVersion(page, 'full');
	const titles = new Set();
	page.click('#le-undo');
	await page.openTool('versions');
	page.click('#le-version-diff-0');
	for (const row of diffRows(page)) {
		titles.add(row[1]);
		assert.equal(row[3], 'nothing');
	}
	assert.deepEqual(
		[...titles],
		['nav', 'nav (Linux only)', 'nav (macOS only)', 'nav (Windows only)']
	);
});

test('a dead key the layout lost keeps the name the version gave it', async () => {
	const page = await openSource(
		layer('base', [], 'KeyA = { dead_key = "hat" }') +
			'[[dead_keys]]\nid = "hat"\nname = "Circumflex"\nterminator = "^"\nrules = []\n'
	);
	await saveVersion(page, 'before');
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'text');
	await typeOnKey(page, 'KeyA', 'a');
	await page.openTool('dead_keys');
	page.click('[data-dead="hat"]');
	page.click('#le-dead-remove');
	assert.equal(page.doc().dead_keys, undefined);
	await page.openTool('versions');
	page.click('#le-version-diff-0');
	assert.deepEqual(
		diffRows(page).map((row) => row.slice(1)),
		[['Base', 'dead key Circumflex', 'a']]
	);
});

test('a difference of one OS says which OS', async () => {
	const page = await boot();
	await saveVersion(page, 'all');
	await page.selectKey('KeyA');
	page.choose('#le-scope', 'macos');
	page.type('#le-text', 'é');
	page.click('#le-apply');
	await page.openTool('versions');
	page.click('#le-version-diff-0');
	const macos = page.t('layout_editor.scope.macos');
	assert.deepEqual(
		diffRows(page).map((row) => [row[1], row[3]]),
		[
			[`Base (${macos})`, 'é'],
			[`Shift (${macos})`, 'É']
		]
	);
});

// ====================================
// ======= 3/ Host actions ============
// ====================================

test('a host window has a Close button that calls it, a page has none', async () => {
	assert.equal((await boot()).$('#le-close'), null);
	const page = await boot({ host: { onClose: () => {} } });
	assert.equal(page.text('#le-close'), 'Close');
	page.click('#le-close');
	assert.equal(page.hostCalls.filter((call) => call.name === 'onClose').length, 1);
});

test('Redo replays the step taken back and says which', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	const source = page.source();
	assert.equal(page.get('#le-redo').disabled, true);
	page.click('#le-undo');
	assert.match(page.text('#le-history-status'), /^Undone: /);
	page.click('#le-redo');
	assert.match(page.text('#le-history-status'), /^Redone: /);
	assert.equal(page.source(), source);
	assert.equal(page.text('#le-doc-state'), `${NAME} •`);
});

test('the arrows move between the tabs’ buttons', async () => {
	const page = await boot();
	page.click('#le-tab-add');
	await page.settle();
	page.click('[data-tab="0"]');
	page.press('[data-tab="0"]', 'ArrowRight');
	assert.equal(page.active.getAttribute('data-tab'), '1');
});

test('« Apply the navigation layer » saves it through the driver and says the outcome', async () => {
	const cases = [
		[async () => ({ applied: true }), 'ok', 'Navigation layer saved and applied.'],
		[async () => ({ applied: false }), 'error', 'Navigation layer saved, but not applied yet.'],
		[async () => null, 'error', 'Navigation layer saved, but not applied yet.']
	];
	for (const [applyNav, kind, text] of cases) {
		const page = await boot({ host: { applyNav } });
		await page.openTool('export');
		assert.equal(page.$('#le-apply-nav'), null);
		await importNav(page);
		await page.openTool('export');
		page.click('#le-apply-nav');
		await page.settle();
		assert.deepEqual(page.message(), { kind, text });
		const [sent] = page.hostCalls.find((call) => call.name === 'applyNav').args;
		assert.match(sent, /^# Compiled by Ergopti \S+ from the navigation layer of «/);
	}
});

test('a navigation layer the driver refuses is said', async () => {
	const page = await boot({
		host: { applyNav: async () => Promise.reject({ code: 'file_unreadable', path: 'driver' }) }
	});
	await importNav(page);
	await page.openTool('export');
	page.click('#le-apply-nav');
	await page.settle();
	assert.match(page.message().text, /\(driver\)$/);
});
