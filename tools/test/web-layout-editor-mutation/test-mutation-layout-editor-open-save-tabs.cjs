// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-open-save-tabs.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Tabs
 * DESCRIPTION:
 * A tab is added, switched, renamed, duplicated and closed (asked first when
 * unsaved); « Export all » and « Import… » carry every tab to another device.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { SAMPLES, typeOnKey, snapshot } = require('../lib/mutation-layout-editor-open-save.cjs');

const NAME = 'My layout (based on Ergopti)';
const names = (page) => page.tabs().map((tab) => tab.name);
const shown = (page) => page.tabs().findIndex((tab) => tab.current);

/** A page with three tabs, « a », « b » and « c », the last one shown. */
async function threeTabs() {
	const page = await boot({ host: { startFrom: undefined } });
	await page.drop(['a', 'b', 'c'].map((name) => ({ name: `${name}.kb`, content: SAMPLES.rows })));
	page.click('[data-close-tab="0"]');
	page.click('[data-tab="2"]');
	return page;
}

/** « Import… » these files. */
async function importFiles(page, files) {
	page.click('#le-tabs-import');
	await page.chooseFiles('#le-tabs-import-file', files);
}

// ================================
// ======= 1/ Add and switch ======
// ================================

test('« + » opens a blank tab after the others with « Start from » open', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	assert.equal(
		page.get('#le-tab-add').getAttribute('aria-label'),
		'Open another layout in a new tab'
	);
	page.click('#le-tab-add');
	await page.settle();
	assert.deepEqual(page.tabs(), [
		{ name: `${NAME} •`, current: false },
		{ name: 'My layout', current: true }
	]);
	assert.ok(page.$('#le-start'));
	assert.equal(page.doc().layout.id, 'my_layout');
	assert.equal(page.message(), null);
	assert.equal(page.get('#le-undo').disabled, true);
});

test('switching tabs keeps each layout, its unsaved mark and its own history', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	const first = page.source();
	page.click('#le-tab-add');
	await page.settle();
	page.click('[data-tab="0"]');
	assert.equal(page.source(), first);
	assert.equal(page.$('#le-start'), null);
	assert.equal(page.message(), null);
	assert.equal(page.get('#le-undo').disabled, false);
	page.click('[data-tab="1"]');
	assert.equal(page.get('#le-undo').disabled, true);
	assert.equal(page.text('#le-doc-state'), 'My layout');
});

test('switching tabs forgets the selected key and the message of the one left', async () => {
	const page = await threeTabs();
	await typeOnKey(page, 'KeyA', 'é');
	page.click('#le-save');
	await page.settle();
	page.click('[data-tab="0"]');
	assert.equal(page.message(), null);
	assert.equal(page.$('#le-text'), null);
});

test('clicking the shown tab changes nothing', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	page.click('[data-tab="0"]');
	assert.equal(page.get('#le-undo').disabled, false);
	assert.ok(page.$('#le-text'));
});

test('the list of tabs is named and each button says what it does', async () => {
	const page = await threeTabs();
	assert.equal(page.get('.le-layout-tab-roles').getAttribute('aria-label'), 'Open layouts');
	assert.deepEqual(
		page
			.$$('[data-duplicate-tab], [data-close-tab]')
			.map((button) => [button.getAttribute('aria-label'), button.getAttribute('title')]),
		['a', 'b', 'c'].flatMap((name) => [
			[`Duplicate ${name}`, `Duplicate ${name}`],
			[`Close ${name}`, `Close ${name}`]
		])
	);
	assert.deepEqual(
		page.$$('.le-layout-tab').map((tab) => tab.getAttribute('aria-keyshortcuts')),
		['F2', 'F2', 'F2']
	);
});

// ============================
// ======= 2/ Rename ==========
// ============================

test('F2 or a double-click turns a tab into its focused name field', async () => {
	const page = await threeTabs();
	for (const open of [
		() => assert.equal(page.press('[data-tab="1"]', 'F2').defaultPrevented, true),
		() => page.dblclick('[data-tab="1"]')
	]) {
		open();
		const field = page.get('#le-tab-rename');
		assert.equal(field.value, 'b');
		assert.equal(page.active, field);
		assert.equal(field.getAttribute('aria-label'), 'New name of b');
		assert.equal(page.press('#le-tab-rename', 'Escape').defaultPrevented, true);
		assert.equal(page.$('#le-tab-rename'), null);
	}
	assert.deepEqual(names(page), ['a', 'b', 'c']);
});

test('Enter renames that tab’s layout in one step that Undo takes back', async () => {
	const page = await threeTabs();
	page.dblclick('[data-tab="0"]');
	page.type('#le-tab-rename', '  Zed  ', { change: false });
	assert.equal(page.press('#le-tab-rename', 'Enter').defaultPrevented, true);
	assert.deepEqual(names(page), ['Zed •', 'b', 'c']);
	assert.equal(shown(page), 0);
	assert.equal(page.active.getAttribute('data-tab'), '0');
	page.click('#le-undo');
	assert.equal(page.doc().layout.name, 'a');
});

test('another key in the name field neither renames nor closes it', async () => {
	const page = await threeTabs();
	page.dblclick('[data-tab="2"]');
	assert.equal(page.press('#le-tab-rename', 'x').defaultPrevented, false);
	assert.ok(page.$('#le-tab-rename'));
});

test('the same or an empty name leaves the layout as it was', async () => {
	const page = await threeTabs();
	page.dblclick('[data-tab="2"]');
	page.press('#le-tab-rename', 'Enter');
	assert.equal(page.$('#le-tab-rename'), null);
	assert.equal(page.get('#le-undo').disabled, true);
	page.dblclick('[data-tab="2"]');
	page.type('#le-tab-rename', '   ', { change: false });
	page.press('#le-tab-rename', 'Enter');
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'A layout needs a name: type at least one character.'
	});
	assert.equal(page.active.id, 'le-tab-rename');
	page.press('#le-tab-rename', 'Escape');
	assert.deepEqual(names(page), ['a', 'b', 'c']);
});

test('leaving the name field keeps the old name', async () => {
	const page = await threeTabs();
	page.dblclick('[data-tab="2"]');
	page.type('#le-tab-rename', 'Zed', { change: false });
	page.get('#le-tab-rename').blur();
	await page.settle();
	assert.equal(page.$('#le-tab-rename'), null);
	assert.deepEqual(names(page), ['a', 'b', 'c']);
});

// =======================================
// ======= 3/ Duplicate and close ========
// =======================================

test('« Duplicate » opens an unsaved copy right after the original', async () => {
	const page = await threeTabs();
	await typeOnKey(page, 'KeyA', 'é');
	page.click('[data-duplicate-tab="2"]');
	assert.deepEqual(names(page), ['a', 'b', 'c •', 'c (copy) •']);
	assert.equal(shown(page), 3);
	assert.equal(page.doc().layout.id, 'c_copy');
	assert.deepEqual(page.message(), { kind: 'ok', text: 'c (copy) added and checked.' });
	page.click('[data-duplicate-tab="0"]');
	assert.deepEqual(names(page), ['a', 'a (copy) •', 'b', 'c •', 'c (copy) •']);
	assert.equal(shown(page), 1);
});

test('closing a saved tab shows the neighbor and keeps the one shown', async () => {
	const page = await threeTabs();
	page.click('[data-close-tab="0"]');
	assert.deepEqual(names(page), ['b', 'c']);
	assert.equal(shown(page), 1);
	page.click('[data-close-tab="1"]');
	assert.deepEqual(names(page), ['b']);
	assert.equal(shown(page), 0);
	page.click('[data-close-tab="0"]');
	assert.deepEqual(page.tabs(), [{ name: 'My layout', current: true }]);
});

test('closing the shown first tab shows the next one', async () => {
	const page = await threeTabs();
	page.click('[data-tab="1"]');
	page.click('[data-close-tab="1"]');
	assert.deepEqual(names(page), ['a', 'c']);
	assert.equal(shown(page), 1);
	page.click('[data-tab="0"]');
	page.click('[data-close-tab="0"]');
	assert.deepEqual(names(page), ['c']);
});

test('closing an unsaved tab asks by its name and keeps it on « Cancel »', async () => {
	const page = await threeTabs();
	await typeOnKey(page, 'KeyA', 'é');
	const before = snapshot(page);
	page.click('[data-tab="0"]');
	page.click('[data-close-tab="2"]');
	assert.equal(page.question(), 'Close “c”? Its changes not saved to a file are lost.');
	page.answer(false);
	assert.deepEqual(
		names(page),
		before.tabs.map((tab) => tab.name)
	);
	page.click('[data-close-tab="2"]');
	page.answer(true);
	assert.deepEqual(names(page), ['a', 'b']);
	assert.equal(shown(page), 0);
});

// ===========================================
// ======= 4/ Export all and import ==========
// ===========================================

test('« Export all » writes one archive that « Import… » opens again', async () => {
	const page = await threeTabs();
	await typeOnKey(page, 'KeyA', 'é');
	const source = page.source();
	page.click('#le-tabs-export');
	await page.settle();
	assert.deepEqual(page.message(), {
		kind: 'ok',
		text: '3\u00a0layouts exported to ergopti-studio-layouts.zip.'
	});
	const [archive] = page.downloads;
	assert.equal(archive.name, 'ergopti-studio-layouts.zip');
	assert.equal(archive.blob.type, 'application/zip');
	const other = await boot({ host: { startFrom: undefined } });
	await importFiles(other, [{ name: 'B.ZIP', content: await archive.bytes() }]);
	assert.deepEqual(names(other), ['My layout', 'a', 'b', 'c']);
	assert.equal(shown(other), 1);
	assert.deepEqual(other.message(), {
		kind: 'ok',
		text: '3\u00a0layouts imported, each in its own tab.'
	});
	other.click('[data-tab="3"]');
	assert.equal(other.source(), source);
});

test('two tabs of one id stay two files in the archive', async () => {
	const page = await threeTabs();
	page.click('[data-duplicate-tab="2"]');
	page.click('[data-duplicate-tab="2"]');
	page.click('#le-tabs-export');
	await page.settle();
	const other = await boot({ host: { startFrom: undefined } });
	await importFiles(other, [{ name: 'b.zip', content: await page.downloads[0].bytes() }]);
	assert.equal(other.tabs().length, 6);
});

test('an archive the host cannot save is said', async () => {
	const page = await boot({
		host: { saveBinary: () => Promise.reject({ code: 'file_unreadable', path: 'disk' }) }
	});
	page.click('#le-tabs-export');
	await page.settle();
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(disk\)$/);
});

test('a host that saves no binary file has no « Export all »', async () => {
	const page = await boot({ host: { saveBinary: undefined } });
	assert.equal(page.$('#le-tabs-export'), null);
});

test('« Import… » takes every format and the archives, several at once', async () => {
	const page = await boot();
	const input = page.get('#le-tabs-import-file');
	assert.equal(
		input.getAttribute('accept'),
		'.toml,.keylayout,.json,.klc,.kbe,.xkb,.xkb_symbols,.yaml,.dof,.txt,.kb,.kmn,.kcm,.ini,.xml,.c,.keymap,.kbd,.zip'
	);
	assert.equal(input.multiple, true);
	assert.equal(input.getAttribute('aria-label'), 'Import…');
	await importFiles(page, []);
	assert.equal(page.tabs().length, 1);
	assert.equal(page.message(), null);
	assert.equal(input.value, '');
});

test('a file that does not read is named and the others still open', async () => {
	const page = await boot();
	await importFiles(page, [
		{ name: 'x.kb', content: SAMPLES.rows },
		{ name: 'notes.md', content: 'x' },
		{ name: 'bad.zip', content: 'nope' },
		{ name: 'y.xkb', content: SAMPLES.emptyXkb }
	]);
	assert.deepEqual(names(page), [NAME, 'x']);
	const text = page.message().text;
	assert.equal(page.message().kind, 'error');
	assert.ok(text.startsWith('1\u00a0layouts imported, each in its own tab. Not imported: '), text);
	const refused = text.split('Not imported: ')[1].split(' · ');
	assert.equal(refused.length, 3);
	assert.match(refused[0], /^notes\.md: .*Open….*\.toml, .*\.kb.*\(notes\.md\)$/);
	assert.match(refused[1], /^bad\.zip: /);
	assert.equal(
		refused[2],
		'y.xkb: This layout file is damaged or incomplete, so nothing was imported (no key).'
	);
});

test('files all refused leave the tabs and the one shown as they were', async () => {
	const page = await threeTabs();
	page.click('[data-tab="1"]');
	await importFiles(page, [{ name: 'notes.md', content: 'x' }]);
	assert.deepEqual(names(page), ['a', 'b', 'c']);
	assert.equal(shown(page), 1);
	assert.ok(page.message().text.startsWith('0\u00a0layouts imported'));
});
