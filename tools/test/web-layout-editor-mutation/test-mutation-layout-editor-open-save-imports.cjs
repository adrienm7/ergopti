// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-open-save-imports.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Host Opens, Navigation and Conversion
 * DESCRIPTION:
 * Files opened through the app's native panel or saved folder, the navigation
 * layer read from a layers.toml, the conversion of an imported .keylayout and a
 * layout another Studio tool hands over.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');
const { shared } = require('../../lib/paths.cjs');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const {
	SAMPLES,
	utf16,
	typeOnKey,
	snapshot,
	exported
} = require('../lib/mutation-layout-editor-open-save.cjs');

const NAV = fs.readFileSync(shared('layouts', 'data', 'layers.recommended.toml'), 'utf8');
const NAME = 'My layout (based on Ergopti)';

/** A .keylayout of the default page, as « Open… » would read it. */
async function keylayout() {
	return (await exported(await boot(), 'macos_iso')).bytes.toString();
}

/** Picks a layers.toml through the « Navigation » tool. */
async function importNav(page, content, name = 'layers.toml') {
	await page.openTool('navigation');
	page.click('#le-nav-import');
	await page.chooseFiles('#le-nav-file', [{ name, content }]);
}

const layerIds = (page) => page.doc().layers.map((layer) => layer.id);

// ====================================
// ======= 1/ The app's panel =========
// ====================================

test('« Open… » uses the host panel: text, or the bytes of a file that is not UTF-8', async () => {
	const cases = [
		[{ filename: 'a.kb', text: SAMPLES.rows }, 'a.kb imported (rows of characters).'],
		[
			{ filename: 'a.klc', data: utf16(SAMPLES.klc).toString('base64') },
			'a.klc imported (KLC (Windows)).'
		]
	];
	for (const [picked, notice] of cases) {
		const page = await boot({ host: { pickFile: async () => picked } });
		page.click('#le-open');
		await page.settle();
		assert.deepEqual(page.message(), { kind: 'ok', text: notice });
		assert.equal(page.pickers.length, 0);
	}
});

test('a closed host panel changes nothing, a failed one is said', async () => {
	for (const picked of [null, {}, { filename: 'x', text: 1, data: 2 }]) {
		const page = await boot({ host: { pickFile: async () => picked } });
		page.click('#le-open');
		await page.settle();
		assert.equal(page.message(), null);
		assert.equal(page.tabs()[0].name, NAME);
	}
	const page = await boot({
		host: { pickFile: async () => Promise.reject({ code: 'file_unreadable', path: 'panel' }) }
	});
	page.click('#le-open');
	await page.settle();
	assert.match(page.message().text, /\(panel\)$/);
});

test('« Open a file… » of « Start from » closes the panel and picks a file', async () => {
	const page = await boot();
	page.click('#le-new');
	await page.settle();
	page.click('[data-start="file"]');
	assert.equal(page.$('#le-start'), null);
	assert.equal(page.pickers.at(-1).id, 'le-open-file');
	const hosted = await boot({
		host: { pickFile: async () => ({ filename: 'a.kb', text: SAMPLES.rows }) }
	});
	hosted.click('#le-new');
	await hosted.settle();
	hosted.click('[data-start="file"]');
	await hosted.settle();
	assert.equal(hosted.message().text, 'a.kb imported (rows of characters).');
});

/** A page whose app keeps one saved source, chosen in « Start from ». */
async function withSaved(openSaved) {
	const page = await boot({
		host: { savedSources: async () => [{ file: 'mine.toml', name: 'Mine' }], openSaved }
	});
	return page;
}

test('a layout saved in the app opens as itself, once unsaved work is given up', async () => {
	const source = (await boot()).source().replace(NAME, 'Mine');
	const page = await withSaved(async (file) => ({ filename: file, text: source }));
	await typeOnKey(page, 'KeyA', 'é');
	await page.startFrom('saved:mine.toml');
	assert.equal(page.question(), 'Discard the unsaved changes?');
	page.answer(true);
	await page.settle();
	assert.equal(page.message().text, 'mine.toml opened.');
	assert.equal(page.doc().layout.name, 'Mine');
	assert.equal(page.$('#le-start'), null);
});

test('a saved layout that cannot be read is said and nothing changes', async () => {
	const page = await withSaved(async () =>
		Promise.reject({ code: 'file_unreadable', path: 'mine.toml' })
	);
	const before = snapshot(page);
	await page.startFrom('saved:mine.toml');
	assert.match(page.message().text, /\(mine\.toml\)$/);
	assert.deepEqual(snapshot(page), before);
});

// ====================================
// ======= 2/ Navigation layer ========
// ====================================

test('a layers.toml needs its held key, then becomes the navigation layer in one step', async () => {
	const page = await boot();
	const before = snapshot(page);
	await importNav(page, NAV);
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'Choose the key held for the layer first.'
	});
	assert.deepEqual(snapshot(page), before);
	assert.equal(page.get('#le-nav-file').value, '');
	page.choose('#le-nav-hold', 'CapsLock');
	await importNav(page, NAV);
	assert.deepEqual(page.message(), {
		kind: 'ok',
		text: 'Navigation layer of layers.toml imported.'
	});
	assert.equal(layerIds(page).includes('nav'), true);
	assert.equal(page.text('#le-doc-state'), `${NAME} •`);
	assert.equal(
		page.get('#le-undo').getAttribute('title'),
		'Undo: import the navigation layer layers.toml (Ctrl+Z, ⌘Z)'
	);
	assert.equal(page.get('#le-nav-file').getAttribute('accept'), '.toml');
	assert.equal(page.get('#le-nav-file').getAttribute('aria-label'), 'Import a navigation layer…');
});

test('a layers.toml that does not read is said and the layout is kept', async () => {
	const page = await boot();
	await page.openTool('navigation');
	page.choose('#le-nav-hold', 'CapsLock');
	const before = snapshot(page);
	await importNav(page, 'garbage', 'x.toml');
	assert.match(page.message().text, /^The layer file cannot be read\..*\(line 1: /);
	assert.deepEqual(snapshot(page), before);
});

test('the navigation layer downloads as layers.toml and leaves the layout unsaved', async () => {
	const page = await boot();
	await page.openTool('navigation');
	page.choose('#le-nav-hold', 'CapsLock');
	await importNav(page, NAV);
	const file = await exported(page, 'nav');
	assert.equal(file.name, 'layers.toml');
	assert.equal(page.message().text, 'layers.toml saved.');
	assert.match(file.bytes.toString(), /^# Compiled by Ergopti \S+ from the navigation layer of «/);
	assert.equal(page.text('#le-doc-state'), `${NAME} •`);
});

test('a host that asks for the navigation layer gets it from its layers.toml', async () => {
	const page = await boot({ host: { startNav: { text: NAV, hold: 'CapsLock' } } });
	assert.equal(layerIds(page).includes('nav'), true);
	assert.equal(page.message().text, 'Navigation layer of layers.toml imported.');
});

test('without a held key or a file the « Navigation » tool opens and says why', async () => {
	for (const startNav of [{}, { text: NAV }, { hold: 'CapsLock' }, { text: NAV, hold: '' }]) {
		const page = await boot({ host: { startNav } });
		assert.ok(page.$('#le-navigation'), JSON.stringify(Object.keys(startNav)));
		assert.match(page.message().text, /^This layout has no navigation layer yet/);
		assert.equal(layerIds(page).includes('nav'), false);
	}
});

test('a layout that already has a navigation layer just shows it', async () => {
	const page = await boot();
	await page.openTool('navigation');
	page.choose('#le-nav-hold', 'CapsLock');
	await importNav(page, NAV);
	page.editor.showNav({});
	await page.settle();
	assert.equal(page.message().kind, 'ok');
	assert.equal(page.$('[data-layer="nav"]').getAttribute('aria-selected'), 'true');
});

// ====================================
// ======= 3/ Conversion ==============
// ====================================

test('converting an imported .keylayout asks, then lists what was lost', async () => {
	const page = await boot();
	await page.openFile('k.keylayout', await keylayout());
	assert.match(page.text('#le-preserved'), /^This \.keylayout is kept exactly as imported/);
	assert.equal(page.$('#le-convert-approximate'), null);
	page.click('#le-convert');
	assert.match(page.question(), /^Converting keeps the characters and dead keys/);
	page.answer(false);
	assert.ok(page.$('#le-preserved'));
	page.click('#le-convert');
	page.answer(true);
	assert.deepEqual(page.message(), {
		kind: 'ok',
		text: 'Converted: the keys can now be edited.'
	});
	assert.equal(page.$('#le-preserved'), null);
	assert.equal(
		page.text('#le-lost'),
		'The original .keylayout file is no longer kept byte for byte.'
	);
	assert.match(page.text('#le-doc-state'), / •$/);
	assert.equal(
		page.get('#le-undo').getAttribute('title'),
		'Undo: convert the imported layout (Ctrl+Z, ⌘Z)'
	);
});

test('what the exact conversion refuses offers the approximate one, never on its own', async () => {
	const page = await boot();
	const refused = (await keylayout()).replace('defaultIndex="0"', 'defaultIndex="1"');
	await page.openFile('k.keylayout', refused);
	page.click('#le-convert');
	page.answer(true);
	assert.match(page.message().text, /\(modifier_map\.default_index\)$/);
	assert.ok(page.$('#le-preserved'));
	page.click('#le-convert-approximate');
	assert.match(page.question(), /^This file holds constructs the exact conversion refuses/);
	page.answer(true);
	assert.equal(page.message().text, 'Converted: the keys can now be edited.');
	assert.equal(page.$('#le-preserved'), null);
	assert.match(page.text('#le-lost'), /Left and right modifiers are merged/);
});

test('a refused offer of approximation goes with the document it was made for', async () => {
	const page = await boot();
	const text = (await keylayout()).replace('defaultIndex="0"', 'defaultIndex="1"');
	await page.openFile('k.keylayout', text);
	page.click('#le-convert');
	page.answer(true);
	await page.openFile('other.keylayout', text);
	assert.equal(page.$('#le-convert-approximate'), null);
});

// ====================================
// ======= 4/ Handed-over layouts =====
// ====================================

const library = (page) => page.run('LAYOUT_ANALYSIS.libraryLayouts()[0]');

test('a layout handed over opens unsaved in its own tab', async () => {
	const page = await boot();
	const layout = library(page);
	await page.editor.openLayout(layout);
	await page.settle();
	assert.deepEqual(page.tabs(), [
		{ name: NAME, current: false },
		{ name: `${layout.name} •`, current: true }
	]);
	assert.equal(page.message(), null);
	assert.equal(page.$('#le-export'), null);
});

test('a handed layout that does not read is said and no tab opens', async () => {
	const page = await boot();
	await page.editor.openLayout({ id: 'x', name: 'x' });
	await page.settle();
	assert.equal(page.message().kind, 'error');
	assert.equal(page.tabs().length, 1);
});

test('an asked download opens « Export » and makes that file', async () => {
	const page = await boot();
	await page.editor.openLayout(library(page), { action: 'download', format: 'dof' });
	await page.settle();
	assert.equal(page.get('#le-export-format').value, 'dof');
	assert.equal(page.downloads.length, 1);
	assert.match(page.downloads[0].name, /\.dof$/);
});

test('a download this host cannot make is said', async () => {
	const page = await boot({ host: { setupStub: undefined } });
	await page.editor.openLayout(library(page), { action: 'download', format: 'dll' });
	await page.settle();
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /Windows installer \(\.zip\)/);
	assert.equal(page.downloads.length, 0);
});

test('an install or emulation asked of a host without one is said', async () => {
	for (const action of ['install', 'emulate']) {
		const page = await boot();
		await page.editor.openLayout(library(page), { action });
		await page.settle();
		assert.equal(page.message().kind, 'error');
		assert.equal(page.message().text, page.t(`layout_editor.export.no_${action}`));
		assert.ok(page.$('#le-export'));
	}
});

test('an unknown intent is refused at once', async () => {
	const page = await boot();
	assert.throws(
		() => page.editor.openLayout(library(page), { action: 'print' }),
		/no editor action print/
	);
});

// ====================================
// ======= 5/ The host's start ========
// ====================================

test('a host’s initial source opens as the start of the history', async () => {
	const text = (await boot()).source().replace(NAME, 'Initial');
	const page = await boot({ host: { initial: text } });
	assert.deepEqual(page.tabs(), [{ name: 'Initial', current: true }]);
	assert.equal(page.get('#le-undo').disabled, true);
	assert.equal(page.message(), null);
});

test('an initial source that does not read is said over a blank layout', async () => {
	const page = await boot({ host: { initial: 'format = "ergopti-layout"\nversion = 9\n' } });
	assert.match(page.message().text, /\(source\.layout\)$/);
	assert.equal(page.doc().layout.id, 'my_layout');
});
