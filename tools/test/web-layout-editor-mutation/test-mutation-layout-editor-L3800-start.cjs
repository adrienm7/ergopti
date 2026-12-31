// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-L3800-start.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Lists of « Start from »
 * DESCRIPTION:
 * The whole « Start from » panel as it is drawn, while its lists are read and
 * after, when one of them cannot be read, and the layouts it opens a copy of.
 * The list box selects nothing by itself, as in a browser.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { outline, listBoxesSelectNothing } = require('../lib/mutation-l3800-panels.cjs');

listBoxesSelectNothing();

const NO_START = { startFrom: undefined };
const never = () => new Promise(() => {});

async function starting(host = {}) {
	const page = await boot({ host: { ...NO_START, ...host } });
	page.click('#le-new');
	await page.settle();
	return page;
}

/** The panel without the buttons of the catalog, its library list shortened. */
function panel(page) {
	const [name, ...children] = outline(page.get('#le-start'));
	return [
		name,
		...children.map((child) =>
			child[0].startsWith('p class=le-buttons') ? [child[0], ...child.slice(1, 3)] : child
		)
	];
}

const library = (page) => outline(page.get('.le-start-library')).slice(1);
const heads = (page) => library(page).map(([head]) => head);
const buttons = (page) =>
	page.$$('#le-start [data-start]').map((b) => b.getAttribute('data-start'));
const calls = (page, name) => page.hostCalls.filter((call) => call.name === name).length;

const TITLE = ['h2', 'Start from'];
const NOTE = [
	'p class=le-note',
	'A blank layout, or a copy of another one to change. The page cannot read the current ' +
		'system layout: open its .keylayout or .toml with “Open” instead.'
];
const BUTTONS = [
	'p class=le-buttons',
	['button type=button data-start=file', 'Open a file…'],
	['button type=button data-start=blank', 'Blank layout']
];
const SEARCH = [
	'input type=search id=le-start-search placeholder=Search a layout ' +
		'aria-label=Search a layout holds:'
];
const GO = ['button type=button id=le-start-library-go', 'Start from this layout'];

test('while the lists are read, the panel says so for each', async () => {
	const page = await starting({ loadSources: never, savedSources: never });
	const [name, title, note, loading, choices, more] = panel(page);
	assert.equal(name, 'section class=le-panel le-start id=le-start');
	assert.deepEqual(
		[title, note, loading],
		[TITLE, NOTE, ['p class=le-note', 'Loading the catalog layouts…']]
	);
	assert.deepEqual(choices, BUTTONS);
	const [head, ...parts] = more;
	assert.equal(head, 'section class=le-start-library');
	const [h3, own, search, list, go] = parts;
	assert.deepEqual(h3, ['h3', 'Every layout of the library']);
	assert.deepEqual(own, ['p class=le-note', 'Loading your saved layouts…']);
	assert.deepEqual(search, SEARCH);
	assert.equal(list[0], 'select id=le-start-layout size=8 holds:kn_14_maks');
	assert.deepEqual(list[1], ['option value=kn_14_maks', '14 Maks']);
	assert.deepEqual(go, GO);
	assert.equal(parts.length, 5);
});

test('once read, the loading notes are gone', async () => {
	const page = await starting();
	const [, title, note, choices, more] = panel(page);
	assert.deepEqual([title, note, choices], [TITLE, NOTE, BUTTONS]);
	assert.equal(more[0], 'section class=le-start-library');
	assert.equal(more.length, 5);
	const kinds = page.$$('#le-start [data-start]').map((button) => button.getAttribute('type'));
	assert.deepEqual([...new Set(kinds)], ['button']);
});

test('the catalog appears as soon as it is read, the other lists still coming', async () => {
	const page = await starting({ savedSources: never });
	assert.ok(buttons(page).includes('qwerty'));
	assert.equal(page.$('#le-start > p.le-message'), null);
});

test('a catalog refused is said as soon as it is known', async () => {
	const page = await starting({
		savedSources: never,
		loadSources: () => Promise.reject({ code: 'registry_unavailable', path: '404' })
	});
	const [, , , error] = panel(page);
	assert.equal(error[0], 'p class=le-message error');
	assert.match(error[1], /\(404\)$/);
});

test('a library layout can be chosen while the catalog is still being read', async () => {
	const chosen = async (host) => {
		const page = await starting(host);
		page.choose('#le-start-layout', 'kn_14_maks');
		page.click('#le-start-library-go');
		return page.doc();
	};
	const early = await chosen({ loadSources: never });
	assert.equal(early.layout.id, 'kn_14_maks_custom');
	assert.deepEqual(early, await chosen({}));
});

test('the catalog is asked once, however many panels wait for it', async () => {
	const page = await starting({ loadSources: never });
	await page.openTool('fill');
	page.click('#le-fill-load');
	page.click('#le-new');
	page.click('#le-new');
	await page.settle();
	assert.equal(calls(page, 'loadSources'), 1);
});

test('« New » opened before the stored tabs are read keeps the start copy', async () => {
	let load;
	const page = await boot({
		host: {
			workspace: {
				load: () => new Promise((resolve) => (load = resolve)),
				save: () => Promise.resolve()
			}
		}
	});
	page.click('#le-new');
	load(null);
	await page.settle();
	assert.equal(page.doc().layout.id, 'ergopti_custom');
});

test('a host that saves no sources, or a page with no layout files, says nothing', async () => {
	const unsaving = await starting({ savedSources: undefined });
	assert.equal(unsaving.$('.le-start-library p'), null);
	const bare = await boot({ host: NO_START });
	bare.run('window.LAYOUT_ANALYSIS_FILES = undefined');
	bare.click('#le-new');
	await bare.settle();
	assert.deepEqual(
		heads(bare).map((head) => head.split(' ')[0]),
		['h3', 'input', 'select', 'button']
	);
});

test('a list of the user that fails is said in the panel and kept in the console', async () => {
	const page = await starting({ savedSources: () => Promise.reject(new Error('disk gone')) });
	const [, own] = library(page);
	assert.deepEqual(own, [
		'p class=le-message error',
		page.t('layout_editor.error.own_layouts_unavailable')
	]);
	const logged = page.env.console.filter((entry) => entry.level === 'error');
	assert.equal(logged.length, 1);
	assert.match(logged[0].text, /disk gone/);
});

test('the saved layouts appear when they arrive, after the catalog', async () => {
	let answer;
	const page = await starting({
		savedSources: () => new Promise((resolve) => (answer = resolve))
	});
	answer([{ file: 'mine.toml', name: 'Mine' }]);
	await page.settle();
	const [, , list] = library(page);
	assert.equal(list[0], 'select id=le-start-layout size=8 holds:saved:mine.toml');
	assert.deepEqual(list[1], [
		'optgroup label=Saved by this editor data-group=saved',
		['option value=saved:mine.toml', 'Mine']
	]);
	assert.equal(list[2][0], 'optgroup label=Library data-group=library');
});

test('the first layout shown is the one chosen, after each search', async () => {
	const page = await starting();
	const list = () => page.get('#le-start-layout').value;
	assert.equal(list(), 'kn_14_maks');
	page.type('#le-start-search', '16 maks', { change: false });
	assert.equal(list(), 'kn_16_maks');
	assert.equal(page.get('#le-start-library-go').disabled, false);
	page.type('#le-start-search', 'no such layout', { change: false });
	assert.equal(page.get('#le-start-library-go').disabled, true);
});

/** The page whose only layout of the user is a library one under another id. */
async function ownCopy(id) {
	const page = await boot({ host: NO_START });
	page.run(`
		LAYOUT_ANALYSIS_FILES.ownLayouts = () => Promise.resolve([]);
		LAYOUT_ANALYSIS_FILES.readableLayouts = () => [Object.assign(
			{}, LAYOUT_ANALYSIS.libraryLayouts().find((l) => l.id === 'kn_14_maks'),
			{ id: '${id}', name: 'Mine' })];`);
	page.click('#le-new');
	await page.settle();
	page.click('#le-start-library-go');
	await page.settle();
	return page;
}

test('a layout of the user is copied from itself, even under a catalog id', async () => {
	const own = await ownCopy('ergopti');
	const other = await ownCopy('something');
	assert.deepEqual(own.doc().layout, {
		id: 'ergopti_custom',
		name: 'My layout (based on Mine)'
	});
	assert.deepEqual(plain(own.doc().layers), plain(other.doc().layers));
});

test('a layout whose id holds no letter is copied as « layout »', async () => {
	const page = await ownCopy('!!!');
	assert.equal(page.message(), null);
	assert.equal(page.doc().layout.id, 'layout_custom');
});

test('a catalog layout whose id holds no letter is copied as « layout »', async () => {
	const source = await boot();
	const text = source.run(
		'LayoutSourceIO.keylayoutFile(LayoutSourceIO.startFromDocument(' +
			"LayoutSourceIO.create('k', 'K'), 'k', 'K').doc, 'iso').text"
	);
	const page = await starting({
		loadSources: () => Promise.resolve([{ id: '!!!', name: 'Odd', convention: 'iso', text }])
	});
	page.click('[data-start="!!!"]');
	assert.equal(page.message(), null);
	assert.equal(page.doc().layout.id, 'layout_custom');
});

test('what a copy could not keep is listed, and only then', async () => {
	const page = await starting();
	const lost = page.t('layout_editor.lost.keylayout_sided_modifiers');
	page.click('[data-start="qwerty"]');
	assert.equal(page.$('#le-lost'), null);
	assert.equal(page.$$('li').filter((li) => li.textContent === lost).length, 0);
	page.click('#le-new');
	await page.settle();
	page.run(`
		const real = LayoutSourceIO.startFrom;
		LayoutSourceIO.startFrom = (...args) =>
			Object.assign(real(...args), { lost: ['keylayout_sided_modifiers'] });`);
	page.click('[data-start="azerty"]');
	if (page.question()) page.answer(true);
	assert.equal(page.$$('li').filter((li) => li.textContent === lost).length, 1);
});

test('unsaved edits are asked about before another layout replaces them', async () => {
	const page = await starting();
	page.click('[data-start="azerty"]');
	await page.selectKey('KeyA');
	page.type('#le-text', 'z');
	page.click('#le-apply');
	const before = page.source();
	page.click('#le-new');
	await page.settle();
	page.click('[data-start="blank"]');
	assert.equal(page.question(), page.t('layout_editor.discard_confirm'));
	assert.equal(page.source(), before);
	page.answer(true);
	assert.equal(page.doc().layout.id, 'my_layout');
});
