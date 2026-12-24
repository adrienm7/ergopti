// packages/analysis/optimizer/tests/web/unit/page_mount.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Mount Tests
 * DESCRIPTION:
 * What the Optimiser shows and refuses as it opens: the language asked for in
 * its address, the element it is mounted in, its words, its first choices, and
 * where it reads the user's hotstrings from. page_mount_run.test.js reads the
 * defaults a run starts from.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, said } = require('../support/optimizer_page.js');
const { storedKeys } = require('../support/stored_keys.js');

// The names of what the page and the Studio store, read from a page that writes them.
let keys;
test.before(async () => {
	keys = await storedKeys();
});

let opened = null;
/** One new page for the tests that only read it, or change what no other reads. */
const newPage = () => (opened = opened || openPage());

// ====================================
// ======= 1/ Address and mount =======
// ====================================

test('the page takes the language of its address only when it is a two-letter code', () => {
	const localeOf = (search) => {
		const page = openPage({
			mount: false,
			search,
			// A host that names its language, and strings that do not name theirs.
			before(window) {
				window._i18n_locale = 'it';
				delete window._i18n_strings['_meta.locale'];
			}
		});
		const { numberLocale, formatNumber } = page.window.LAYOUT_OPTIMIZER_PAGE;
		return [numberLocale(), formatNumber(0.5, 2)];
	};
	assert.deepEqual(localeOf('?lang=de'), ['de', '0,50']);
	assert.deepEqual(localeOf('?lang=deu'), ['it', '0,50']);
	assert.deepEqual(localeOf(''), ['it', '0,50']);
});

test('the page refuses to open without an element, and opens only once', () => {
	const page = openPage({ mount: false });
	const { mount } = page.window.LAYOUT_OPTIMIZER_PAGE;
	const noElement = { message: 'layout_optimizer: mount needs an element' };
	assert.throws(() => mount(null), noElement);
	assert.throws(() => mount({}), noElement);
	assert.equal(page.root.children.length, 0);

	mount(page.root);
	assert.equal(page.root.classList.contains('layout-optimizer'), true);
	assert.equal(page.$('lo-start').value, 'azerty');
	assert.throws(() => mount(page.document.createElement('main')), {
		message: 'layout_optimizer: the page is already mounted'
	});
});

// ====================================
// ======= 2/ Words and choices =======
// ====================================

test('a new page writes every word of its markup, and names the fields that have no label', () => {
	const page = newPage();
	const words = page.window._i18n_strings;
	const wordless = page.root
		.querySelectorAll('[data-i18n]')
		.filter((node) => node.textContent !== words[node.dataset.i18n]);
	assert.deepEqual(
		wordless.map((node) => node.dataset.i18n),
		[]
	);
	const placeholder = said('layout_optimizer.corpus.paste_placeholder');
	assert.equal(page.$('lo-text').placeholder, placeholder);
	assert.equal(page.$('lo-text').getAttribute('aria-label'), placeholder);
	assert.deepEqual(
		page.$('lo-accuracy').options.map((option) => [option.value, option.textContent]),
		[
			['full', said('layout_optimizer.accuracy.full')],
			['fast', said('layout_optimizer.accuracy.fast')]
		]
	);
	// A value the page forgot to give reads « undefined » in a browser.
	assert.equal(page.root.querySelectorAll('.undefined').length, 0);
	assert.equal(page.root.textContent.includes('undefined'), false);
});

test('a new page offers its own text first, no result and no layout of the editor', () => {
	const page = newPage();
	assert.deepEqual(
		page.$('lo-corpus').children[0].children.map((option) => [option.value, option.textContent]),
		[['custom', said('layout_optimizer.corpus.custom')]]
	);
	assert.deepEqual(
		page.$('lo-start').children.map((group) => group.label),
		[said('layout_optimizer.start.library_group')]
	);
	assert.equal(page.$('lo-shelf').hidden, true);
	assert.equal(page.$('lo-shortcuts').checked, false);
	assert.equal(
		page.$('lo-status').textContent,
		said('layout_optimizer.status.ready', { seconds: 30 })
	);
});

test('the library is listed by name, names told apart by an accent or a capital kept in its order', () => {
	const page = openPage({
		library: ['qwerty', 'bepo', 'azerty'],
		before(window) {
			const { layouts } = window.LAYOUT_ANALYSIS_DATA;
			layouts.push(Object.assign({}, layouts[1], { id: 'bepo_twin', name: 'Bepo' }));
		}
	});
	assert.deepEqual(
		page.$('lo-start').options.map((option) => option.value),
		['azerty', 'bepo', 'bepo_twin', 'qwerty']
	);
});

test('the shortcuts board shows the letters of QWERTY, whatever the library lists first', () => {
	const page = newPage();
	page.$('lo-tab-shortcuts').click();
	const letters = page
		.$('lo-qwerty-board')
		.querySelectorAll('.keyviz-button')
		.map((key) => /^([a-z]), /.exec(key.getAttribute('aria-label')))
		.filter(Boolean)
		.map((match) => match[1]);
	assert.equal(letters.join(''), 'qwertyuiopasdfghjklzxcvbnm');
});

test('the zone board marks the keys that hold the character chosen', () => {
	const page = newPage();
	page.$('lo-tab-zones').click();
	change(page.$('lo-zone-char'), 'q');
	assert.deepEqual(
		page
			.$('lo-zone-board')
			.querySelectorAll('.lo-changed')
			.map((key) => key.querySelector('.keyviz-button').getAttribute('aria-label')),
		[`q, ${said('layout_analysis.heat.position', { row: 3, column: 1 })}`]
	);
});

// ====================================
// ======= 3/ Hotstrings ===============
// ====================================

test('the shortcuts option wears the classes of the page and starts from the sections of the Comparer', () => {
	const page = openPage({
		local: { [keys.scoreSettings]: JSON.stringify({ plusSections: ['rolls.sx', 'gone'] }) }
	});
	const ticked = () =>
		page
			.$('lo-shortcuts-list')
			.querySelectorAll('input:checked')
			.map((box) => box.value);
	assert.deepEqual(ticked(), ['rolls.sx']);
	assert.equal(page.$('lo-shortcuts-box').children[0].className, 'lo-check');
	assert.equal(page.$('lo-shortcuts-help').className, 'lo-muted');
	assert.equal(page.$('lo-shortcuts-list').className, 'lo-sections');
	assert.equal(page.$('lo-shortcuts-list').children[0].className, 'lo-sr-only');
	assert.equal(page.$('lo-shortcuts-list').children[1].className, 'lo-check');

	page.$('lo-shortcuts').click();
	assert.equal(page.$('lo-shortcuts-sections').hidden, false);
	page.$('lo-shortcuts-list').querySelector('input[value="rolls.hc"]').click();
	// The list is written again with the language: what is ticked stays.
	page.document.dispatchEvent({ type: 'i18n:applied' });
	assert.deepEqual(ticked(), ['rolls.hc', 'rolls.sx']);
	const saved = page.local.json(keys.choices);
	assert.deepEqual([saved.plusTyping, saved.plusSections], [true, ['rolls.hc', 'rolls.sx']]);
});

test('the hotstrings are read from the host of the page, else from the Studio', async () => {
	const reads = [];
	const store = (name) => ({
		loadHotstrings: async () => {
			reads.push(name);
			return { sections: [], personal: [] };
		}
	});
	const readBy = async (options) => {
		reads.length = 0;
		const text = 'Le chat dort sur le tapis rouge. '.repeat(9);
		const page = openPage(options);
		change(page.$('lo-corpus'), 'custom');
		change(page.$('lo-text'), text);
		await page.clock.advance(400);
		page.$('lo-shortcuts').click();
		// The user's own hotstrings leave no section to tick.
		assert.equal(page.$('lo-shortcuts-sections').hidden, true);
		await page.clock.advance(100);
		return [...new Set(reads)];
	};
	const studio = (window) => {
		window.LAYOUT_ANALYSIS_HOST = store('studio');
	};
	assert.deepEqual(await readBy({ host: store('page'), before: studio }), ['page']);
	assert.deepEqual(await readBy({ before: studio }), ['studio']);
});
