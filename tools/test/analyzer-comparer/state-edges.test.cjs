// tools/test/analyzer-comparer/state-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's State at Its Edges
 * DESCRIPTION:
 * A library layout of no board, a page without a host, an undo that leaves the
 * fingering as it is, a handover naming a text the page cannot take, a second
 * corpus of two texts, and a text typed with the shortcuts: with none ticked,
 * and with layouts that can and cannot type the magic key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read, corpusOf, SAMPLE, strings } = require('../lib/comparer-mount.cjs');
const { name } = require('../../lib/product/products.cjs');

const HOUSE = name('layout', 'slug');
const HANDOVER = 'ergopti.studio.comparer_view.v1';
const S = strings('en');

const engine = () => read('LAYOUT_ANALYSIS');
const ticked = (page) =>
	page
		.all('.la-layout-item')
		.filter((li) => li.querySelector('input').checked)
		.map((li) => li.querySelector('.la-layout-name').textContent);

/** A layout made for no board is kept beside its family's twin on a first visit. */
async function noBoard() {
	await mount();
	const E = engine();
	const { libraryLayouts } = E;
	const qwerty = libraryLayouts().find((l) => l.id === 'qwerty');
	const twin = (id, geometry) => ({ ...qwerty, id, name: id, family: 'twins', geometry });
	try {
		E.libraryLayouts = () => [qwerty, twin('for_iso', 'iso'), twin('for_none', '')];
		const page = await mount({ saved: null });
		assert.ok(ticked(page).includes('for_none'), ticked(page).join());
		assert.ok(ticked(page).includes('for_iso'));
	} finally {
		E.libraryLayouts = libraryLayouts;
	}
}

/** Without a host, the corpora are the built-in ones and the reader's text. */
async function noHost() {
	const page = await mount({ host: null });
	const ids = Array.from(page.$('la-corpus').querySelectorAll('option'), (o) => o.value);
	assert.ok(ids.length > 1);
	assert.ok(ids.every((id) => typeof id === 'string' && id !== '' && id !== 'undefined'));
}

/** Undoing a weight writes no fingering: none changed. */
async function undoWritesNoFingering() {
	const written = [];
	const page = await mount({
		before: (p) => {
			for (const call of ['setItem', 'removeItem']) {
				const real = p.localStorage[call].bind(p.localStorage);
				p.localStorage[call] = (key, ...rest) => {
					written.push(key);
					return real(key, ...rest);
				};
			}
		}
	});
	await page.choose('la-weight-sfb', '300');
	await page.press('la-undo');
	assert.ok(written.length > 0, 'the settings were saved');
	assert.deepEqual(
		written.filter((key) => key.includes('profiles')),
		[]
	);
}

/** A handover names a corpus of the page, never one it lacks or its empty field. */
async function handover() {
	for (const corpus of ['nope', 'custom']) {
		const page = await mount({
			before: (p) =>
				p.sessionStorage.setItem(HANDOVER, JSON.stringify({ view: 'table', corpus, keyboard: '' }))
		});
		assert.equal(page.$('la-corpus').value, 'sample', corpus);
	}
}

/** The second corpus of two texts offers its text mode. */
async function secondOfTwoTexts() {
	await mount();
	const two = corpusOf('my_typing', 'qpqp zzkk '.repeat(20));
	two.tables.final = engine().ngramsFromText(SAMPLE);
	const page = await mount({ host: { corpora: [corpusOf('sample'), two] } });
	await page.choose('la-corpus', 'my_typing');
	assert.equal(page.$('la-text-mode').disabled, false);
}

async function typedWith(sections, selected, written = SAMPLE) {
	await mount();
	const E = engine();
	const text = written.repeat(2);
	const custom = {
		hash: E.hashText(text.trim()),
		tables: E.ngramsFromText(text),
		words: E.wordsFromText(text)
	};
	const page = await mount({
		saved: { corpus: 'custom', custom, selected, plusTyping: true, plusSections: sections },
		before: (p) => {
			p.sessionStorage.clear();
		}
	});
	page.$('la-text').value = text;
	await page.choose('la-corpus', 'custom');
	return page;
}

const boxes = (page) => page.all('#la-shortcuts-box input[type="checkbox"]');

/** With no section ticked there is nothing to type, and the report says so. */
async function noSection() {
	const page = await typedWith([], ['qwerty']);
	assert.equal(page.text('la-shortcuts-report'), S['layout_analysis.plus_typing.none']);
}

/**
 * Each section has its box, ticked as saved; a layout without the magic key is
 * named as unable to type it, the one that has it is not.
 */
async function magicKey() {
	await mount();
	const sections = window.LAYOUT_HOTSTRING_CATALOGUE.sections
		.filter((s) => !s.driver_rule)
		.map((s) => s.id);
	// Words the magic key writes from an abbreviation.
	const page = await typedWith(
		sections,
		[HOUSE, 'bepo', 'qwerty'],
		'bonjour, beaucoup de choses et toujours la même appellation. '
	);
	const all = boxes(page).filter((box) => box.parentElement.className === 'la-check');
	assert.ok(all.length > sections.length, 'a box for each section, beside the option');
	assert.ok(all.filter((box) => box.checked).length >= sections.length);
	const report = page.text('la-shortcuts-report');
	const named = (id) =>
		engine()
			.libraryLayouts()
			.find((l) => l.id === id).name;
	assert.ok(report.includes(`${named('bepo')} (★`), report);
	assert.ok(!report.includes(`${named(HOUSE)} (★`), report);
	// QWERTY types the magic key on a key it has: « ; », not the star.
	assert.ok(!report.includes(`${named('qwerty')} (`), report);
	let lacking;
	page.comparer.onResults((results) => {
		lacking = (id) => results.find((r) => r.layout.id === id).coverage.unsupportedChars || {};
	});
	assert.ok(!lacking('qwerty')['★'], 'QWERTY types its own character, not the star');
	assert.ok(lacking('bepo')['★'] > 0);
}

(async () => {
	for (const scenario of [
		noBoard,
		noHost,
		undoWritesNoFingering,
		handover,
		secondOfTwoTexts,
		noSection,
		magicKey
	])
		await scenario();
	console.log('[OK] the Comparer’s state at its edges');
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
