// tools/test/test-site-compared-pairs.cjs

/**
 * ==============================================================================
 * MODULE: Compared Pairs Gate
 * DESCRIPTION:
 * The site's pages that compare two layouts (content/compare). Their words are
 * written by hand, their figures never are: a number typed in a sentence keeps
 * its value when a layout, a corpus or the analyser changes, and nobody sees it.
 *
 * WHAT IS CHECKED:
 * 1. No word file holds a digit outside a slot, but for the listed names.
 * 2. What the words claim of the measures is true of the generated data, and a
 *    false claim, an unknown measure and an unknown layout are refused.
 * 3. Each pair has one address, its words in every language with the same
 *    shape, a title and a description of the length search results show, and
 *    dated sources.
 * 4. The French addresses nobody.
 * 5. No sentence is on two pages: a page with two names swapped is no page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../lib/repo-paths.cjs');
const seoConfig = require('#site-seo/seo.config.json');

const CONTENT = repoPaths.abs('site', 'content', 'compare');
const LANGUAGES = ['en', 'fr'];
const SEPARATOR = '-vs-';
/** Names spelled with a digit. */
const NAMES_WITH_DIGITS = /\b(?:Optim7|Windows 11|NF Z71-300)\b/g;
const SLOT = /\{@?[\w.-]+\}/g;
/** « vous » and « tu » in every form, and a verb of the second person plural. */
const ADDRESSED = /(?<![\p{L}])(?:vous|votre|vos|vôtres?|tu|toi|tes|\p{L}+ez)(?![\p{L}])/giu;
const NOT_VERBS = new Set(['assez', 'chez', 'nez']);
const DAY = /^\d{4}-\d{2}-\d{2}$/;
/** The most words of a sentence: the accessibility scan of the built site refuses 30. */
const SENTENCE_WORDS_MAX = 29;
/** Shorter than this, two pages may word it alike. */
const SENTENCE_MIN = 45;

const readJson = (...parts) => JSON.parse(fs.readFileSync(path.join(...parts), 'utf8'));

/** Every text of a word file with its key. */
function textsOf(value, key = '') {
	if (typeof value === 'string') return [[key, value]];
	return Object.entries(value).flatMap(([name, child]) => textsOf(child, `${key}.${name}`));
}

/** The words of French that speak to the reader. */
const addressed = (text) =>
	(text.match(ADDRESSED) ?? []).filter((word) => !NOT_VERBS.has(word.toLowerCase()));

/** The digits a text holds outside its slots and the listed names. */
const typedDigits = (text) =>
	text.replace(SLOT, '').replace(NAMES_WITH_DIGITS, '').match(/\d+/g) ?? [];

function checkDetectors() {
	assert.deepEqual(typedDigits('{fr.sfb.optimot} sur Optim7'), []);
	assert.deepEqual(typedDigits('1,71 % des paires'), ['1', '71']);
	assert.deepEqual(addressed('Choisissez votre clavier chez Optimot'), ['Choisissez', 'votre']);
	assert.deepEqual(addressed('Assez de tests, le nez au vent'), []);
}

/** One pair: its words in every language. */
function checkWords(address, pages) {
	const { title_min, title_max, description_min, description_max } = seoConfig.gate;
	const shapes = LANGUAGES.map((language) =>
		textsOf(pages[language])
			.map(([key]) => key)
			.join('\n')
	);
	assert.equal(shapes[1], shapes[0], `${address}: every language has the same texts`);
	for (const language of LANGUAGES) {
		const { title, description } = pages[language];
		const where = `${address}, ${language}`;
		assert.ok(title.length >= title_min && title.length <= title_max, `${where}: title length`);
		assert.ok(
			description.length >= description_min && description.length <= description_max,
			`${where}: description length`
		);
		for (const [key, text] of textsOf(pages[language]))
			assert.deepEqual(typedDigits(text), [], `${where}${key}: a figure is a slot, never typed`);
		for (const [key, text] of textsOf(pages[language]))
			for (const sentence of text.split(/(?<=[.!?])\s+/))
				assert.ok(
					sentence.split(/\s+/).length <= SENTENCE_WORDS_MAX,
					`${where}${key}: a sentence is too long: ${sentence}`
				);
	}
	for (const [key, text] of textsOf(pages.fr))
		assert.deepEqual(addressed(text), [], `${address}, fr${key}: the French addresses nobody`);
}

/** The claims of a pair, and that a false one is refused. */
function checkClaims(figures, metrics, pair, layouts) {
	const both = pair.layouts.map((slug) => ({ slug, ...layouts[slug] }));
	figures.checkClaims(metrics, pair.claims, both);
	figures.checkHalves(metrics, pair.half ?? {}, both);
	const averages = pair.averages ?? {};
	figures.checkAverages(metrics, averages);
	for (const [language, order] of Object.entries(averages))
		assert.throws(
			() => figures.checkAverages(metrics, { [language]: [...order].reverse() }),
			/does not beat/
		);
	const level = pair.level_averages ?? [];
	figures.checkLevelAverages(metrics, level, both);
	for (const language of Object.keys(averages))
		if (averages[language].every((id) => both.some(({ metrics: layout }) => layout === id)))
			assert.throws(() => figures.checkLevelAverages(metrics, [language], both), /is ahead/);
	for (const [id, { ahead, average, measure }] of Object.entries(pair.facts))
		assert.ok(
			average || measure ? ahead === undefined : [...pair.layouts, undefined].includes(ahead),
			`${id}: a measure says who is ahead, words say one of the two`
		);
	const [claim, ahead] = Object.entries(pair.claims).find(([, slug]) => slug !== figures.LEVEL);
	const other = pair.layouts.find((slug) => slug !== ahead);
	assert.throws(
		() => figures.checkClaims(metrics, { [claim]: other }, both),
		/the words say/,
		'a false claim stops the build'
	);
	assert.throws(() => figures.checkHalves(metrics, { [claim]: other }, both), /more than half/);
	assert.throws(() => figures.checkClaims(metrics, { 'fr.nothing': ahead }, both), /no measure/);
	assert.throws(() => figures.measured(metrics, 'fr', 'sfb', 'nothing'), /not measured/);
	for (const language of LANGUAGES) {
		const { texts, ...wins } = figures.winsIn(metrics, language, both);
		const counted = Object.values(wins).reduce((sum, count) => sum + count, 0);
		assert.equal(counted, texts, `${language}: each text has one verdict`);
	}
}

/** A near tie is nobody's win: 22.13 against 22.12 % once read as one, in bold. */
function checkNearTies(figures) {
	const layout = (id, value) => ({ layout: id, mark: value, metrics: { load: value } });
	const data = (first, second) => ({
		metrics: [{ id: 'load', better: 'lower', digits: 2, unit: '%' }],
		corpora: [{ id: 'fr_wikipedia_1m', results: [layout('a', first), layout('b', second)] }]
	});
	const pair = [
		{ slug: 'a', metrics: 'a' },
		{ slug: 'b', metrics: 'b' }
	];
	const ahead = (first, second, measure) =>
		figures.aheadOn(data(first, second), 'fr', measure, pair);
	assert.equal(ahead(22.13, 22.12, 'load'), figures.LEVEL, 'a gap nobody feels');
	assert.equal(ahead(1.71, 1.25, 'load'), 'b', 'a real gap, lower is better');
	assert.equal(ahead(193.5, 193.4, 'mark'), figures.LEVEL, 'two scores alike');
	assert.equal(ahead(195.4, 192.6, 'mark'), 'a', 'two scores apart');
}

/** « A quarter fewer » is computed, and refused when it is not fewer. */
function checkFewer(figures) {
	const results = [
		{ layout: 'a', metrics: { sfb: 1.5 } },
		{ layout: 'b', metrics: { sfb: 2 } }
	];
	const data = { metrics: [{ id: 'sfb' }], corpora: [{ id: 'text', results }] };
	assert.equal(figures.percentFewer(data, 'text', 'sfb', 'a', 'b'), 25);
	assert.throws(() => figures.percentFewer(data, 'text', 'sfb', 'b', 'a'), /not lower/);
}

/** No sentence on two pages of a language. */
function checkOwnWords(pages) {
	for (const language of LANGUAGES) {
		const seen = new Map();
		for (const [address, words] of pages)
			for (const [, text] of textsOf(words[language]))
				for (const sentence of text.split(/(?<=[.!?])\s+/)) {
					if (sentence.length < SENTENCE_MIN) continue;
					const plain = sentence.replace(SLOT, '…');
					const first = seen.get(plain) ?? address;
					assert.equal(first, address, `${language}: « ${sentence} » is on two pages`);
					seen.set(plain, address);
				}
	}
}

async function main() {
	checkDetectors();
	const figures = await import(
		pathToFileURL(path.join(repoPaths.abs('site.lib'), 'compare', 'figures.js')).href
	);
	checkNearTies(figures);
	checkFewer(figures);
	const { layouts, pairs } = readJson(CONTENT, 'pairs.json');
	const metrics = readJson(repoPaths.abs('site'), 'content/data/_generated/layout_metrics.json');
	assert.ok(pairs.length > 0, 'the site compares at least one pair');
	const addresses = pairs.map((pair) => pair.layouts.join(SEPARATOR));
	const unordered = pairs.map((pair) => [...pair.layouts].sort().join(SEPARATOR));
	assert.equal(new Set(unordered).size, pairs.length, 'a pair has one address, in one order');
	const folders = fs
		.readdirSync(CONTENT, { withFileTypes: true })
		.filter((entry) => entry.isDirectory())
		.map(({ name }) => name);
	assert.deepEqual(folders.sort(), [...addresses].sort(), 'each folder of words is a pair');

	const pages = new Map();
	for (const [i, pair] of pairs.entries()) {
		const address = addresses[i];
		for (const slug of pair.layouts) assert.ok(layouts[slug], `${address}: ${slug} is declared`);
		const words = Object.fromEntries(
			LANGUAGES.map((language) => [language, readJson(CONTENT, address, `${language}.json`)])
		);
		pages.set(address, words);
		checkWords(address, words);
		checkClaims(figures, metrics, pair, layouts);
		assert.match(pair.reviewed, DAY, `${address}: the day its words were reviewed`);
		assert.ok(pair.sources.length > 0, `${address}: it names its sources`);
		for (const { url, title, read } of pair.sources) {
			assert.match(url, /^https:/, `${address}: ${title} has an address`);
			assert.match(read, DAY, `${address}: ${title} has the day it was read`);
		}
	}
	checkOwnWords(pages);
	console.log('test-site-compared-pairs: OK');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
