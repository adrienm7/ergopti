// tools/test/analyzer-comparer/analysis-text.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Compared Texts Gate
 * DESCRIPTION:
 * Which text each layout types: the « + » layouts on the keys typed, and a
 * corpus typed with the magic-key shortcuts, or refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read, SAMPLE } = require('../lib/comparer-mount.cjs');
const h = require('./analysis-helpers.cjs');

const say = h.stringsOf('en');

/** « My typing » with both texts, its « + » layout ticked. */
async function mountTwoTexts() {
	const hosted = [];
	const typed = {};
	const page = await mount({
		saved: { corpus: 'my_typing', textMode: 'mixed', selected: ['bepo'], plus: ['bepo'] },
		host: { corpora: hosted },
		before: () => {
			// The engine exists once the page's scripts are loaded.
			const E = read('LAYOUT_ANALYSIS');
			Object.assign(typed, E.ngramsFromText('zzqj kkwx vvbn qpqp '.repeat(20)));
			typed.final = E.ngramsFromText(SAMPLE.repeat(2));
			hosted.push({ id: 'my_typing', title: 'My typing', tables: typed });
			h.harness(['bepo', 'ergol']);
		}
	});
	return { page, typed };
}

/** The « + » layout types the keys typed, the other the final text. */
function checkTables(page, typed, seen) {
	const E = read('LAYOUT_ANALYSIS');
	const [plain, plus] = ['bepo', 'bepo+'].map((id) => seen.results.find((r) => r.layout.id === id));
	assert.equal(plus.layout.name, 'bépo+');
	assert.equal(plain.layout.name, 'bépo');
	assert.equal(seen.context.layouts.get('bepo+').name, 'bépo+');
	const raw = E.prepareNgrams(typed);
	const final = E.prepareNgrams(typed.final);
	assert.equal(seen.context.tablesOf(plus).totalChars, raw.totalChars);
	assert.equal(seen.context.tablesOf(plain).totalChars, final.totalChars);
	assert.notEqual(raw.totalChars, final.totalChars);
	const options = { keyboard: 'iso', format: E.defaultKeyboardFormat() };
	assert.deepEqual(plus.metrics, E.analyse(h.libraryOf('bepo'), raw, options).metrics);
	assert.deepEqual(plain.metrics, E.analyse(h.libraryOf('bepo'), final, options).metrics);
	const chars = window.LAYOUT_ANALYSIS_INFO.format(final.totalChars, 0);
	assert.equal(page.text('la-status'), say('status.ready', { count: 2, chars, ms: 0 }));
}

async function plusLayouts() {
	const { page, typed } = await mountTwoTexts();
	const seen = h.follow(page);
	const ids = () => seen.results.map((r) => r.layout.id).sort();
	// One ticked and one « + »: two results, not none.
	assert.deepEqual(ids(), ['bepo', 'bepo+']);
	checkTables(page, typed, seen);
	// The « + » layout alone is still a comparison.
	await h.tick(page, 'bepo', false);
	assert.deepEqual(ids(), ['bepo+']);
	// Its own details are analysed on the keys typed.
	await page.openView('details');
	assert.ok(page.all('#la-heatmap *').length > 0);
	await page.openView('overview');
	// The keys typed everywhere: no « + » layout is left.
	await h.tick(page, 'bepo', true);
	await page.choose('la-text-mode', 'typed');
	assert.deepEqual(ids(), ['bepo']);
}

/** Two layouts on a host corpus, asked to type it with the shortcuts. */
async function mountShortcuts(text) {
	const E = read('LAYOUT_ANALYSIS');
	const sections = window.LAYOUT_HOTSTRING_CATALOGUE.sections
		.filter((s) => !s.driver_rule)
		.map((s) => s.id);
	const custom = {
		hash: E.hashText(text.trim()),
		tables: E.ngramsFromText(text),
		words: E.wordsFromText(text)
	};
	return mount({
		saved: { selected: ['bepo', 'ergol'], plusTyping: true, plusSections: sections, custom },
		before: () => h.harness(['bepo', 'ergol'])
	});
}

async function shortcuts() {
	const text = SAMPLE.repeat(2);
	const page = await mountShortcuts(text);
	// A host text already holds the keys typed: refused in words.
	const refusal = say('plus_typing.error.corpus_already_typed');
	assert.equal(page.text('la-status'), refusal);
	assert.equal(page.text('la-shortcuts-report'), refusal);
	assert.equal(page.all('#la-chart tr').length, 0);
	assert.equal(page.text('la-table-count'), '');
	assert.deepEqual(h.busy(page), ['false', false]);
	// A pasted text can be typed with them: the refusal goes, each layout's
	// saving is listed against its own presses of the text as written.
	page.$('la-text').value = text;
	await page.choose('la-corpus', 'custom');
	assert.notEqual(page.text('la-shortcuts-report'), refusal);
	assert.equal(page.all('#la-chart tr').length, 2);
	const savings = Array.from(page.all('#la-shortcuts-savings-list li'), (li) => li.textContent);
	assert.equal(savings.length, 2);
	for (const name of ['bépo', 'Ergo-L'])
		assert.ok(
			savings.some((s) => s.includes(name)),
			name
		);
	assert.equal(page.$('la-shortcuts-savings').hidden, false);
}

async function main() {
	await plusLayouts();
	await shortcuts();
	console.log('OK: each layout is compared on the text it types.');
	process.exit(0);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
