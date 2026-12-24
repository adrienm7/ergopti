// tools/test/analyzer-comparer/host-frame.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Host API and Frame
 * DESCRIPTION:
 * What a host and the framing Studio ask of a mounted Comparer (corpora,
 * layouts, format, results, strings, sheets), and what the answer block and the
 * measure search say of the comparison on each view.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	open,
	words,
	strings,
	read,
	corpusOf,
	libraryEntry,
	SAMPLE,
	dom
} = require('./host-helpers.cjs');

const S = strings('en');
const tr = (key, values) => words(S, key, values);
const FORMAT_KEY = 'ergopti.studio.keyboard_format.v1';
const EDITOR_KEY = 'ergopti.studio.editor_layouts.v1';
const EDITOR_EVENT = 'ergopti-studio:editor-layouts';

const options = (select) => select.options.map((option) => option.textContent);
const values = (select) => select.options.map((option) => option.value);
const names = (page) => page.all('.la-layout-name').map((node) => node.textContent);
const item = (page, name) =>
	page
		.all('.la-layout-item')
		.find((li) => li.querySelector('.la-layout-name').textContent === name);
const isTicked = (page, name) => item(page, name).querySelector('input').checked;
const wait = () => new Promise((done) => setTimeout(done, 5));

function watch(page) {
	const seen = { count: 0 };
	page.api.onResults((results, tables, context) => {
		seen.count++;
		Object.assign(seen, { results, tables, context });
	});
	return seen;
}

/** A library layout under another id and name. */
function copyOf(id, newId, name, more) {
	return { ...libraryEntry(id), id: newId, name, ...more };
}

async function corpora() {
	const E = read('LAYOUT_ANALYSIS');
	const page = await open({ saved: { textMode: 'mixed', plus: ['ergol'] } });
	const seen = watch(page);
	const corpus = page.$('la-corpus');
	const listed = () =>
		options(corpus).filter((label) => /^(Corpus|Late|Typed|Renamed)/.test(label));
	const tables = corpusOf('x', SAMPLE).tables;

	// Tables the engine cannot read are refused and list nothing.
	for (const bad of [{ chars: 4 }, { ...tables, final: { chars: 4 } }])
		assert.throws(() => page.api.setCorpus({ id: 'bad', tables: bad }), Error);
	assert.deepEqual(listed(), ['Corpus sample']);

	// A new corpus is listed first and kept, without taking the choice.
	page.localStorage.clear();
	page.api.setCorpus({ id: 'late', title: 'Late', tables });
	await page.settle();
	assert.deepEqual(listed(), ['Late', 'Corpus sample']);
	assert.equal(corpus.value, 'sample');
	assert.equal(page.saved().corpus, 'sample');
	assert.ok(seen.count >= 2, 'the page compares again');

	// Replaced while another is chosen: listed once, nothing compared again.
	let before = seen.count;
	page.api.setCorpus({ id: 'late', title: 'Renamed', tables });
	await page.settle();
	assert.deepEqual(listed(), ['Renamed', 'Corpus sample']);
	assert.equal(seen.count, before);

	// Replaced while chosen: its new tables are compared.
	const whole = seen.tables.totalChars;
	before = seen.count;
	page.api.setCorpus({ id: 'sample', title: 'Corpus sample', tables });
	await page.settle();
	assert.equal(seen.count, before + 1);
	assert.ok(seen.tables.totalChars < whole);

	// The default one is chosen and compared; its second text brings the « + ».
	assert.equal(page.all('.la-plus').length, 0);
	page.api.setCorpus({ id: 'my_typing', tables, default: true });
	await page.settle();
	assert.equal(corpus.value, 'my_typing');
	assert.equal(corpus.selectedOptions[0].textContent, tr('layout_analysis.corpus.my_typing'));
	assert.equal(page.saved().corpus, 'my_typing');
	assert.equal(page.all('.la-plus').length, 5);
	assert.equal(item(page, 'Ergo-L').querySelector('.la-plus input').disabled, true);
	const final = E.ngramsFromText(SAMPLE);
	page.api.setCorpus({ id: 'my_typing', tables: { ...corpusOf('x').tables, final } });
	await page.settle();
	assert.equal(item(page, 'Ergo-L').querySelector('.la-plus input').disabled, false);
	assert.deepEqual(
		seen.results.map((r) => r.layout.name).sort(),
		['Ergo-L', 'Ergo-L+', 'Ergopti', 'bépo'].sort()
	);
}

async function formats() {
	const page = await open({ saved: null });
	const seen = watch(page);
	const format = page.$('la-format');
	const usual = format.value;
	assert.throws(() => page.api.setFormat('90'), Error);
	page.api.setFormat(usual);
	await page.settle();
	assert.equal(seen.count, 1, 'the same format changes nothing');
	assert.equal(page.localStorage.getItem(FORMAT_KEY), null);

	page.api.setFormat('65');
	await page.settle();
	assert.equal(format.value, '65');
	assert.equal(page.localStorage.getItem(FORMAT_KEY), '65');
	assert.equal(seen.count, 2);
	assert.equal(
		page.$('la-undo').getAttribute('aria-label'),
		tr('edit_history.undo_step', { step: tr('edit_history.step.format') })
	);
	await page.press('la-undo');
	assert.equal(format.value, usual);
}

async function editorLayouts() {
	const stored = copyOf('qwerty', 'editor_0', 'Stored', { origin: 'library' });
	const page = await open({
		before: (p) => p.localStorage.setItem(EDITOR_KEY, JSON.stringify([stored]))
	});
	const seen = watch(page);
	const publish = async (detail) => {
		window.dispatchEvent(new dom.CustomEvent(EDITOR_EVENT, { detail }));
		await page.settle();
	};
	// The stored list is there from the start, ticked, as the user's own.
	assert.ok(isTicked(page, 'Stored'));
	assert.equal(seen.results.length, 4);
	assert.equal(seen.context.layouts.get('editor_0').origin, 'user');

	const one = copyOf('qwerty', 'editor_1', 'Draft');
	const two = copyOf('qwerty', 'editor_2', 'Second');
	const foreign = copyOf('qwerty', 'foreign', 'Foreign');
	let before = seen.count;
	await publish([stored, foreign, { id: 'editor_bad' }, one, two]);
	assert.equal(seen.count, before + 1);
	assert.deepEqual(
		names(page).filter((n) => ['Stored', 'Draft', 'Second', 'Foreign'].includes(n)),
		['Draft', 'Second', 'Stored']
	);
	assert.equal(page.warnings.length, 1);
	assert.match(page.warnings[0], /^layout comparer: an editor layout is refused \(.+\)$/);
	assert.ok(isTicked(page, 'Draft'));
	assert.equal(seen.results.length, 6);

	// A tab renamed replaces its layout where it was, and stays unticked.
	item(page, 'Draft').querySelector('input').click();
	await page.settle();
	const total = () => page.text('la-pick-count');
	before = total();
	await publish([stored, { ...one, name: 'Final' }, two]);
	assert.equal(total(), before);
	assert.ok(!names(page).includes('Draft'));
	assert.equal(isTicked(page, 'Final'), false);
	assert.ok(isTicked(page, 'Second'));

	// A tab closed leaves the list and the comparison; opened again it is ticked.
	await publish([stored]);
	assert.ok(!names(page).includes('Final'));
	assert.ok(!names(page).includes('Second'));
	assert.equal(seen.results.length, 4);
	await publish([stored]);
	assert.equal(names(page).length, 6, 'a layout goes once');
	await publish([stored, two]);
	assert.ok(isTicked(page, 'Second'));
	assert.equal(seen.results.length, 5);
	await publish('not a list');
	assert.equal(names(page).length, 5);
	assert.equal(seen.results.length, 3);
}

async function addedLayouts() {
	const page = await open();
	const seen = watch(page);
	const added = copyOf('qwerty', 'extra', 'Extra', { language: 'sv' });
	delete added.origin;
	let before = seen.count;
	page.api.addLayouts([added]);
	await page.settle();
	assert.equal(seen.count, before + 1);
	assert.ok(isTicked(page, 'Extra'));
	assert.equal(seen.context.layouts.get('extra').origin, 'user');
	assert.ok(values(page.$('la-pick-language')).includes('sv'), 'its language joins the filters');
	assert.equal(seen.results.length, 4);

	// The same id replaces; a layout that names its origin keeps it.
	page.api.compare([{ ...added, name: 'Extra 2', origin: 'library' }]);
	await page.settle();
	assert.ok(isTicked(page, 'Extra 2'));
	assert.ok(!names(page).includes('Extra'));
	assert.equal(seen.context.layouts.get('extra').origin, 'library');
	assert.equal(names(page).length, 6);
	assert.equal(page.saved().selected.includes('extra'), false, 'adding saves nothing by itself');
}

async function listeners() {
	const page = await open({ saved: { selected: [] } });
	assert.throws(() => page.api.onResults('x'), {
		message: 'layout_analysis: onResults needs a function'
	});
	// Nothing compared yet: told at once, with no layout.
	const calls = [];
	page.api.onResults((results, tables, context) => calls.push({ results, context }));
	assert.equal(calls.length, 1);
	assert.equal(calls[0].context.layouts.size, 0);
	assert.equal(calls[0].context.keyboard, 'iso');
	assert.equal(typeof calls[0].context.tablesOf, 'function');
	page.api.addLayouts([copyOf('qwerty', 'extra', 'Extra')]);
	await page.settle();
	const late = [];
	page.api.onResults((results, tables, context) => late.push({ results, context }));
	assert.equal(late.length, 1);
	assert.deepEqual(Array.from(late[0].context.layouts.keys()), ['extra']);

	// No tables: a listener waits for the first comparison.
	const empty = await open({ saved: { corpus: 'custom' } });
	const none = [];
	empty.api.onResults(() => none.push(1));
	assert.equal(none.length, 0);
}

/** Where a string of the markup lands, by the attribute that names its key. */
function translated(page, locale) {
	const L = strings(locale);
	const text = (key) => words(L, key);
	const all = (attribute) => {
		const found = page.all(`[${attribute}]`);
		assert.ok(found.length > 0, attribute);
		return found.map((node) => [node, node.getAttribute(attribute)]);
	};
	for (const [node, key] of all('data-i18n')) assert.equal(node.textContent, text(key), key);
	for (const [node, key] of all('data-i18n-placeholder'))
		assert.equal(node.placeholder, text(key), key);
	for (const [node, key] of all('data-i18n-aria-label'))
		assert.equal(node.getAttribute('aria-label'), text(key), key);
	for (const [node, key] of all('data-i18n-title')) assert.equal(node.title, text(key), key);
	for (const select of page.all('select[data-i18n-option-prefix]'))
		assert.deepEqual(
			options(select),
			values(select).map((v) => text(`${select.getAttribute('data-i18n-option-prefix')}.${v}`))
		);
	for (const [node, key] of all('data-i18n-text')) {
		const own = node.childNodes.filter((child) => child.nodeType === 3);
		assert.equal(own.map((child) => child.textContent).join(''), text(key), key);
		// The words come after an icon or a box, and before any other field.
		const at = node.childNodes.indexOf(own[0]);
		node.childNodes.forEach((child, index) => {
			if (child.nodeType !== 1) return;
			const leads =
				child.matches('svg, [aria-hidden="true"]') ||
				(child.localName === 'input' && child.type === 'checkbox');
			assert.equal(index < at, leads, `${key}: ${child.localName}`);
		});
	}
}

async function languages() {
	const page = await open({ saved: { userMetrics: [] } });
	const seen = watch(page);
	translated(page, 'en');
	const shape = () => page.all('[data-i18n-text]').map((node) => node.children.length);
	const fields = shape();
	const FR = strings('fr');
	const fr = (key, v) => words(FR, key, v);
	const before = seen.count;
	const stale = [
		'la-layouts-summary',
		'la-weight-list',
		'la-ideal-sum',
		'la-pick-count',
		'la-table-count'
	];
	for (const id of stale) page.$(id).textContent = 'stale';
	for (const id of [
		'la-row-family',
		'la-heat-metric',
		'la-form-list',
		'la-shortcut-ease',
		'la-preset-list'
	])
		page.$(id).replaceChildren();
	window._i18n_strings = FR;
	page.document.dispatchEvent(new dom.Event('i18n:applied'));
	await page.settle();
	translated(page, 'fr');
	assert.deepEqual(shape(), fields, 'every field and icon is kept');
	assert.equal(seen.count, before + 1);
	for (const id of stale) assert.notEqual(page.text(id), 'stale', id);
	assert.ok(page.text('la-weight-list').includes(fr('layout_analysis.weights.group.pairs')));
	assert.ok(page.text('la-preset-list').length > 0);
	assert.ok(page.$('la-shortcut-ease').children.length > 0);
	assert.ok(page.$('la-form-list').children.length > 0);
	assert.ok(page.$('la-row-family').options.length > 1);
	assert.ok(options(page.$('la-heat-metric')).includes(fr('layout_analysis.metric.sfb')));
	assert.ok(options(page.$('la-corpus')).includes(fr('layout_analysis.corpus.custom')));
	assert.equal(page.$('la-undo').textContent, fr('edit_history.undo'));
	assert.ok(
		page.$('view_overview').parentNode.textContent.includes(fr('layout_analysis.tab.overview'))
	);
}

async function typingEvents() {
	const page = await open();
	const corpus = page.$('la-corpus');
	const typing = () => corpus.options.find((option) => option.value === 'my_typing');
	const state = async (detail) => {
		page.document.dispatchEvent(new dom.CustomEvent('studio-ngrams-state', { detail }));
		await page.settle();
	};
	assert.equal(typing(), undefined);
	await state({ state: 'loading' });
	assert.equal(typing().textContent, tr('layout_analysis.corpus.my_typing_loading'));
	assert.equal(typing().disabled, true);
	await state({ state: 'failed', reason: 'no store' });
	assert.equal(typing().textContent, tr('layout_analysis.corpus.my_typing_unavailable'));
	assert.equal(typing().title, 'no store');
	await state(null);
	assert.equal(typing(), undefined);
	page.document.dispatchEvent(
		new dom.CustomEvent('studio-ngrams', { detail: corpusOf('x', SAMPLE).tables })
	);
	await page.settle();
	assert.equal(corpus.value, 'my_typing');
	assert.equal(typing().disabled, false);
}

async function sheets() {
	const page = await open();
	const button = (id) => page.one(`.la-open[data-side="${id}"]`);
	const side = (id) => page.$(`la-side-${id}`);
	const openSides = () =>
		['text', 'board', 'layouts', 'score', 'help'].filter((id) => !side(id).hidden);
	const expanded = (id) => button(id).getAttribute('aria-expanded');
	const beside = () => page.root.classList.contains('has-side');
	const focused = () => page.document.activeElement;

	assert.throws(() => page.api.openSheet('nope'), { message: 'layout_analysis: no sheet nope' });
	page.api.openSheet('board');
	assert.deepEqual(openSides(), ['board']);
	assert.equal(expanded('board'), 'true');
	assert.ok(beside());
	assert.equal(focused(), side('board').querySelector('h2'));
	page.api.openSheet('board');
	assert.deepEqual(openSides(), ['board'], 'an open sheet stays open');

	// One sheet at a time.
	await page.press(button('text'));
	assert.deepEqual(openSides(), ['text']);
	assert.equal(expanded('board'), 'false');
	assert.equal(focused(), side('text').querySelector('h2'));

	// Its own button closes it and takes the focus back.
	await page.press(button('text'));
	assert.deepEqual(openSides(), []);
	assert.equal(expanded('text'), 'false');
	assert.ok(!beside());
	assert.equal(focused(), button('text'));

	await page.press(button('help'));
	await page.press(side('help').querySelector('.la-side-close'));
	assert.deepEqual(openSides(), []);
	assert.equal(focused(), button('help'));

	await page.press(button('score'));
	const inside = side('score').querySelector('button');
	await page.fire(inside, 'keydown', { key: 'Tab' });
	assert.deepEqual(openSides(), ['score']);
	const taken = (event) => event.preventDefault();
	inside.addEventListener('keydown', taken);
	await page.fire(inside, 'keydown', { key: 'Escape' });
	assert.deepEqual(openSides(), ['score'], 'an Escape a field used keeps the sheet');
	inside.removeEventListener('keydown', taken);
	await page.fire(inside, 'keydown', { key: 'Escape' });
	assert.deepEqual(openSides(), []);
	assert.equal(focused(), button('score'));
}

async function sharedViews() {
	const asked = [];
	const page = await open({
		saved: { tab: 'table' },
		search: '?tab=details',
		host: {
			corpora: [corpusOf('sample'), corpusOf('second', SAMPLE)],
			openOptimizer: (shared) => asked.push(shared)
		}
	});
	const seen = watch(page);
	assert.equal(page.$('view_details').hidden, false);
	page.api.setFormat('75');
	await page.press('la-all');
	assert.equal(page.saved().tab, 'table', 'a link’s view is not the visitor’s choice');

	page.api.useShared({ view: 'duel', corpus: 'second', keyboard: 'ortho' });
	await page.settle();
	assert.equal(page.$('view_duel').hidden, false);
	assert.equal(page.$('la-corpus').value, 'second');
	assert.equal(page.$('la-keyboard').value, 'ortho');
	assert.equal(seen.context.keyboard, 'ortho');
	await page.press('la-all');
	assert.equal(page.saved().tab, 'duel', 'the tab clicked on the other page is kept');

	await page.openView('load');
	assert.equal(page.saved().tab, 'load');
	await page.press(page.one('button[data-go]'));
	assert.deepEqual(asked, [{ view: 'prepare', corpus: 'second', keyboard: 'ortho' }]);
}

async function instance() {
	const page = await open();
	assert.throws(() => page.api.mount(null), { message: 'layout_analysis: mount needs an element' });
	assert.throws(() => page.api.mount({}), { message: 'layout_analysis: mount needs an element' });
	assert.throws(() => page.api.mount(page.root), {
		message: 'layout_analysis: the Comparer is already mounted'
	});
	const metrics = page.api.tabMetrics();
	assert.ok(metrics.fingers.length > 0);
	metrics.fingers.length = 0;
	assert.ok(page.api.tabMetrics().fingers.length > 0, 'a copy');
}

async function answers() {
	const E = read('LAYOUT_ANALYSIS');
	const metric = (id, name, query) => ({ id, name, window: 'bigram', query });
	const page = await open({
		saved: {
			selected: ['bepo', 'ergol', 'ergopti'],
			heats: { count: 2 },
			userMetrics: [metric('m1', 'Broken', 'nonsense <'), metric('m2', 'Same', 'same_finger')]
		}
	});
	page.api.addLayouts([copyOf('neo2_new', 'neo2_new', 'Neo')]);
	await page.settle();
	const seen = watch(page);
	const title = () => page.text('answer_title');
	const note = () => page.one('.answer-note').textContent;
	const figure = () => page.one('.answer-figure strong').textContent;
	const drawing = () => page.one('.answer-drawing').textContent;
	const [best] = seen.results;
	const name = best.layout.name;
	const digits = (id) => E.metricDigits(id);
	const written = (value, d) =>
		value.toLocaleString('en', { minimumFractionDigits: d, maximumFractionDigits: d });
	const share = (value) => `${written(value, 1)}%`;

	await page.openView('typing');
	assert.equal(
		title(),
		tr('layout_analysis.answer.layers', { a: name, v: share(best.metrics.modifier_usage) })
	);
	assert.equal(figure(), share(best.metrics.modifier_usage));
	assert.equal(
		page.one('.answer-figure small').textContent,
		tr('layout_analysis.metric.modifier_usage')
	);

	// Only the boards the side-by-side view draws take part.
	await page.openView('heatmaps');
	const row = seen.results.slice(0, 2).sort((a, b) => b.metrics.home_row - a.metrics.home_row)[0];
	const neo = seen.results.find((r) => r.layout.name === 'Neo');
	assert.ok(neo.metrics.home_row > row.metrics.home_row && neo.rank > 2);
	assert.equal(
		title(),
		tr('layout_analysis.answer.best_on', {
			metric: tr('layout_analysis.metric.home_row'),
			a: row.layout.name
		})
	);
	assert.equal(
		note(),
		`${tr('layout_analysis.analysers.better.higher').replace(/^./, (c) => c.toUpperCase())}.`
	);
	assert.equal(
		figure().replace(/\u00a0/g, ''),
		`${written(row.metrics.home_row, digits('home_row'))}%`
	);

	await page.openView('fingers');
	assert.equal(
		note(),
		`${tr('layout_analysis.analysers.better.lower').replace(/^./, (c) => c.toUpperCase())}.`
	);

	await page.openView('trace');
	const text = corpusOf('sample').tables.words;
	const efforts = E.wordEfforts(E.layoutFromRows(libraryEntry(best.layout.id)), text, {
		keyboard: 'iso',
		format: page.$('la-format').value,
		weights: E.defaultWeights(),
		idealLoad: E.defaultIdealLoad(),
		shortcuts: E.defaultShortcuts(),
		formWeights: E.defaultFormFactorWeights()
	});
	assert.equal(
		title(),
		tr('layout_analysis.answer.word', { a: name, word: efforts.words[0].word })
	);
	assert.equal(figure(), written(efforts.words[0].effort, 1));

	await page.openView('pareto');
	assert.equal(note(), `${tr('layout_analysis.metric.sfb')} · ${tr('layout_analysis.metric.lsb')}`);
	const beaten = (r) =>
		seen.results.some(
			(o) =>
				o.metrics.sfb <= r.metrics.sfb &&
				o.metrics.lsb <= r.metrics.lsb &&
				(o.metrics.sfb < r.metrics.sfb || o.metrics.lsb < r.metrics.lsb)
		);
	const front = seen.results.filter((r) => !beaten(r));
	assert.equal(
		title(),
		tr('layout_analysis.answer.front', { k: front.length, n: seen.results.length })
	);
	for (const r of front) {
		assert.ok(drawing().includes(r.layout.name), r.layout.name);
		assert.ok(drawing().includes(written(r.metrics.sfb, digits('sfb'))), r.layout.name);
	}

	await page.openView('duel');
	const other = seen.results.find((r) => r.layout.id === page.$('la-frame-comp').value);
	const rows = page.all('#la-frame-diff-table tbody tr');
	const verdicts = rows.map((tr) => tr.querySelector('.la-delta').textContent);
	const count = (key) => verdicts.filter((v) => v.includes(tr(key))).length;
	const better = count('layout_analysis.details.verdict_better');
	const worse = count('layout_analysis.details.verdict_worse');
	const same = count('layout_analysis.details.verdict_same');
	assert.ok(better > 0 && worse > 0);
	assert.equal(
		title(),
		tr(`layout_analysis.answer.${better === worse ? 'duel_level' : 'duel'}`, {
			a: name,
			b: other.layout.name,
			k: better,
			n: better + worse + same
		})
	);

	// The visitor's measures the engine cannot read are left out.
	await page.openView('custom');
	assert.match(title(), /^Same: [\d.]+\s?%\s*on\s/);
	assert.ok(title().endsWith(`on ${name}.`), title());
	assert.ok(!drawing().includes('Broken'));
	assert.ok(drawing().includes('Same'));
	const own = title();
	page.$('la-frame-main').value = seen.results[1].layout.id;
	await page.fire('la-frame-main', 'change');
	assert.notEqual(title(), own);

	await page.openView('details');
	const standing = E.standing(seen.results, seen.results[1].layout.id);
	const [strong] = Object.entries(standing)
		.filter(([, s]) => s.others > 0)
		.sort((a, b) => b[1].beats / b[1].others - a[1].beats / a[1].others);
	assert.equal(
		note(),
		tr('layout_analysis.answer.strong', { metric: tr(`layout_analysis.metric.${strong[0]}`) })
	);

	// The measure search counts what it finds and leads to its view.
	const search = page.$('measure_search');
	search.value = tr('layout_analysis.metric.sfb');
	await page.fire(search, 'input');
	const results = page.all('#measure_search_results button');
	assert.ok(results.length > 0);
	assert.equal(
		page.text('measure_search_status'),
		tr('ui_typing.page_found', { count: results.length })
	);
	search.value = 'zzzz';
	await page.fire(search, 'input');
	assert.equal(page.text('measure_search_status'), tr('ui_typing.page_found', { count: 0 }));

	// The other analysers answer once they have scored.
	const generic = tr('layout_analysis.analysers.title');
	await page.openView('analysers');
	assert.equal(title(), generic);
	// The view reports itself on screen: its scoring starts.
	for (const { kind, observer } of page.observers)
		if (kind === 'IntersectionObserver') observer.callback([{ isIntersecting: true }]);
	for (let i = 0; i < 400 && title() === generic; i++) await wait();
	assert.notEqual(title(), generic);
	assert.match(title().replace(/\s+/g, ' '), /: first for \d+ of \d+ analysers\.$/);
}

async function statusAnswers() {
	const DATA = read('LAYOUT_ANALYSIS_DATA');
	const corpus = DATA.corpora[DATA.corpora.length - 1];
	delete (window.LAYOUT_ANALYSIS_CORPORA || {})[corpus.id];
	const failed = await open({
		saved: { corpus: corpus.id },
		before: (p) => p.failScripts.add(corpus.script.split('/').pop())
	});
	assert.equal(failed.text('answer_title'), tr('layout_analysis.status.corpus_failed'));

	// A corpus without a word table has no hardest word to show.
	const counts = corpusOf('sample');
	delete counts.tables.words;
	const bare = await open({ host: { corpora: [counts] } });
	await bare.openView('trace');
	assert.equal(bare.text('answer_title'), tr('layout_analysis.answer.follow'));
	const none = corpusOf('sample');
	none.tables.words = {};
	const empty = await open({ host: { corpora: [none] } });
	await empty.openView('trace');
	assert.equal(empty.text('answer_title'), tr('layout_analysis.answer.follow'));
}

async function main() {
	// The first mount loads the page's scripts, which the corpora are built with.
	await open();
	await corpora();
	await formats();
	await editorLayouts();
	await addedLayouts();
	await listeners();
	await languages();
	await typingEvents();
	await sheets();
	await sharedViews();
	await instance();
	await answers();
	await statusAnswers();
	console.log('comparer host API and frame: OK');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
