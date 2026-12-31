// tools/test/lib/learn-translation-check.cjs

/**
 * ==============================================================================
 * MODULE: Learn Translation Checker
 * DESCRIPTION:
 * Holds a translated page of the Learn section to its English one: the same
 * facts, links, figures and quotations, in the typography of its language, and
 * written after the last change of the English words. test-site-learn-content.cjs
 * runs it; it reads no file, so the gate can feed it broken fixtures.
 *
 * FEATURES & RATIONALE:
 * 1. A translation holds its words only (WORD_KEYS). Its sources, dates and
 *    relations are read from the English page, so none can differ.
 * 2. `translates` is the print of the English words it was written from: change
 *    them, and the translation is refused until someone reads it again.
 * 3. A quotation is translated with its original after it, « … »{en: …}, which
 *    is in the English page word for word; none is left out. {fr: …} says that
 *    the French given is no translation: the original of a sentence the English
 *    page translates, or words of our own that it sets in quotation marks.
 * 4. A page that says `translates: none` was written for its readers: it has its
 *    own figures and sources, and only its French is checked here.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { figuresOf } = require('../../lib/text/figures.cjs');
const { addressedWords } = require('../../lib/text/french-voice.cjs');
const { MAX_WORDS, longSentences } = require('../../lib/text/sentences.cjs');

/** The front-matter keys a translation writes; it takes the others from the English page. */
const WORD_KEYS = Object.freeze([
	'type',
	'slug',
	'locale',
	'translates',
	'title',
	'term',
	'layout',
	'aliases',
	'summary',
	'description',
	'keywords'
]);

/** The words of a page a reader sees, which a translation follows. */
const READ_KEYS = Object.freeze(['title', 'term', 'summary', 'description']);

/** What `translates` says of a page written for its language rather than from the English one. */
const WRITTEN_ALONE = 'none';

const PRINT_LENGTH = 12;

/** A date written for machines: French writes the month in letters. */
const ISO_DATE = /\b(\d{4})-\d{2}-0?(\d{1,2})\b/g;
/** What is written for machines: code, addresses, generated values, demos, tags. */
const FENCE = /^```[\s\S]*?^```$/gm;
const NOT_PROSE = [
	[FENCE, ''],
	[/^::(?:demo|figure|file).*$/gm, ''],
	[/(?<=\])\([^)]*\)/g, ''],
	// Code and values stand in a sentence like a word, before its punctuation.
	[/`[^`\n]*(?:\n[^`\n]+)?`/g, 'x'],
	[/\{\{data:[^}]*\}\}/g, 'x'],
	[/https?:\/\/[^\s)]+/g, 'x'],
	[ISO_DATE, '$1 $2']
];
/** The original of a quotation, written after its translation. */
const ORIGINAL = /\{(en|fr):\s+([\s\S]+?)\}/g;
/** A quotation of the English page long enough to be one, and not a word named. */
const QUOTED = /"([^"|]+)"/g;
const QUOTED_WORDS = 4;
/** The mark the page shows in the place of an original. */
const MARK = ' (traduit de l’anglais, 1)';
const FOREIGN = /<(span|q|em|strong) lang="([a-z]{2})">([\s\S]*?)<\/\1>/g;

/** What French typography refuses, and how to say it. */
const FRENCH_FAULTS = Object.freeze([
	[/\p{L}'\p{L}/u, 'a straight apostrophe (write ’)'],
	[/"/, 'a straight quotation mark (write « »)'],
	[/\.\.\./, 'three dots (write …)'],
	[/[\p{L}\d)\]»*_][;!?»](?=[\s.,)]|$)/u, 'a double sign without its space'],
	[/[\p{L}\d)\]»*_]:(?=\s|$)/u, 'a colon without its space'],
	[/«(?=\S)/u, 'an opening guillemet without its space'],
	[/\d%/, 'a percent sign without its space'],
	[/\S - /, 'a hyphen for a dash']
]);

/**
 * The print of the words a translation is written from.
 * @param {{data: object, body: string}} page The English page.
 * @returns {string} A short digest, the same as long as no word changes.
 */
function printOf({ data, body }) {
	const words = JSON.stringify([...READ_KEYS.map((key) => data[key]), body.trim()]);
	return createHash('sha256').update(words).digest('hex').slice(0, PRINT_LENGTH);
}

/** The text of a page's words, one part per line. */
const wordsOf = ({ data, body }) => [...READ_KEYS.map((key) => data[key]), body].join('\n\n');

/** A body without what is written for machines, nor the originals of its quotations. */
const proseOf = (text) =>
	NOT_PROSE.reduce(
		(rest, [pattern, stand]) => rest.replace(pattern, stand),
		text.replace(ORIGINAL, '')
	);

/** Every match of a pattern, sorted, so two pages compare whatever their order. */
const sorted = (text, pattern) => (text.match(pattern) ?? []).sort();

/** What both pages must hold alike. */
const SHARED = Object.freeze({
	links: ({ body }) => sorted(body, /\]\([^)\s]+/g).map((link) => link.slice(2)),
	'generated values': ({ body }) => sorted(body, /\{\{data:[^}]*\}\}/g),
	'demos, figures and files': ({ body }) => body.match(/^::(?:demo|figure|file).*$/gm) ?? [],
	'code blocks': ({ body }) => body.match(FENCE) ?? [],
	headings: ({ body }) => body.replace(FENCE, '').match(/^#{2,}(?= )/gm) ?? [],
	'table rows': ({ body }) => (body.match(/^\|/gm) ?? []).length
});

/** The first thing one list has and the other has not. */
function firstDifference(english, translated) {
	const [mine, theirs] = [[translated].flat(), [english].flat()];
	const lost = theirs.find((item) => count(theirs, item) > count(mine, item));
	const added = mine.find((item) => count(mine, item) > count(theirs, item));
	return lost === undefined ? `« ${added} » is not in the English page` : `« ${lost} » is lost`;
}

/** How many times a list holds an item. */
const count = (list, item) => list.filter((other) => other === item).length;

/** The problems of what the two pages must share. */
function sharedProblems(english, translated) {
	return Object.entries(SHARED).flatMap(([name, read]) => {
		const [mine, theirs] = [read(translated), read(english)];
		return JSON.stringify(mine) === JSON.stringify(theirs)
			? []
			: [`${name} differ from the English page: ${firstDifference(theirs, mine)}`];
	});
}

/** The numbers one page says and the other does not. */
function figureProblems(english, translated) {
	const [mine, theirs] = [
		figuresOf(proseOf(wordsOf(translated)), 'fr'),
		figuresOf(proseOf(wordsOf(english)))
	];
	const lost = theirs.filter((figure) => !mine.includes(figure));
	const added = mine.filter((figure) => !theirs.includes(figure));
	return [
		...(lost.length ? [`figures lost: ${lost.join(', ')}`] : []),
		...(added.length ? [`figures the English page does not say: ${added.join(', ')}`] : [])
	];
}

/** A passage as a quotation is compared: without marks, line breaks or case. */
function plain(text) {
	return text
		.replace(/\]\([^)]*\)/g, '')
		.replace(/[[\]*_`>]/g, '')
		.replace(/[‘’]/g, "'")
		.replace(/[“”]/g, '"')
		.replace(/\s+/g, ' ')
		.trim()
		.toLowerCase();
}

/** The originals the English page does not hold, and the quotations the translation leaves out. */
function quotationProblems(english, translated) {
	const source = plain(wordsOf(english));
	const passages = [...translated.body.matchAll(ORIGINAL)].map(([, , passage]) => passage);
	const originals = passages.map(plain);
	const foreign = [...translated.body.matchAll(FOREIGN)]
		.filter(([, , language]) => language === 'en')
		.map(([, , , passage]) => plain(passage));
	const quoted = [...plain(proseOf(english.body)).matchAll(QUOTED)]
		.map(([, passage]) => passage)
		.filter((passage) => passage.split(' ').length >= QUOTED_WORDS);
	const given = passages.map((passage) => plain(proseOf(passage))).join(' ');
	return [
		...[...originals, ...foreign]
			.filter((passage) => !source.includes(passage))
			.map((passage) => `« ${passage} » is not in the English page`),
		...quoted
			.filter((passage) => !given.includes(passage) && !plain(translated.body).includes(passage))
			.map((passage) => `the quotation « ${passage} » has no translation with its {en: …}`)
	];
}

/** The faults of typography of a French page, each with the words around it. */
function frenchProblems(page) {
	const prose = proseOf(wordsOf(page))
		.replace(FOREIGN, 'x')
		.replace(/<[^>]*>/g, '');
	const addressed = addressedWords(prose).map((word) => `« ${word} » addresses the reader`);
	const faults = FRENCH_FAULTS.flatMap(([pattern, name]) => {
		const found = pattern.exec(prose);
		const around = found && prose.slice(Math.max(0, found.index - 20), found.index + 20);
		return found ? [`${name}: « ${around.replace(/\s+/g, ' ').trim()} »`] : [];
	});
	// The page shows a mark after a translated quotation, words that the sentence carries.
	const shown = proseOf(
		wordsOf(page).replace(ORIGINAL, (_, language) => (language === 'en' ? MARK : ''))
	);
	const long = longSentences(shown).map(
		({ words, start }) => `a sentence of ${words} words, over ${MAX_WORDS}: « ${start}… »`
	);
	return [...faults, ...addressed, ...long];
}

/** The keys a translation writes and should not, and the words it leaves in English. */
function keyProblems(english, data) {
	return [
		...Object.keys(data)
			.filter((key) => !WORD_KEYS.includes(key))
			.map((key) => `${key} belongs to the English page, which gives it to every language`),
		...READ_KEYS.filter((key) => english[key] && !data[key]).map(
			(key) => `${key} is not translated`
		)
	];
}

/**
 * Checks a translation against its English page.
 * @param {{data: object, body: string}} english The English page.
 * @param {{data: object, body: string}} translated The translation.
 * @returns {string[]} The problems found, empty when it is faithful and current.
 */
function checkTranslation(english, translated) {
	const print = printOf(english);
	const current = String(translated.data.translates) === print;
	return [
		...keyProblems(english.data, translated.data),
		...(current
			? []
			: [`the English page has changed; read it again, then write translates: '${print}'`]),
		...sharedProblems(english, translated),
		...figureProblems(english, translated),
		...quotationProblems(english, translated),
		...(translated.data.locale === 'fr' ? frenchProblems(translated) : [])
	];
}

/**
 * The problems of any French text of the site against its English, whatever holds them.
 * @param {string} english The English Markdown.
 * @param {string} french The French Markdown.
 * @returns {string[]} What differs of links, code, headings and figures, then the faults of
 *   typography and of voice.
 */
function checkFrenchMarkdown(english, french) {
	const [source, translated] = [english, french].map((body) => ({ data: {}, body }));
	return [
		...sharedProblems(source, translated),
		...figureProblems(source, translated),
		...frenchProblems(translated)
	];
}

/**
 * Checks the voice and the typography of a page written in French on its own.
 * @param {{data: object, body: string}} page The page.
 * @returns {string[]} The problems found.
 */
const checkFrenchPage = (page) => (page.data.locale === 'fr' ? frenchProblems(page) : []);

module.exports = Object.freeze({
	WRITTEN_ALONE,
	checkFrenchMarkdown,
	checkFrenchPage,
	checkTranslation,
	printOf
});
