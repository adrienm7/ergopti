// tools/test/outside_lots/pages/dictionary_entry.test.cjs

/**
 * ==============================================================================
 * MODULE: Dictionary Entry Test
 * DESCRIPTION:
 * What the entry of the dictionary package answers from a small word list: the
 * words, their frequency and accents, what completes one and what follows it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { withFiles } = require('../support/package_files.cjs');

const OWNED = '{dictionary.package}/';

const WORDS = `frequent and rare
@frequent
70\tÉté a
55\tœuvre ete x
40\têtre noël
@lexicon
e\tÉté ete œuvre être
n\tnoël noel aß æther

`;

const CONTEXT = `@words
1:ete a
2:x être noël
@pairs
^\t9:0 1;8:2
a\t5:3
@triples
^ a\t7:4 0
`;

const language = (code, more = {}) => ({
	language: code,
	title: `Title ${code}`,
	output: { words: 9 },
	spdx: 'MIT',
	attribution: `by ${code}`,
	path: `${OWNED}words_${code}.txt`,
	...more
});

const context = (code) => ({
	language: code,
	attribution: `context ${code}`,
	context: { path: `${OWNED}context.txt` },
	never_suggested: `${OWNED}refused.txt`
});

const DICTIONARY = {
	'catalog/common/dictionaries/sources.json': { dictionaries: [language('fr')] },
	'catalog/languages/words_sources.json': { dictionaries: [language('en')] },
	'catalog/languages/context_sources.json': { languages: [context('en'), context('fr')] },
	'words_fr.txt': WORDS,
	'context.txt': CONTEXT,
	'refused.txt': '# x\nx\n\nnoël\n'
};

const dictionary = (files, act) =>
	withFiles('features/dictionary', 'node/index.js', { ...DICTIONARY, ...files }, act);

test('a dictionary knows its words, their frequency and their accents', () =>
	dictionary({}, ({ openDictionary }, reads) => {
		const fr = openDictionary('fr');
		assert.deepEqual(fr.info, {
			code: 'fr',
			title: 'Title fr',
			words: 9,
			license: 'MIT',
			credit: 'by fr',
			contextCredit: 'context fr'
		});
		assert.ok(!reads.includes('words_fr.txt'), 'the words are read when they are asked for');
		assert.deepEqual([fr.has('ETE'), fr.has('Noël'), fr.has('absent')], [true, true, false]);
		assert.deepEqual([fr.frequency('X'), fr.frequency('a'), fr.frequency('noel')], [5.5, 7, 0]);
		assert.deepEqual(fr.accents('NOEL'), ['noël', 'noel']);
		assert.deepEqual(fr.accents('oeuvre'), ['œuvre']);
		assert.deepEqual([fr.accents('ass'), fr.accents('aether')], [['aß'], ['æther']]);
		assert.deepEqual(fr.accents('none'), []);
		assert.equal(reads.filter((name) => name === 'words_fr.txt').length, 1);
	}));

test('a word is completed by the most frequent ones that may be offered', () =>
	dictionary(
		{ 'words_fr.txt': WORDS.replace('œuvre ete x', 'œuvre ete x etage éteindre etat') },
		({ openDictionary }) => {
			const fr = openDictionary('fr');
			assert.deepEqual(fr.complete('ét'), ['Été', 'ete', 'etage', 'éteindre', 'etat']);
			assert.deepEqual(fr.complete('ét', 2), ['Été', 'ete']);
			assert.deepEqual(fr.complete('ét', 0), []);
			assert.deepEqual([fr.complete('x'), fr.complete('NO')], [[], []]);
			assert.deepEqual(fr.complete('', 100).length, 8);
			assert.equal(fr.complete('').length, 5);
		}
	));

test('the most frequent accents come first, and a comment refuses no word', () =>
	dictionary(
		{
			'words_fr.txt': WORDS.replace('noël noel', 'noel noël').replace('ete x', 'ete x #tag'),
			'refused.txt': '#tag\nx\n'
		},
		({ openDictionary }) => {
			const fr = openDictionary('fr');
			assert.deepEqual(fr.accents('noel'), ['noël', 'noel']);
			assert.deepEqual([fr.complete('#t'), fr.complete('x')], [['#tag'], []]);
		}
	));

test('the next word follows the two before, else the last, else the start', () =>
	dictionary({}, ({ openDictionary }) => {
		const fr = openDictionary('fr');
		assert.deepEqual(fr.next([]), ['ete', 'a']);
		assert.deepEqual(fr.next(['a']), ['ete', 'être']);
		assert.deepEqual(fr.next(['z', 'a']), ['être']);
		assert.deepEqual(fr.next(['a'], 1), ['ete']);
		assert.deepEqual(fr.next(['none']), []);
	}));

test('a word typed with a straight apostrophe is followed as the curly one', () =>
	dictionary({ 'context.txt': CONTEXT.replace('^ a\t', '^ l’a\t') }, ({ openDictionary }) => {
		const fr = openDictionary('fr');
		assert.deepEqual([fr.next(["L'a"]), fr.next(['l’a'])], [['ete'], ['ete']]);
	}));

test('the languages are the installed ones, and each has its context', () => {
	dictionary({}, ({ listLanguages, openDictionary }) => {
		assert.deepEqual(
			listLanguages().map(({ code }) => code),
			['fr', 'en']
		);
		assert.throws(() => openDictionary('xx'), {
			message: '@ergopti/dictionary: unknown language « xx »'
		});
	});
	const refuses = (files, message) =>
		dictionary(files, ({ listLanguages }) => assert.throws(() => listLanguages(), { message }));
	refuses(
		{ 'catalog/languages/context_sources.json': { languages: [context('fr')] } },
		'@ergopti/dictionary: no context for en'
	);
	refuses(
		{
			'catalog/languages/words_sources.json': {
				dictionaries: [language('en', { path: 'elsewhere/words.txt' })]
			}
		},
		'@ergopti/dictionary: elsewhere/words.txt is elsewhere'
	);
	const alone = { ...DICTIONARY };
	delete alone['catalog/languages/words_sources.json'];
	withFiles('features/dictionary', 'node/index.js', alone, ({ listLanguages }) =>
		assert.equal(listLanguages().length, 1)
	);
});
