// tools/test/analyzer-formats/analysis_panel.typing.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Panel Corpus Test
 * DESCRIPTION:
 * What the panel types its figures from: the reader's own typing sent by the
 * app, its final text or the keys typed, the corpus typed with the driver's
 * shortcuts, and what it says when a corpus cannot be had.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { studio, opened, wired } = require('./analysis_panel.page.cjs');

const metricOf = (ui, id = 'sfb') => ui.$(`tr[data-metric="${id}"]`).children[1].textContent;
const scoreOf = (ui) => ui.$('.la-panel-score').textContent;

const plain = (value) => JSON.parse(JSON.stringify(value));
const SETTINGS = 'ergopti.layout_analysis.v1';

/** The app's event with the reader's typing tables. */
function send(page, detail) {
	page.document.dispatchEvent({ type: 'studio-ngrams', detail, bubbles: false });
}

// =======================================
// ======= 1/ The reader's typing ========
// =======================================

async function myTyping() {
	const ui = opened();
	const { page, choose, show, told, $ } = ui;
	const metric = () => metricOf(ui);
	const tables = (text) => page.E.ngramsFromText(text);
	const options = () =>
		ui.panel.node.querySelectorAll('#la-panel-corpus option').map((o) => [o.value, o.textContent]);
	const value = () => $('#la-panel-corpus').value;
	await show(page.documentOf());
	await show(page.documentOf('colemak_dh'));
	assert.notEqual(told.results.at(-1).change, null);
	const alpha = metric();

	// The first arrival lists « My typing » first and chooses it.
	send(page, tables('frfrfrfrfr ededededed'));
	await page.settle();
	assert.equal(value(), 'my_typing');
	assert.deepEqual(options()[0], ['my_typing', page.strings['layout_analysis.corpus.my_typing']]);
	assert.notEqual(metric(), alpha);
	assert.equal(told.results.at(-1).change, null, 'another corpus: no comparison');
	const first = metric();

	// A later one replaces the tables, listed once.
	const count = told.results.length;
	send(page, tables('jkjkjk lolo'));
	await page.settle();
	assert.equal(told.results.length, count + 1);
	assert.notEqual(metric(), first);
	assert.equal(options().filter(([id]) => id === 'my_typing').length, 1);

	// The reader's choice of another corpus is kept, and nothing runs again.
	await choose('corpus', 'alpha');
	const kept = told.results.length;
	send(page, tables('frfrfrfrfr ededededed'));
	assert.equal(page.timers.size, 0);
	await page.settle();
	assert.equal(value(), 'alpha');
	assert.equal(told.results.length, kept);
	await choose('corpus', 'my_typing');
	assert.equal(metric(), first, 'the tables last sent are analysed');

	// Tables that are no n-gram tables are refused at the event.
	for (const bad of [{ chars: 1 }, { ...tables('abc'), final: { chars: 1 } }])
		assert.throws(() => send(page, bad));
}

/** Tables sent before the panel exists are chosen when it is created. */
async function beforeThePanel() {
	const page = studio();
	page.module();
	send(page, page.E.ngramsFromText('frfrfr eded'));
	const ui = wired(page, page.create());
	assert.equal(ui.$('#la-panel-corpus').value, 'my_typing');
	await ui.show(page.documentOf());
	assert.ok(metricOf(ui));
}

/** The final text or the keys typed, as the Comparer is set. */
async function textModes() {
	const ui = opened();
	const { page, show } = ui;
	const metric = (id) => metricOf(ui, id);
	const tables = page.E.ngramsFromText('frfrfrfr');
	tables.final = page.E.ngramsFromText('asdasdasd');
	send(page, tables);
	const shown = async (textMode) => {
		page.storage.setItem(SETTINGS, JSON.stringify({ textMode }));
		await show(page.documentOf());
		return metric('sfb') + metric('home_row');
	};
	const typed = await shown('typed');
	const final = await shown('final');
	assert.notEqual(typed, final);
	assert.equal(await shown('mixed'), final);
	assert.equal(await shown('nonsense'), typed, 'an unknown mode reads the keys typed');
	assert.equal(await shown(undefined), typed);
}

// ==========================================
// ======= 2/ A corpus that fails ===========
// ==========================================

async function failedCorpus() {
	const page = studio();
	const panel = page.create();
	const ui = wired(page, panel);
	const { show, told, $ } = ui;
	const score = () => scoreOf(ui);
	const tables = page.context.LAYOUT_ANALYSIS_CORPORA.alpha;
	delete page.context.LAYOUT_ANALYSIS_CORPORA.alpha;
	page.context.LAYOUT_ANALYSIS_HOST = { loadCorpus: async () => Promise.reject(new Error('net')) };
	await show(page.documentOf());
	assert.equal(score(), page.strings['layout_analysis.status.corpus_failed']);
	assert.equal(told.results.at(-1), null);
	assert.equal($('table.la-panel-metrics').children.length, 0);
	page.context.LAYOUT_ANALYSIS_CORPORA.alpha = tables;
	await show(page.documentOf());
	assert.match(score(), /of 4/);
}

/** A corpus still loading when the reader changes their mind says and draws nothing. */
async function lateCorpus() {
	for (const fails of [false, true]) {
		const page = studio();
		const ui = wired(page, page.create());
		const { show, told, choose } = ui;
		const score = () => scoreOf(ui);
		const tables = page.context.LAYOUT_ANALYSIS_CORPORA.alpha;
		delete page.context.LAYOUT_ANALYSIS_CORPORA.alpha;
		let finish;
		page.context.LAYOUT_ANALYSIS_HOST = {
			loadCorpus: () =>
				new Promise((resolve, reject) => {
					finish = () => {
						if (fails) return reject(new Error('net'));
						page.context.LAYOUT_ANALYSIS_CORPORA.alpha = tables;
						resolve();
					};
				})
		};
		await show(page.documentOf());
		await choose('corpus', 'beta');
		const shown = score();
		const count = told.results.length;
		assert.match(shown, /of 4/);
		finish();
		await page.settle();
		assert.equal(score(), shown, `fails: ${fails}`);
		assert.equal(told.results.length, count, `fails: ${fails}`);
	}
}

// =========================================================
// ======= 3/ Typed with the driver's shortcuts ============
// =========================================================

const TEXT = 'the ten tents then tell the tester to eat the tea there, the text';

/** A page whose corpus has a text and whose host or boxes give hotstrings. */
function shortcutPage({ host, stored, refuse } = {}) {
	const page = studio({ stored, texts: { alpha: TEXT, beta: 'the other text, the end' } });
	const files = page.context.LAYOUT_ANALYSIS_FILES;
	const source = { alpha: TEXT, beta: 'the other text, the end' };
	const state = { refuse };
	page.context.LAYOUT_ANALYSIS_FILES = {
		...files,
		builtinText: async (corpus) => {
			if (state.refuse) throw Object.assign(new Error(state.refuse), { code: state.refuse });
			return source[corpus.id];
		}
	};
	if (host) page.context.LAYOUT_ANALYSIS_HOST = host;
	return { page, state };
}

const HOTSTRING = { trigger: 'xq', output: 'the', auto_expand: true };
const reader = {
	loadHotstrings: async () => ({ sections: [], personal: [HOTSTRING] })
};

async function shortcuts() {
	const { page } = shortcutPage({ host: reader });
	const ui = wired(page, page.create());
	const { show, told, $, choose } = ui;
	const metric = (id) => metricOf(ui, id);
	const score = () => scoreOf(ui);
	const report = () => $('#la-panel-shortcuts-report').textContent;
	await show(page.documentOf('colemak_dh'));
	await show(page.documentOf('qwerty'));
	const change = told.results.at(-1).change;
	assert.notEqual(change, null);
	const plainMetric = metric('distance');
	const box = $('#la-panel-shortcuts');
	box.checked = true;
	box.fire('change');
	assert.equal(report(), page.strings['layout_analysis.plus_typing.none'], 'shown before it runs');
	await page.settle();
	assert.equal(told.results.at(-1).change, null, 'another way of typing: no comparison');
	assert.notEqual(metric('distance'), plainMetric, 'the keys typed are analysed');
	assert.ok(report().length > 0);
	assert.notEqual(report(), page.strings['layout_analysis.plus_typing.none']);
	assert.equal($('#la-panel-shortcuts-savings').hidden, false, 'the presses saved');
	const saving = $('#la-panel-shortcuts-savings-list').textContent;
	assert.ok(saving.includes('Mine'), saving);
	assert.equal(
		JSON.parse(page.storage.values.get('ergopti.layout_analysis.panel.v1')).plusTyping,
		true
	);
	assert.match(score(), /of 4/);
	const typedScore = score();

	// Another corpus typed the same way, and back: the same figures.
	await choose('corpus', 'beta');
	await choose('corpus', 'alpha');
	assert.equal(score(), typedScore);

	box.checked = false;
	box.fire('change');
	await page.settle();
	assert.equal(metric('distance'), plainMetric);
	assert.equal($('#la-panel-shortcuts-report').hidden, true);
}

/**
 * A corpus typed with the shortcuts reads its text alone: until its tables are
 * loaded too, its word table is not there, and the worst pairs open no words.
 */
async function shortcutsWithoutTables() {
	const plusTyping = { 'ergopti.layout_analysis.panel.v1': { plusTyping: true } };
	const { page } = shortcutPage({ host: reader, stored: plusTyping });
	const tables = page.context.LAYOUT_ANALYSIS_CORPORA;
	tables.alpha.words = { the: 3 };
	page.context.LAYOUT_ANALYSIS_CORPORA = undefined;
	const ui = wired(page, page.create());
	const { show, $ } = ui;
	const openers = () => ui.panel.node.querySelectorAll('button.la-ngram-words').length;
	await show(page.documentOf('qwerty'));
	assert.match(scoreOf(ui), /of 4/);
	assert.ok(ui.panel.node.querySelectorAll('button.la-ngram').length > 0);
	assert.equal(openers(), 0);

	page.context.LAYOUT_ANALYSIS_CORPORA = tables;
	const box = $('#la-panel-shortcuts');
	box.checked = false;
	box.fire('change');
	await page.settle();
	assert.ok(openers() > 0, 'the tables loaded bring the words');
}

/** A ticked section changes the keys typed, and is saved. */
async function sections() {
	const { page } = shortcutPage({ stored: {} });
	const ui = wired(page, page.create());
	const { show, told, $ } = ui;
	await show(page.documentOf('colemak_dh'));
	await show(page.documentOf('qwerty'));
	const box = $('#la-panel-shortcuts');
	box.checked = true;
	box.fire('change');
	await page.settle();
	assert.equal(
		$('#la-panel-shortcuts-report').textContent,
		page.strings['layout_analysis.plus_typing.none'],
		'nothing ticked: nothing typed with'
	);
	await show(page.documentOf('colemak_dh'));
	assert.notEqual(told.results.at(-1).change, null);
	const section = ui.panel.node.querySelectorAll('.la-panel-sections input')[0];
	section.checked = true;
	section.fire('change');
	await page.settle();
	assert.deepEqual(
		JSON.parse(page.storage.values.get('ergopti.layout_analysis.panel.v1')).plusSections,
		[section.value]
	);
	assert.equal(told.results.at(-1).change, null, 'other hotstrings: no comparison');
}

async function refusals() {
	for (const code of ['corpus_has_no_text', 'corpus_text_unavailable']) {
		const { page, state } = shortcutPage({ host: reader, refuse: code });
		const ui = wired(page, page.create());
		const { show, told, $ } = ui;
		const score = () => scoreOf(ui);
		const box = $('#la-panel-shortcuts');
		box.checked = true;
		box.fire('change');
		await show(page.documentOf());
		const words = page.strings[`layout_analysis.plus_typing.error.${code}`];
		assert.equal(score(), words);
		assert.equal($('#la-panel-shortcuts-report').textContent, words);
		assert.equal(told.results.at(-1), null);
		// Once the text reads again, the refusal is gone.
		state.refuse = null;
		await show(page.documentOf('azerty'));
		assert.match(score(), /of 4/);
		assert.notEqual($('#la-panel-shortcuts-report').textContent, words);
	}
}

/** « My typing » offers its own corpus words when the app sends a word table. */
async function myWords() {
	const ui = opened();
	const { page, show, $ } = ui;
	const tables = page.E.ngramsFromText('az za az azaz');
	send(page, tables);
	await show(page.documentOf('qwerty'));
	assert.equal($('button.la-ngram-words'), null, 'no word table, no words');
	send(page, { ...tables, words: [['azaz', 7]] });
	await page.settle();
	const item = ui.panel.node
		.querySelectorAll('button.la-ngram')
		.find((button) => button.getAttribute('aria-label').startsWith('a z')).parentNode;
	item.querySelector('button.la-ngram-words').click();
	assert.ok(item.querySelector('.la-ngram-found').textContent.includes('azaz'));
}

/** Each corpus typed with the shortcuts ranks the library on its own keys. */
async function typedRankings() {
	const { page } = shortcutPage({ stored: {} });
	const ranking = page.context.LAYOUT_ANALYSIS_RANKING;
	let ranked = 0;
	page.context.LAYOUT_ANALYSIS_RANKING = {
		...ranking,
		scoreOf: (...args) => {
			ranked++;
			return ranking.scoreOf(...args);
		}
	};
	const ui = wired(page, page.create());
	const { show, $ } = ui;
	const tick = async (at, on) => {
		const section = ui.panel.node.querySelectorAll('.la-panel-sections input')[at];
		section.checked = on;
		section.fire('change');
		await page.settle();
	};
	await show(page.documentOf());
	const box = $('#la-panel-shortcuts');
	box.checked = true;
	box.fire('change');
	await tick(0, true);
	const one = ranked;
	await show(page.documentOf('azerty'));
	assert.equal(ranked, one, 'the same typed corpus is ranked once');
	// Another typed corpus, chosen while one is shown.
	await tick(1, true);
	assert.equal(ranked, one + 3, 'ranked again on its keys');
}

/**
 * The layouts that cannot type the magic key are named and have no saving; the
 * others have theirs and nothing is named.
 */
async function magicKey() {
	const personal = [{ trigger: 't\u2605', output: 'the', auto_expand: true }];
	const host = { loadHotstrings: async () => ({ sections: [], personal }) };
	for (const lacking of [false, true]) {
		const { page } = shortcutPage({ host });
		const ui = wired(page, page.create());
		const { show, $ } = ui;
		const box = $('#la-panel-shortcuts');
		box.checked = true;
		box.fire('change');
		const doc = page.documentOf('qwerty');
		// QWERTY gives the magic key its « ; »: a layout without it cannot type it.
		if (lacking) for (const layer of doc.layers) delete layer.keys.Semicolon;
		await show(doc);
		const report = $('#la-panel-shortcuts-report').textContent;
		assert.equal(report.includes('Mine (;'), lacking, report);
		assert.ok(!report.includes('Stryker') && !report.includes('undefined'), report);
		assert.equal($('#la-panel-shortcuts-savings').hidden, lacking, report);
		assert.equal($('#la-panel-shortcuts-savings-list').children.length, lacking ? 0 : 1);
	}
}

module.exports = async () => {
	await myWords();
	await typedRankings();
	await magicKey();
	await myTyping();
	await beforeThePanel();
	await textModes();
	await failedCorpus();
	await lateCorpus();
	await shortcuts();
	await shortcutsWithoutTables();
	await sections();
	await refusals();
};
