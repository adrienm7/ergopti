// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-start.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor « Start from » Panel
 * DESCRIPTION:
 * What « New » offers: a blank layout, a file, a built-in or catalog layout,
 * and the searchable list of the user's and the library's layouts; what each
 * choice opens and what the panel says while or when a list cannot be read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { layer } = require('../lib/mutation-layout-editor-tools.cjs');

const NO_START = { startFrom: undefined };

/** A blank page with « New » open and its lists read. */
async function starting(host = {}, options = {}) {
	const page = await boot({ ...options, host: { ...NO_START, ...host } });
	page.click('#le-new');
	await page.settle();
	return page;
}

const starts = (page) => page.$$('#le-start [data-start]').map((b) => b.getAttribute('data-start'));
const listed = (page) => page.get('#le-start-layout').options.map((o) => [o.value, o.textContent]);
const groups = (page) =>
	page
		.$$('#le-start-layout optgroup')
		.map((g) => [
			g.getAttribute('label'),
			g.getAttribute('data-group'),
			g.querySelectorAll('option').length
		]);
const panelNotes = (page) => page.$$('.le-start-library p').map((p) => p.textContent);
const search = (page, query) => page.type('#le-start-search', query, { change: false });

// ============================
// ======= 1/ The panel =======
// ============================

test('« New » unfolds the panel, which says it is loading, and folds it again', async () => {
	const page = await boot({ host: NO_START });
	assert.equal(page.$('#le-start'), null);
	assert.equal(page.get('#le-new').getAttribute('aria-expanded'), 'false');
	page.click('#le-new');
	assert.equal(page.get('#le-new').getAttribute('aria-expanded'), 'true');
	const notes = () => page.$$('#le-start > p.le-note').map((p) => p.textContent);
	const note =
		'A blank layout, or a copy of another one to change. The page cannot read the current ' +
		'system layout: open its .keylayout or .toml with “Open” instead.';
	assert.deepEqual(notes(), [note, 'Loading the catalog layouts…']);
	assert.deepEqual(panelNotes(page), ['Loading your saved layouts…']);
	assert.deepEqual(starts(page), ['file', 'blank']);
	await page.settle();
	assert.deepEqual(notes(), [note]);
	assert.deepEqual(panelNotes(page), []);
	assert.equal(page.text('#le-start h2'), 'Start from');
	assert.equal(page.text('.le-start-library h3'), 'Every layout of the library');
	page.click('#le-new');
	assert.equal(page.$('#le-start'), null);
});

test('the panel offers a file, a blank layout and each source of the catalog', async () => {
	const page = await starting();
	assert.deepEqual(starts(page).slice(0, 4), ['file', 'blank', 'qwerty', 'azerty']);
	assert.equal(page.text('[data-start="file"]'), 'Open a file…');
	assert.equal(page.text('[data-start="blank"]'), 'Blank layout');
	assert.equal(page.text('[data-start="qwerty"]'), 'QWERTY (US)');
});

test('a blank layout opens under the default name and closes the panel', async () => {
	const page = await starting();
	page.click('[data-start="blank"]');
	assert.equal(page.$('#le-start'), null);
	assert.deepEqual(page.doc().layout, { id: 'my_layout', name: 'My layout' });
	assert.equal(page.message(), null);
});

test('a source of the catalog opens a copy under its own id and name', async () => {
	const page = await starting();
	page.click('[data-start="azerty"]');
	assert.deepEqual(page.doc().layout, {
		id: 'azerty_custom',
		name: 'My layout (based on AZERTY (FR))'
	});
	assert.equal(page.$('#le-start'), null);
});

test('a start that cannot be made says why and leaves the panel', async () => {
	const page = await starting();
	const before = page.source();
	page.run("LayoutSourceIO.create = () => { throw { code: 'source_platform', path: 'x' }; };");
	page.click('[data-start="blank"]');
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(x\)$/);
	assert.equal(page.source(), before);
	assert.ok(page.$('#le-start'));
});

test('« Open a file… » opens the browser’s picker, or the host’s', async () => {
	const page = await starting();
	page.click('[data-start="file"]');
	assert.equal(page.$('#le-start'), null);
	assert.equal(page.pickers.length, 1);
	assert.equal(page.pickers[0].id, 'le-open-file');
	let picked = 0;
	const hosted = await starting({ pickFile: () => (picked++, Promise.resolve(null)) });
	hosted.click('[data-start="file"]');
	await hosted.settle();
	assert.equal(picked, 1);
	assert.equal(hosted.pickers.length, 0);
	assert.equal(hosted.$('#le-start'), null);
});

test('a catalog that cannot be read is said, the built-in references remaining', async () => {
	const page = await starting({
		loadSources: () => Promise.reject({ code: 'registry_unavailable', path: '404' })
	});
	assert.deepEqual(starts(page).slice(0, 4), ['file', 'blank', 'qwerty', 'azerty']);
	assert.equal(starts(page).includes('ergopti'), false);
	const error = page.get('#le-start > p.le-message');
	assert.equal(error.getAttribute('class'), 'le-message error');
	assert.match(error.textContent, /\(404\)$/);
});

// ====================================
// ======= 2/ The library list ========
// ====================================

test('with no layout of the user the library is one list, its first entry chosen', async () => {
	const page = await starting();
	assert.deepEqual(groups(page), []);
	const [first] = listed(page);
	assert.deepEqual(first, ['kn_14_maks', '14 Maks']);
	assert.equal(page.get('#le-start-layout').value, 'kn_14_maks');
	assert.equal(page.get('#le-start-layout').getAttribute('size'), '8');
	assert.equal(page.text('#le-start-library-go'), 'Start from this layout');
	assert.equal(page.get('#le-start-library-go').disabled, false);
	const field = page.get('#le-start-search');
	assert.equal(field.getAttribute('placeholder'), 'Search a layout');
	assert.equal(field.getAttribute('aria-label'), 'Search a layout');
});

test('the search narrows the list, and an empty list cannot be started from', async () => {
	const page = await starting();
	search(page, '  14 MAK ');
	assert.deepEqual(listed(page), [['kn_14_maks', '14 Maks']]);
	search(page, 'no such layout');
	assert.deepEqual(listed(page), []);
	assert.equal(page.get('#le-start-library-go').disabled, true);
	assert.equal(page.text('#le-start-library-go'), 'Start from this layout');
	search(page, '');
	assert.ok(listed(page).length > 500);
	assert.equal(page.get('#le-start-library-go').disabled, false);
});

test('a library layout is copied from its library entry', async () => {
	const page = await starting();
	page.click('#le-start-library-go');
	await page.settle();
	assert.deepEqual(page.doc().layout, {
		id: 'kn_14_maks_custom',
		name: 'My layout (based on 14 Maks)'
	});
	assert.equal(page.$('#le-start'), null);
});

test('a library layout the catalog also supplies is imported exactly, by double-click too', async () => {
	const page = await starting();
	page.choose('#le-start-layout', 'ergopti');
	page.dblclick('#le-start-layout');
	await page.settle();
	assert.equal(page.doc().layout.id, 'ergopti_custom');
	const exact = await starting();
	exact.click('[data-start="ergopti"]');
	assert.equal(page.source(), exact.source());
});

test('the user’s layouts and this editor’s saved ones come first, in their groups', async () => {
	const opened = [];
	const toml = `format = "ergopti-layout"\nversion = 1\n[layout]\nid = "mine"\nname = "Mine"\n[physical]\nbase = "iso"\n${layer('base', [], 'KeyA = { text = "a" }')}`;
	const page = await boot({
		host: {
			...NO_START,
			savedSources: () => Promise.resolve([{ file: 'mine.toml', name: 'Mine' }]),
			openSaved: (file) => {
				opened.push(file);
				return Promise.resolve({ filename: file, text: toml });
			}
		}
	});
	page.run(`
		LAYOUT_ANALYSIS_FILES.ownLayouts = () => Promise.resolve([{ id: 'own_one', name: 'Own one' }]);
		LAYOUT_ANALYSIS_FILES.readableLayouts = (rows) => rows.concat([{ id: 'two', name: 'Two' }]);`);
	page.click('#le-new');
	await page.settle();
	assert.deepEqual(groups(page).slice(0, 2), [
		['Saved by this editor', 'saved', 1],
		['My layouts', 'own', 2]
	]);
	assert.equal(groups(page)[2][0], 'Library');
	assert.equal(page.get('#le-start-layout').value, 'saved:mine.toml');
	assert.equal(page.text('#le-start-library-go'), 'Open this layout');
	page.choose('#le-start-layout', 'own:own_one');
	assert.equal(page.text('#le-start-library-go'), 'Start from this layout');
	page.choose('#le-start-layout', 'saved:mine.toml');
	assert.equal(page.text('#le-start-library-go'), 'Open this layout');
	page.click('#le-start-library-go');
	await page.settle();
	assert.deepEqual(plain(opened), ['mine.toml']);
	assert.equal(page.doc().layout.id, 'mine');
	assert.equal(page.$('#le-start'), null);
});

test('a saved layout that cannot be opened says why', async () => {
	const page = await starting({
		savedSources: () => Promise.resolve([{ file: 'mine.toml', name: 'Mine' }]),
		openSaved: () => Promise.reject({ code: 'source_platform', path: 'mine.toml' })
	});
	page.click('#le-start-library-go');
	await page.settle();
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(mine\.toml\)$/);
});

test('a list of the user that cannot be read is said, the other one kept', async () => {
	const page = await starting({
		savedSources: () => Promise.reject({ code: 'source_platform' })
	});
	const error = page.get('.le-start-library p');
	assert.equal(error.getAttribute('class'), 'le-message error');
	assert.equal(error.textContent, page.t('layout_editor.error.own_layouts_unavailable'));
	assert.ok(listed(page).length > 500);
});

test('the answer of an earlier opening does not replace the latest one', async () => {
	const pending = [];
	const page = await boot({
		host: { ...NO_START, savedSources: () => new Promise((resolve) => pending.push(resolve)) }
	});
	page.click('#le-new');
	await page.settle();
	page.click('#le-new');
	page.click('#le-new');
	await page.settle();
	assert.equal(pending.length, 2);
	pending[1]([{ file: 'new.toml', name: 'Newest' }]);
	await page.settle();
	pending[0]([{ file: 'old.toml', name: 'Stale' }]);
	await page.settle();
	assert.equal(listed(page)[0][1], 'Newest');
});
