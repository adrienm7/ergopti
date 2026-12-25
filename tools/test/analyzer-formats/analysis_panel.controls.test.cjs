// tools/test/analyzer-formats/analysis_panel.controls.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Panel Controls Test
 * DESCRIPTION:
 * The panel's settings and public calls: what it restores and saves, what each
 * control analyses again, folding, a language change, the hand-off buttons,
 * reveal, the added sections and the listeners.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { studio, opened } = require('./analysis_panel.page.cjs');

const KEY = 'ergopti.layout_analysis.panel.v1';
const plain = (value) => JSON.parse(JSON.stringify(value));

const DEFAULTS = {
	corpus: 'alpha',
	keyboard: 'iso',
	heat: 'score',
	rank: 'library',
	plusTyping: false,
	plusSections: [],
	open: true
};

// ===========================================
// ======= 1/ Restored and saved choices =====
// ===========================================

async function restore() {
	const table = [
		{
			name: 'every saved choice comes back',
			saved: { corpus: 'beta', keyboard: 'ansi', heat: 'presses', rank: 'selection' },
			shown: { corpus: 'beta', keyboard: 'ansi', heat: 'presses', rank: 'selection' }
		},
		{
			name: 'unknown choices give the defaults',
			saved: { corpus: 'gone', keyboard: 'typewriter', heat: 'rainbow', rank: 'friends' },
			shown: { corpus: 'alpha', keyboard: 'iso', heat: 'score', rank: 'library' }
		},
		{ name: 'a broken stored value gives the defaults', saved: '{', shown: DEFAULTS }
	];
	for (const { name, saved, shown } of table) {
		const ui = opened({ stored: { [KEY]: saved } });
		for (const id of ['corpus', 'keyboard', 'heat', 'rank'])
			assert.equal(ui.$(`#la-panel-${id}`).value, shown[id], `${name}: ${id}`);
		assert.equal(ui.panel.node.open, true, name);
	}

	// A folded panel stays folded, and analyses nothing.
	const folded = opened({ stored: { [KEY]: { open: false } } });
	assert.equal(folded.panel.node.open, false);
	await folded.show(folded.page.documentOf());
	assert.deepEqual(folded.told.results, []);
	assert.equal(folded.$('.la-panel-score').textContent, '');

	// The sections: its own saved ones, else the Comparer's.
	const catalogue = (page) => page.get('LAYOUT_HOTSTRING_CATALOGUE').sections.map((s) => s.id);
	const ids = catalogue(studio());
	const checked = (ui) =>
		ui.panel.node
			.querySelectorAll('.la-panel-sections input')
			.filter((box) => box.checked)
			.map((box) => box.value);
	const boxes = opened().panel.node.querySelectorAll('.la-panel-sections input');
	const [one, two] = boxes.map((box) => box.value);
	assert.ok(ids.includes(one));
	const settings = 'ergopti.layout_analysis.v1';
	const own = opened({
		stored: { [KEY]: { plusSections: [one] }, [settings]: { plusSections: [two] } }
	});
	assert.deepEqual(checked(own), [one]);
	const comparer = opened({ stored: { [settings]: { plusSections: [two] } } });
	assert.deepEqual(checked(comparer), [two]);
	assert.deepEqual(checked(opened()), []);
	// The option itself only when saved as true.
	assert.equal(
		opened({ stored: { [KEY]: { plusTyping: true } } }).$('#la-panel-shortcuts').checked,
		true
	);
	assert.equal(
		opened({ stored: { [KEY]: { plusTyping: 'no' } } }).$('#la-panel-shortcuts').checked,
		false
	);
}

async function save() {
	const ui = opened();
	const { page, choose, show, $ } = ui;
	const saved = () => JSON.parse(page.storage.values.get(KEY));
	await show(page.documentOf());
	assert.equal(page.storage.values.has(KEY), false, 'an analysis alone saves nothing');
	await choose('corpus', 'beta');
	assert.deepEqual(saved(), { ...DEFAULTS, corpus: 'beta' });
	await choose('keyboard', 'jis');
	assert.deepEqual(saved(), { ...DEFAULTS, corpus: 'beta', keyboard: 'jis' });
	await choose('heat', 'sfb');
	assert.equal(saved().heat, 'sfb');
	await choose('rank', 'selection');
	assert.equal(saved().rank, 'selection');
	// A storage that refuses writes: the choice still applies.
	page.storage.refuses = true;
	await choose('rank', 'library');
	assert.match($('.la-panel-score').textContent, /of 4$/);
	assert.equal(saved().rank, 'selection');
}

// ==================================================
// ======= 2/ What each control analyses again ======
// ==================================================

async function controls() {
	const ui = opened();
	const { page, told, choose, show, $ } = ui;
	const INFO = page.get('LAYOUT_ANALYSIS_INFO');
	await show(page.documentOf());
	const metric = () => $('tr[data-metric="sfb"]').children[1].textContent;
	const alpha = metric();
	await choose('corpus', 'beta');
	assert.notEqual(metric(), alpha, 'the chosen corpus is analysed');
	await choose('corpus', 'alpha');
	assert.equal(metric(), alpha);

	// The keyboard: analysed, and drawn on the fingering board.
	const drawn = () => page.boards.at(-1).board;
	const boards = page.boards.length;
	const before = drawn();
	await choose('keyboard', 'ortho');
	assert.ok(page.boards.length > boards, 'the fingering board follows the keyboard');
	assert.notDeepEqual(plain(drawn().geometry), plain(before.geometry));
	await choose('keyboard', 'iso');

	// Ranked among the layouts ticked in « Comparer »: none ticked is said.
	const rankNote = () =>
		ui.panel.node
			.querySelectorAll('p.la-panel-note')
			.find((p) => p.textContent === page.strings['layout_analysis.panel.rank.none_ticked']);
	const count = () => told.results.at(-1).count;
	assert.equal(count(), 4);
	assert.equal(rankNote().hidden, true);
	await choose('rank', 'selection');
	assert.equal(count(), 1);
	assert.equal(rankNote().hidden, false);
	const settings = page.get('LAYOUT_ANALYSIS_FILES').SETTINGS_KEY;
	const imported = page.E.libraryLayouts().find((l) => l.id === 'azerty');
	page.storage.setItem(
		settings,
		JSON.stringify({
			selected: ['qwerty', 'own', 'absent'],
			imported: [{ nonsense: true }, { ...imported, id: 'own', name: 'Own' }]
		})
	);
	await show(page.documentOf());
	assert.equal(count(), 3, 'the ticked library layout and the ticked imported one');
	assert.equal(rankNote().hidden, true);
	page.storage.setItem(settings, JSON.stringify({ selected: 'qwerty', imported: 'none' }));
	await show(page.documentOf());
	assert.equal(count(), 1);
	await choose('rank', 'library');
	assert.equal(count(), 4);
	assert.equal(rankNote().hidden, true, 'the library needs no tick');
	assert.equal(INFO.t('layout_analysis.panel.rank.library'), 'Every library layout');

	// No colours: told at once, before the next analysis.
	const heats = told.heats.length;
	const select = $('#la-panel-heat');
	select.value = 'off';
	select.fire('change');
	assert.equal(told.heats.length, heats + 1);
	assert.equal(told.heats.at(-1), null);
	await page.settle();
	assert.equal(told.heats.at(-1), null);
	select.value = 'presses';
	select.fire('change');
	assert.equal(told.heats.length, heats + 2, 'a colour waits for its analysis');
	await page.settle();
	assert.equal(told.heats.at(-1).metric, 'presses');
}

// =================================
// ======= 3/ Folding ==============
// =================================

async function folding() {
	const ui = opened();
	const { page, told, show, panel, $ } = ui;
	const saved = () => JSON.parse(page.storage.values.get(KEY));
	await show(page.documentOf());
	const count = told.results.length;
	panel.node.open = false;
	panel.node.fire('toggle');
	await page.settle();
	assert.equal(saved().open, false);
	assert.equal(told.results.at(-1), null, 'a folded panel shows no score beside the board');
	assert.equal(told.heats.at(-1), null);
	assert.equal(told.results.length, count + 1);
	await show(page.documentOf('colemak_dh'));
	assert.equal(told.results.length, count + 1, 'folded: nothing is analysed');
	assert.equal(page.timers.size, 0);
	panel.node.open = true;
	panel.node.fire('toggle');
	await page.settle();
	assert.equal(saved().open, true);
	assert.ok(told.results.at(-1), 'unfolded: analysed again');
	assert.ok(told.heats.at(-1));
	// The same document again after a fold: the colours come back.
	panel.node.open = false;
	panel.node.fire('toggle');
	panel.node.open = true;
	panel.node.fire('toggle');
	await page.settle();
	assert.ok(told.heats.at(-1));
	assert.ok($('tr[data-metric="sfb"]'));
}

// ===========================================
// ======= 4/ A change of language ===========
// ===========================================

async function language() {
	const ui = opened({}, { onCompare() {}, onOptimize() {}, onSwap() {} });
	const { page, show, $ } = ui;
	await show(page.documentOf());
	const all = [
		'summary',
		'label[for="la-panel-corpus"]',
		'label[for="la-panel-keyboard"]',
		'label[for="la-panel-heat"]',
		'label[for="la-panel-rank"]',
		'#la-panel-compare',
		'#la-panel-optimize',
		'#la-panel-fingers-title',
		'#la-panel-ngrams-title',
		'.la-swaps-title'
	];
	const english = all.map((selector) => $(selector).textContent);
	const french = { ...page.strings };
	for (const key of Object.keys(french))
		if (!key.startsWith('_')) french[key] = `FR ${french[key]}`;
	page.context._i18n_strings = french;
	page.document.dispatchEvent({ type: 'i18n:applied', bubbles: false });
	all.forEach((selector, at) =>
		assert.equal($(selector).textContent, `FR ${english[at]}`, selector)
	);
	assert.equal($('#la-panel-keyboard').value, 'iso');
	await page.settle();
	assert.match($('.la-panel-score').textContent, /^FR Score/, 'the results are written again');
	assert.match($('tr[data-metric="sfb"]').textContent, /^FR /);
}

// =================================================
// ======= 5/ Hand-offs, reveal and sections =======
// =================================================

async function handOffs() {
	const taken = { compare: [], optimize: [] };
	let failure = null;
	const ui = opened(
		{},
		{
			onCompare: (layout) => {
				if (failure) throw failure;
				taken.compare.push(layout);
			},
			onOptimize: (layout) => taken.optimize.push(layout)
		}
	);
	const { page, told, show, $ } = ui;
	const compare = $('.la-panel-controls button#la-panel-compare');
	const optimize = $('.la-panel-controls button#la-panel-optimize');
	for (const button of [compare, optimize]) assert.equal(button.type, 'button');
	assert.equal(compare.textContent, 'Compare with other layouts');
	assert.equal(optimize.textContent, 'Optimize this layout');
	assert.equal(compare.className, 'la-panel-compare');
	compare.click();
	assert.deepEqual(taken.compare, [], 'nothing to hand over before a document');
	assert.equal($('.la-panel-score').textContent, '', 'and nothing to report');
	assert.equal(page.logs.error.length, 0);
	await show(page.documentOf('colemak_dh'));
	compare.click();
	assert.equal(taken.compare.length, 1);
	assert.equal(taken.compare[0].name, 'Mine');
	assert.equal(taken.compare[0].origin, 'user');
	assert.equal(taken.compare[0].rows.KeyE[0], 'f');
	optimize.click();
	assert.equal(taken.optimize.length, 1);

	// A tab storage that refuses the hand-off is said; another error is not hidden.
	failure = Object.assign(new Error('storage'), { code: 'studio_handoff_failed' });
	compare.click();
	assert.equal(
		$('.la-panel-score').textContent,
		page.strings['layout_analysis.error.studio_handoff_failed']
	);
	assert.equal(told.results.at(-1), null);
	for (const error of [new TypeError('boom'), null]) {
		failure = error === null ? { code: 'other' } : error;
		assert.throws(
			() => compare.click(),
			(thrown) => thrown === failure
		);
	}
	failure = null;

	// An unreadable document: said, and handed to nobody.
	await show({ layout: { id: 'broken' } });
	const errors = page.logs.error.length;
	$('.la-panel-score').textContent = '';
	compare.click();
	assert.equal(taken.compare.length, 1);
	assert.equal(page.logs.error.length, errors + 1);
	assert.equal(
		$('.la-panel-score').textContent,
		page.get('LAYOUT_ANALYSIS_INFO').t('layout_analysis.panel.unavailable', {
			reason: page.strings['common.reason.unexpected']
		})
	);

	// A button only for a callback.
	for (const options of [undefined, {}, { onCompare: true, onOptimize: 'x', onSwap: 1 }]) {
		const bare = opened({}, options);
		assert.equal(bare.$('#la-panel-compare'), null);
		assert.equal(bare.$('#la-panel-optimize'), null);
		assert.equal(bare.$('.la-panel-swaps'), null);
	}
	const none = studio();
	const module = none.module();
	none.context.LAYOUT_OPTIMIZER = undefined;
	assert.throws(() => module.create({ onSwap() {} }), /best swaps need the optimiser/);
	assert.doesNotThrow(() => module.create({ onCompare() {} }));
}

/** The editor's keyboard format is the one analysed. */
async function format() {
	for (const chosen of ['60', 'full']) {
		const page = studio();
		const seen = [];
		const real = page.E.analyse;
		page.E.analyse = (layout, tables, options) => {
			seen.push(options.format);
			return real(layout, tables, options);
		};
		const panel = page.create({ format: () => chosen });
		panel.update(page.documentOf(), 'a');
		await page.settle();
		assert.ok(seen.length > 0);
		assert.deepEqual([...new Set(seen)], [chosen]);
	}
}

async function publicCalls() {
	const ui = opened();
	const { page, panel, show, $ } = ui;
	for (const [call, message] of [
		['onHeat', /heat listener is a function/],
		['onResult', /result listener is a function/],
		['onHighlight', /highlight listener is a function/],
		['addSection', /section draws itself/]
	])
		assert.throws(() => panel[call]('no'), message, call);
	for (const lineage of [undefined, null])
		assert.throws(() => panel.update(page.documentOf(), lineage), /needs the layout lineage/);
	assert.equal(page.timers.size, 0, 'a refused update analyses nothing');
	panel.update(page.documentOf(), 0);
	assert.equal(page.timers.size, 1, 'zero is a lineage');
	await page.settle();

	// A section added later draws after the analysis it asks for, under the analysers.
	const drawn = [];
	panel.addSection((box, context) => {
		drawn.push({ box, context });
		box.textContent = `section ${drawn.length}`;
	});
	await show(page.documentOf('colemak_dh'));
	assert.equal(drawn.length, 1);
	const { box, context } = drawn[0];
	assert.equal(box.localName, 'section');
	assert.equal(box.className, 'la-panel-section');
	assert.equal(box.parentNode, $('table.la-panel-analysers').parentNode);
	assert.equal(context.keyboard, 'iso');
	assert.equal(context.layout.name, 'Mine');
	assert.ok(context.result.score.mark > 0);
	assert.ok(context.tables);
	await show(page.documentOf('azerty'));
	assert.equal(panel.node.querySelectorAll('.la-panel-section').length, 1, 'redrawn, not stacked');
	assert.equal(box.isConnected, false);
	await show({ layout: { id: 'broken' } });
	assert.equal(panel.node.querySelectorAll('.la-panel-section').length, 0);

	// addSection alone analyses again what no longer matches the screen.
	await show(page.documentOf('azerty'));
	page.storage.setItem(
		page.get('LAYOUT_ANALYSIS_FILES').SETTINGS_KEY,
		JSON.stringify({ weights: { sfb: 9 } })
	);
	let second = 0;
	panel.addSection(() => second++);
	await page.settle();
	assert.equal(second, 1);

	// reveal unfolds, scrolls and focuses the title; motion only when welcome.
	const scrolled = [];
	panel.node.scrollIntoView = (options) => scrolled.push(plain(options));
	const queries = [];
	let still = false;
	page.context.matchMedia = (query) => {
		queries.push(query);
		return { matches: still };
	};
	const summary = $('summary');
	let focus;
	summary.focus = (options) => (focus = plain(options));
	panel.node.open = false;
	panel.reveal();
	assert.equal(panel.node.open, true);
	still = true;
	panel.reveal();
	assert.deepEqual(scrolled, [
		{ block: 'start', behavior: 'smooth' },
		{ block: 'start', behavior: 'auto' }
	]);
	assert.deepEqual(queries, Array(2).fill('(prefers-reduced-motion: reduce)'));
	assert.deepEqual(focus, { preventScroll: true });
}

module.exports = async () => {
	await restore();
	await save();
	await controls();
	await folding();
	await language();
	await handOffs();
	await format();
	await publicCalls();
};
