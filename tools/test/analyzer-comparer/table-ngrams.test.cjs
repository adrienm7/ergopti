// tools/test/analyzer-comparer/table-ngrams.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Worst N-grams and Thin Gaps
 * DESCRIPTION:
 * Drives the worst n-grams of the layout in detail, with its board and corpus
 * words, and the finger table where a gap is nothing or barely something.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, read } = require('../lib/comparer-mount.cjs');
const { S, info } = require('./table-helpers.cjs');

/** QWERTY alone, over texts of one finger and of same-finger words. */
async function mountEdges() {
	// Every word types « e d » with one finger: more words than a row lists.
	const WORDS = 'bed red fed led wed med ned ted zed ped shed sled bred fled pled ';
	const none = { lp: 0, lr: 0, lm: 0, li: 100, ri: 0, rm: 0, rr: 0, rp: 0 };
	let texts;
	const page = await mount({
		search: '?details=qwerty',
		saved: { selected: ['qwerty'], idealLoad: none },
		before: () => {
			const bare = corpusOf('bare', WORDS);
			delete bare.tables.words;
			texts = [
				corpusOf('one', 'ffff'.repeat(50)),
				corpusOf('rare', `${'f'.repeat(1999)}a`),
				corpusOf('words', WORDS.repeat(3)),
				bare
			];
			globalThis.LAYOUT_ANALYSIS_HOST.corpora = texts;
		}
	});
	const state = { page, texts };
	page.comparer.onResults((list) => (state.results = list));
	return state;
}

/** Gaps of exactly nothing, of 0.05 and of a metric that is zero everywhere. */
async function thinGaps(state) {
	const { page } = state;
	const bodyRows = () => page.all('#la-finger-table tbody tr:not(.la-ideal-row)');
	const cells = () => bodyRows()[0].children;
	const gaps = () =>
		Array.from(cells())
			.slice(1, 9)
			.map((c) => [c.querySelector('small').textContent, c.className.trim()]);

	// The load is exactly the ideal: no gap, no colour, and bars of a zero metric stay empty.
	await page.openView('fingers');
	assert.equal(state.results[0].fingerShares.li, 100);
	assert.deepEqual(gaps(), Array(8).fill(['0.0', 'la-cell']));
	for (const cell of Array.from(cells()).slice(1, 9))
		assert.equal(cell.style.getPropertyValue('--la-share'), '0%');
	await page.openView('bigrams');
	assert.equal(state.results[0].metrics.sfb, 0);
	assert.equal(page.one('#la-chart-sfb').parentNode.querySelector('.la-bar').style.width, '0%');
	assert.equal(page.one('#la-chart-sfb').parentNode.querySelector('p:not(.la-direction)'), null);

	// One press in 2000: a gap of 0.05 is written, a smaller one is none.
	await page.choose('la-corpus', 'rare');
	await page.openView('fingers');
	assert.equal(state.results[0].fingerShares.lp, 0.05);
	assert.deepEqual(gaps()[0], [`+${info().format(0.05, 1)}`, 'la-cell la-cell-over']);
	assert.deepEqual(gaps()[3], ['0.0', 'la-cell']);
}

/** The worst n-grams of the layout in detail, on a board of its own. */
async function worstGroups({ page, texts }) {
	const E = read('LAYOUT_ANALYSIS');
	// The worst n-grams of the layout in detail, on a board of its own.
	await page.choose('la-corpus', 'words');
	await page.openView('chains');
	const qwerty = E.libraryLayouts().find((l) => l.id === 'qwerty');
	const tables = texts[2].tables;
	const groups = E.analyse(qwerty, tables, { keyboard: 'iso', keyGroups: true }).topGroups;
	assert.equal(
		page.text('la-ngrams-caption'),
		S('layout_analysis.ngrams.caption', { layout: qwerty.name })
	);
	const written = page.all('#la-ngrams-list .la-ngram').map((b) => b.getAttribute('aria-label'));
	const WORST = read('window.LAYOUT_ANALYSIS_WORST');
	const expected = WORST.EVENTS.flatMap((event) =>
		(groups[event] || [])
			.slice(0, WORST.DEFAULT_LIMIT)
			.map(
				(g) =>
					`${g.keys.map((code) => WORST.keyLabel(qwerty, code)).join(' ')}: ${info().measure(g.share, 2, '%')}`
			)
	);
	assert.ok(expected.length > 0);
	assert.deepEqual(written, expected);
	const board = page.$('la-ngrams-board');
	const key = (code) => board.querySelector(`[data-key-id="${code}"] .keyviz-button`);
	assert.ok(key('KeyE').getAttribute('aria-description').startsWith('e;'));
	assert.ok(!board.classList.contains('la-heatmap-diff'));
}

/** A row shows its keys on that board, and lists the corpus's words typing them. */
async function rowKeysAndWords({ page, texts }) {
	const E = read('LAYOUT_ANALYSIS');
	const qwerty = E.libraryLayouts().find((l) => l.id === 'qwerty');
	const tables = texts[2].tables;
	const board = page.$('la-ngrams-board');
	// A row shows its keys on that board, and lists the corpus's words typing them.
	const row = page
		.all('#la-ngrams-list .la-ngram')
		.find((b) => b.getAttribute('aria-label').startsWith('e d:'));
	await page.fire(row, 'focus');
	const lit = () =>
		board.querySelectorAll('.la-ngram-key').map((k) => k.closest('[data-key-id]').dataset.keyId);
	assert.deepEqual(lit().sort(), ['KeyD', 'KeyE']);
	const words = row.parentNode.querySelector('.la-ngram-words');
	await page.press(words);
	const hits = E.wordsWithKeys(qwerty, tables.words, ['KeyE', 'KeyD'], {
		keyboard: 'iso',
		limit: 12
	});
	assert.equal(hits.words.length, 12);
	assert.equal(
		row.parentNode.querySelector('.la-ngram-found').textContent,
		S('layout_analysis.trace.words_found', {
			words: hits.words.map((w) => w.word).join(', '),
			count: hits.occurrences
		})
	);

	// A corpus without a word table offers no words.
	await page.choose('la-corpus', 'bare');
	await page.openView('chains');
	assert.ok(page.all('#la-ngrams-list .la-ngram').length > 0);
	assert.equal(page.all('#la-ngrams-list .la-ngram-words').length, 0);
}

async function ngrams() {
	const state = await mountEdges();
	await thinGaps(state);
	await worstGroups(state);
	await rowKeysAndWords(state);
}

async function main() {
	await ngrams();
	console.log('OK analyzer-comparer/table-ngrams');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
