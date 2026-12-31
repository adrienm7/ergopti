// tools/test/ci_readers/learn_translation.test.cjs

/**
 * ==============================================================================
 * MODULE: Learn Translation Checker Tests
 * DESCRIPTION:
 * A faithful translation is accepted, and each thing it loses, adds or writes against the
 * typography of French gives its own problem and no other.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {
	WRITTEN_ALONE,
	checkFrenchMarkdown,
	checkFrenchPage,
	checkTranslation,
	printOf
} = require('../lib/learn-translation-check.cjs');

const ENGLISH = { title: 'Roll', term: 'Roll', summary: 'Two keys.', description: 'A gesture.' };
const FRENCH = {
	title: 'Roulement',
	term: 'Roulement',
	summary: 'Deux touches.',
	description: 'Un geste.'
};

/** The problems of a translated body, or of changed words, against an English one. */
function problems(english, translated, { from = {}, to = {} } = {}) {
	const source = { data: { ...ENGLISH, ...from }, body: english };
	const data = { locale: 'fr', translates: printOf(source), ...FRENCH, ...to };
	return checkTranslation(source, { data, body: translated });
}
const accepts = (english, translated) => assert.deepEqual(problems(english, translated), []);
const refuses = (english, translated, ...expected) =>
	assert.deepEqual(problems(english, translated), expected);
/** The problems of a French text whose English says the same figures and links. */
const french = (text) => checkFrenchPage({ data: { locale: 'fr' }, body: text });
const mots = (count) => `${'mot '.repeat(count - 1)}mot`;

test('the print follows the words of the English page, and nothing else of it', () => {
	const print = (changes, body = 'Words.') => printOf({ data: { ...ENGLISH, ...changes }, body });
	assert.equal(print({}), 'c6f71465f04f');
	assert.equal(print({ last_reviewed: '2026-01-02' }, '\nWords.\n\n'), print({}));
	const changed = Object.keys(ENGLISH).map((key) => print({ [key]: 'Other' }));
	assert.equal(new Set([...changed, print({}, 'Other.'), print({})]).size, 6);
	assert.equal(printOf({ data: { term: null }, body: '' }), printOf({ data: {}, body: '' }));
});

test('a translation of other words than the current ones is refused', () => {
	const now = printOf({ data: ENGLISH, body: 'A.' });
	for (const translates of [undefined, 'none', now.slice(1)])
		assert.deepEqual(problems('A.', 'Un.', { to: { translates } }), [
			`the English page has changed; read it again, then write translates: '${now}'`
		]);
	assert.equal(WRITTEN_ALONE, 'none');
});

test('a translation writes its words only', () => {
	const own = { type: 'term', slug: 'roll', layout: 'x', aliases: [], keywords: [] };
	assert.deepEqual(problems('A.', 'Un.', { to: own }), []);
	assert.deepEqual(problems('A.', 'Un.', { to: { sources: [], pages: [] } }), [
		'sources belongs to the English page, which gives it to every language',
		'pages belongs to the English page, which gives it to every language'
	]);
	const { term: _, ...withoutTerm } = FRENCH;
	const source = { data: { ...ENGLISH, term: undefined }, body: 'A.' };
	const data = { locale: 'fr', translates: printOf(source), ...withoutTerm };
	assert.deepEqual(checkTranslation(source, { data, body: 'Un.' }), [], 'neither page has a term');
});

test('the links are the same, in any order', () => {
	accepts('[a](term:roll) [b](page:lab)', '[b](page:lab) [a](term:roll)');
	const differ = (what) => `links differ from the English page: ${what}`;
	refuses('[a](term:roll)', 'a', differ('« term:roll » is lost'));
	refuses('[a](term:roll) [a](term:roll)', '[a](term:roll)', differ('« term:roll » is lost'));
	refuses('a', '[a](term:roll)', differ('« term:roll » is not in the English page'));
	refuses(
		'[a](term:roll)',
		'[a](term:roll) [a](term:roll)',
		differ('« term:roll » is not in the English page')
	);
});

test('the difference named is the link that differs, not one both pages hold', () => {
	const differ = 'links differ from the English page: ';
	refuses('[a](a) [b](b)', '[a](a)', `${differ}« b » is lost`);
	refuses('[a](a)', '[a](a) [b](b)', `${differ}« b » is not in the English page`);
});

test('the values, the demos, the code, the headings and the tables are the same', () => {
	const differ = (name, what) => `${name} differ from the English page: ${what}`;
	refuses(
		'{{data:a}} {{data:b}}',
		'{{data:b}}',
		differ('generated values', '« {{data:a}} » is lost')
	);
	accepts('{{data:a}} {{data:b}}', '{{data:b}} {{data:a}}');
	const demo = '::demo{name="a"}';
	const figure = '::figure{name="b"}';
	accepts(`${demo}\n${figure}`, `${demo}\n${figure}`);
	refuses(`${demo}\n${figure}`, demo, differ('demos, figures and files', `« ${figure} » is lost`));
	refuses(
		figure,
		`${demo}\n${figure}`,
		differ('demos, figures and files', `« ${demo} » is not in the English page`)
	);
	const code = '```\na\n## b\n```';
	accepts(code, code);
	refuses(code, '```\na\n```', differ('code blocks', `« ${code} » is lost`));
	accepts('## A\n### B', '## A\n### B');
	refuses('## A\n### B', '## A\n#### B', differ('headings', '« ### » is lost'));
	refuses('## A', 'A', differ('headings', '« ## » is lost'));
	refuses('A', '## A', differ('headings', '« ## » is not in the English page'));
	refuses('| a |\n| b |\n| c |', '| a |\n| b |', differ('table rows', '« 3 » is lost'));
	refuses('a', '| a |', differ('table rows', '« 0 » is lost'));
});

test('the figures are the same, written as each language writes them', () => {
	accepts('1,500 keys, 2.5 on 2026-03-05', '1 500 touches, 2,5 le 5 mars 2026');
	refuses(
		'1 of 2 or 3',
		'1 sur 4 ou 5',
		'figures lost: 2, 3',
		'figures the English page does not say: 4, 5'
	);
	refuses('a 1', 'un', 'figures lost: 1');
	refuses('a', 'un 1', 'figures the English page does not say: 1');
	assert.deepEqual(
		problems('a', 'un', { from: { title: '5', term: '6' }, to: { title: '6', term: '5' } }),
		[]
	);
	assert.deepEqual(problems('a', 'un', { from: { title: '5' } }), ['figures lost: 5']);
});

test('the figures of what is written for machines are not read', () => {
	for (const [english, translated] of [
		['A `1` b', 'Un `2` b'],
		['A `1\n1` b', 'Un `2\n2` b'],
		['Read https://a.org/1 now', 'Lire https://a.org/2 ici']
	])
		accepts(english, translated);
	refuses(
		'```\n1\n```',
		'```\n2\n```',
		'code blocks differ from the English page: « ```\n1\n``` » is lost'
	);
	refuses(
		'{{data:a1}}',
		'{{data:a2}}',
		'generated values differ from the English page: « {{data:a1}} » is lost'
	);
	refuses(
		'::demo{name="1"}',
		'::demo{name="2"}',
		'demos, figures and files differ from the English page: « ::demo{name="1"} » is lost'
	);
	refuses(
		'[a](term:a1)',
		'[a](term:a2)',
		'links differ from the English page: « term:a1 » is lost'
	);
});

test('a quotation is followed by its original, which the English page holds', () => {
	const said = 'It says "a fast roll of keys".';
	accepts(said, 'Il dit « un roulement rapide »{en: a fast roll of keys}.');
	accepts(
		said,
		'Il dit « un roulement rapide »{en: A Fast\n*roll* of [keys](term:keys)}.'.replace(
			'(term:keys)',
			''
		)
	);
	accepts(said, 'Il dit « a fast roll of keys ».');
	refuses(
		said,
		'Il dit.',
		'the quotation « a fast roll of keys » has no translation with its {en: …}'
	);
	refuses(
		said,
		'Il dit « un »{en: a quick roll} et « a fast roll of keys ».',
		'« a quick roll » is not in the English page'
	);
	accepts('It says "a fast roll".', 'Il dit.');
	refuses(
		'It says "a fast long roll".',
		'Il dit.',
		'the quotation « a fast long roll » has no translation with its {en: …}'
	);
	accepts(
		'It says "a fast [roll](page:lab) of keys".',
		'Il dit « un [roulement](page:lab) »{en: a fast roll of keys}.'
	);
	accepts('It says “press `Esc` then go”.', 'Il dit « appuyer »{en: press `Esc` then go}.');
	accepts(
		'It says "one two three four".',
		'Il dit « un »{en: one two} et « deux »{en: three four}.'
	);
	accepts(
		'It’s “a”. `"one two three four"`',
		'C’est « un »{en: it\'s "a"}. `"one two three four"`'
	);
	assert.deepEqual(problems('A.', 'Un « x »{en: Two keys}.'), [], 'the summary is of the page');
});

test('words kept in English are those of the page, other languages are free', () => {
	accepts('A fast roll.', 'Un <em lang="en">fast</em>.');
	refuses('A roll.', 'Un <q lang="en">fast</q>.', '« fast » is not in the English page');
	accepts('A roll.', 'Un <span lang="de">schnell</span>.');
});

test('each fault of the typography of French is named with what is around it', () => {
	for (const [text, name] of [
		["l'autre", 'a straight apostrophe (write ’)'],
		['un "mot"', 'a straight quotation mark (write « »)'],
		['un...', 'three dots (write …)'],
		['un; deux', 'a double sign without its space'],
		['un: deux', 'a colon without its space'],
		['«un »', 'an opening guillemet without its space'],
		['5%', 'a percent sign without its space'],
		['un - deux', 'a hyphen for a dash']
	])
		assert.deepEqual(french(text), [`${name}: « ${text} »`], text);
	const titled = { data: { locale: 'fr', title: "l'un" }, body: 'Mot.' };
	assert.deepEqual(checkFrenchPage(titled), ["a straight apostrophe (write ’): « l'un Mot. »"]);
	assert.deepEqual(french('L’un : « deux » ; trois ! Quatre ? 5 %… – six.'), []);
	const long = `${'a'.repeat(25)};\n ${'b'.repeat(25)}`;
	assert.deepEqual(french(`x ${long}`), [
		`a double sign without its space: « ${'a'.repeat(21)}; ${'b'.repeat(16)} »`
	]);
});

test('what is written for machines has no typography, and holds its place in the sentence', () => {
	const fault = 'a double sign without its space';
	const named = (text) => french(text).map((problem) => problem.split(':')[0]);
	assert.deepEqual(named('Le code `a...` ici, {{data:a"b}} et https://a.org/a... là.'), []);
	for (const text of [
		'`a`; b',
		'{{data:a}}; b',
		'https://a.org ; https://b.org).',
		'<em lang="en">a</em>; b'
	])
		assert.deepEqual(named(text), text.startsWith('https') ? [] : [fault], text);
	assert.deepEqual(named('https://a.org/x\n; b'), []);
	assert.deepEqual(named('```\na: "b"...\n```\n::demo{name="a"}\n[a](term:a"b)'), []);
	assert.deepEqual(named('<b class="a">mot</b>'), []);
	assert.deepEqual(french('<b>votre</b> mot'), ['« votre » addresses the reader']);
	assert.deepEqual(french('« un » votre{en: "your"}'), ['« votre » addresses the reader']);
});

test('a sentence of thirty words is too long, the mark of a translated quotation counted', () => {
	const long = (words, start) => [`a sentence of ${words} words, over 29: « ${start}… »`];
	const start = mots(30).slice(0, 60);
	assert.deepEqual(french(mots(29)), []);
	assert.deepEqual(french(mots(30)), long(30, start));
	assert.deepEqual(french(`${mots(29)} https://a.org/b`), long(30, start), 'an address is a word');
	assert.deepEqual(french(`${mots(25)}{en: a}`), []);
	assert.deepEqual(french(`${mots(26)}{en: a}`), long(30, start));
	assert.deepEqual(french(`${mots(29)} {fr: a}`), []);
	for (const machine of ['```\na b\n```', '::demo{name="a"}'])
		assert.deepEqual(french(`${mots(29)}\n${machine}`), [], machine);
	assert.deepEqual(french(`[${mots(20)}.](term:a) Mot ${mots(20)}`), []);
});

test('the faults come first, then the words that address the reader, then the long sentences', () => {
	const found = french(`Votre ${mots(29)}; b`);
	assert.deepEqual(
		found.map((problem) => problem.split(/[:»]/)[0].trim()),
		['a double sign without its space', '« Votre', 'a sentence of 31 words, over 29']
	);
});

test('only French is held to its typography', () => {
	const page = (locale) => ({ data: { locale }, body: "l'autre" });
	assert.equal(checkFrenchPage(page('fr')).length, 1);
	assert.deepEqual(checkFrenchPage(page('en')), []);
	assert.deepEqual(problems("l'autre", "l'autre", { to: { locale: 'de' } }), []);
	assert.equal(problems("l'autre", "l'autre").length, 1);
});

test('any French text is held to its English one', () => {
	assert.deepEqual(checkFrenchMarkdown('[a](b) 5', '[a](b) 5'), []);
	assert.deepEqual(checkFrenchMarkdown('[a](b) 5', "l'autre 6"), [
		'links differ from the English page: « b » is lost',
		'figures lost: 5',
		'figures the English page does not say: 6',
		"a straight apostrophe (write ’): « l'autre 6 »"
	]);
});
