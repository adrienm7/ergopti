// tools/test/analyzer-comparer/layouts-list.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Layout List
 * DESCRIPTION:
 * The « Layouts » sheet, driven as a reader does: the search and its filters,
 * the alphabetical list and its letter index, the ticks and the « + » twins.
 *
 * FEATURES & RATIONALE:
 * 1. Host layouts with chosen names, authors, family and language stand for
 *    the cases the library does not hold together.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, dom } = require('../lib/comparer-mount.cjs');
const {
	say,
	KEPT,
	trim,
	layout,
	names,
	item,
	box,
	ranking,
	run
} = require('./layouts-helpers.cjs');

/** The arguments an element's method is called with from now on. */
function spy(element, method) {
	const calls = [];
	const original = element[method].bind(element);
	element[method] = (...args) => {
		calls.push(args);
		return original(...args);
	};
	return calls;
}

const hostLayouts = () => [
	layout('zz_dot', '.dot zzq'),
	layout('zz_b', 'zzq same'),
	layout('zz_a', 'Zzq same', { authors: ['Ada Byron', 'Alan Turing'] }),
	layout('zz_e', 'Éclair zzq', { family: 'patisserie' }),
	layout('zz_f', 'Ecole zzq', { language: 'fr' }),
	layout('zz_1', '1st zzq', { language: 'de' })
];
const EXTRA = 6;
const TOTAL = KEPT.length + EXTRA;
const count = (shown, selected) => say('layouts.count', { shown, total: TOTAL, selected });
const headings = (page) => page.all('.la-letter').map((node) => node.textContent);
const search = (page, text) => page.choose('la-filter', text);

/** The list in alphabetical order under its letter headings. */
async function orderAndSections(page) {
	// Nothing chosen yet: every layout is ticked, and the count says so.
	assert.equal(page.text('la-pick-count'), count(TOTAL, TOTAL));
	assert.deepEqual(headings(page), ['#', 'A', 'B', 'C', 'E', 'Q', 'Z']);
	await search(page, 'zzq');
	// Alphabetical without accents or case; equal names by their id.
	const sorted = ['.dot zzq', '1st zzq', 'Éclair zzq', 'Ecole zzq', 'Zzq same', 'zzq same'];
	assert.deepEqual(names(page), sorted);
	assert.deepEqual(headings(page), ['#', 'E', 'Z']);
	const sections = page.all('#la-layout-list .la-letter-group');
	const ids = ['la-letter-other', 'la-letter-E', 'la-letter-Z'];
	assert.deepEqual(
		sections.map((section) => [
			section.getAttribute('aria-labelledby'),
			section.querySelector('h3').id,
			section.querySelector('ul').className,
			section.querySelectorAll('ul > li').length
		]),
		ids.map((id) => [id, id, 'la-letter-items', 2])
	);
	assert.equal(page.one('#la-letter-E').tabIndex, -1);
	assert.equal(page.text('la-pick-count'), count(6, TOTAL));
}

/** The letter index names each heading and jumps to it. */
async function letterIndex(page) {
	const letters = page.$('la-letters');
	assert.equal(letters.hidden, false);
	assert.equal(letters.getAttribute('aria-label'), say('layouts.letters'));
	const jumps = page.all('#la-letters a');
	assert.deepEqual(
		jumps.map((a) => [a.textContent, a.getAttribute('href'), a.title, a.className]),
		['#', 'E', 'Z'].map((letter) => [
			letter,
			`#la-letter-${letter === '#' ? 'other' : letter}`,
			say('layouts.jump', { letter }),
			'la-letter-jump'
		])
	);
	const scrolls = spy(page.one('#la-letter-E'), 'scrollIntoView');
	const first = box(page, 'Éclair zzq');
	const focuses = spy(first, 'focus');
	const click = new dom.Event('click', { bubbles: true, cancelable: true });
	jumps[1].dispatchEvent(click);
	assert.equal(click.defaultPrevented, true);
	assert.deepEqual(scrolls, [[{ block: 'start' }]]);
	assert.deepEqual(focuses, [[{ preventScroll: true }]]);
	assert.equal(page.document.activeElement, first);
}

/** What the search finds; with one letter or none there is no index. */
async function searchWords(page) {
	for (const [text, shown, jumpCount] of [
		['éCLAIR', 1, 1],
		['nothing-like-this', 0, 0],
		// Every word, in any order: name, id, family and authors are read.
		['  zzq   ECLAIR ', 1, 1],
		['zz_f', 1, 1],
		['patisserie', 1, 1],
		['turing byron', 1, 1],
		['eclair ecole', 0, 0],
		// Words do not run across two fields.
		['adaalan', 0, 0],
		['stryker', 0, 0]
	]) {
		await search(page, text);
		assert.equal(names(page).length, shown, text);
		assert.equal(page.all('#la-letters a').length, jumpCount, text);
		assert.equal(page.$('la-letters').hidden, true, text);
		assert.equal(page.text('la-pick-count'), count(shown, TOTAL), text);
	}
}

/** Each item: its box, its name and its authors beside the label. */
async function itemShape(page) {
	await search(page, 'zzq same');
	const ada = item(page, 'Zzq same');
	assert.equal(ada.querySelector('small').textContent, 'Ada Byron, Alan Turing');
	assert.equal(ada.querySelector('small').className, 'la-layout-meta');
	assert.equal(item(page, 'zzq same').querySelector('small'), null);
	assert.equal(box(page, 'Zzq same').type, 'checkbox');
	assert.equal(box(page, 'Zzq same').checked, true);
	assert.equal(ada.className, 'la-layout-item la-picked');
	assert.equal(ada.querySelector('label').className, 'la-layout');
	// A host's layout is not one the user keeps, and « My typing » is not chosen.
	assert.equal(page.all('.la-mine-actions').length, 0);
	assert.equal(page.all('.la-own').length, 0);
	assert.equal(page.all('.la-plus').length, 0);
}

/** The filters by origin and language narrow the search. */
async function originAndLanguage(page) {
	await search(page, '');
	await page.choose('la-pick-origin', 'user');
	assert.equal(names(page).length, EXTRA);
	await page.choose('la-pick-language', 'de');
	assert.deepEqual(names(page), ['1st zzq']);
	await search(page, 'eclair');
	assert.deepEqual(names(page), []);
	await search(page, '');
	await page.choose('la-pick-origin', '');
	await page.choose('la-pick-language', '');
	await page.choose('la-pick-origin', 'oxeylyzer');
	assert.deepEqual(names(page), ['Colemak']);
	await page.choose('la-pick-origin', '');
}

/** Unticking: unmarked, counted, saved, ranked again, and the visitor's own. */
async function ticks(page) {
	const seen = ranking(page);
	assert.ok(seen.ids.includes('zz_a'));
	await search(page, 'zzq same');
	const before = seen.times;
	await page.press(box(page, 'Zzq same'));
	assert.equal(item(page, 'Zzq same').className, 'la-layout-item');
	assert.equal(page.text('la-pick-count'), count(2, TOTAL - 1));
	assert.ok(seen.times > before);
	assert.ok(!seen.ids.includes('zz_a'));
	assert.equal(page.saved().selectionChosen, true);
	assert.ok(!page.saved().selected.includes('zz_a'));
	// Chosen ticks no longer follow the keyboard.
	await page.choose('la-keyboard', 'ansi');
	assert.equal(box(page, 'Zzq same').checked, false);
	await page.press(box(page, 'Zzq same'));
	assert.equal(item(page, 'Zzq same').className, 'la-layout-item la-picked');
	assert.ok(page.saved().selected.includes('zz_a'));
	assert.ok(seen.ids.includes('zz_a'));
}

async function listAndSearch() {
	const page = await mount({
		host: {},
		saved: { selected: ['qwerty'], selectionChosen: false },
		before: () => {
			trim();
			globalThis.LAYOUT_ANALYSIS_HOST.layouts = hostLayouts();
		}
	});
	for (const step of [
		orderAndSections,
		letterIndex,
		searchWords,
		itemShape,
		originAndLanguage,
		ticks
	])
		await step(page);
}

/** A link's ticks are shown, and become the visitor's at their first tick. */
async function linkedTicks() {
	const page = await mount({
		saved: { selected: ['bepo'] },
		search: '?layouts=qwerty,azerty',
		before: () => trim()
	});
	await page.press(box(page, 'Colemak'));
	assert.deepEqual(page.saved().selected.sort(), ['azerty', 'colemak', 'qwerty']);
}

/** On « My typing » read with both texts, each layout offers its « + » twin. */
async function plusTwins() {
	const typed = corpusOf('my_typing', 'abc abc abc');
	typed.tables.final = corpusOf('final', 'xyz xyz xyz').tables;
	const single = corpusOf('single', 'abc abc');
	const page = await mount({
		host: { corpora: [typed, single] },
		saved: {
			corpus: 'my_typing',
			textMode: 'mixed',
			selected: ['qwerty', 'bepo'],
			plus: ['bepo']
		},
		before: () => trim()
	});
	const seen = ranking(page);
	const label = (name) => item(page, name).querySelector('.la-plus');
	const plusOf = (name) => label(name).querySelector('input');
	const qwerty = 'QWERTY (US)';
	assert.equal(page.all('.la-plus').length, KEPT.length);
	assert.equal(label(qwerty).textContent, `${qwerty}+`);
	assert.equal(label(qwerty).title, say('text_mode.plus_title', { layout: `${qwerty}+` }));
	assert.deepEqual(
		[plusOf(qwerty).type, plusOf(qwerty).checked, plusOf(qwerty).disabled],
		['checkbox', false, false]
	);
	assert.equal(plusOf('bépo').checked, true);
	assert.deepEqual(seen.ids, ['bepo', 'bepo+', 'qwerty']);

	await page.press(plusOf(qwerty));
	assert.deepEqual(page.saved().plus.sort(), ['bepo', 'qwerty']);
	assert.deepEqual(seen.ids, ['bepo', 'bepo+', 'qwerty', 'qwerty+']);
	await page.press(plusOf(qwerty));
	assert.deepEqual(page.saved().plus, ['bepo']);
	assert.deepEqual(seen.ids, ['bepo', 'bepo+', 'qwerty']);

	// A read of « My typing » with one text only: the twins are greyed, and why.
	page.comparer.setCorpus({ id: 'my_typing', tables: single.tables });
	await page.settle();
	assert.equal(plusOf(qwerty).disabled, true);
	assert.equal(label(qwerty).title, say('text_mode.one_text'));

	// On another corpus the choice means nothing: no twin.
	await page.choose('la-corpus', 'single');
	assert.equal(page.all('.la-plus').length, 0);
}

run('layouts-list', [listAndSearch, linkedTicks, plusTwins]);
