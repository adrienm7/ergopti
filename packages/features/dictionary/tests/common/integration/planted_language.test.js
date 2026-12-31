// packages/features/dictionary/tests/common/integration/planted_language.test.js

/**
 * ==============================================================================
 * MODULE: Dictionary Entry On A Planted Language Tests
 * DESCRIPTION:
 * The entry over a language of a few words written here, so that every answer is
 * known whole: its order, its limit, what is refused, and what is read when.
 *
 * ROOT CAUSE ENCODED:
 * Over 165,000 words an answer in the wrong order, or one word short, looks
 * right: only a list small enough to know shows it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { listLanguages, openDictionary } = require('../../../src/node/index.js');

const PACKAGE = path.join(__dirname, '../../..');
const RECORDS = 'catalog/common/dictionaries/sources.json';
const PHONES = 'catalog/languages/words_sources.json';
const CONTEXTS = 'catalog/languages/context_sources.json';
const own = (file) => `{dictionary.package}/${file}`;

const record = (language, more = {}) => ({
	language,
	title: `Title ${language}`,
	spdx: 'CC0-1.0',
	attribution: `Words ${language}`,
	output: { words: 9 },
	path: own('words.txt'),
	...more
});
const context = (language) => ({
	language,
	attribution: `Context ${language}`,
	context: { path: own('context.txt') },
	never_suggested: own('never.txt')
});

const FILES = {
	[RECORDS]: { dictionaries: [record('xx')] },
	[PHONES]: { dictionaries: [record('yy')] },
	[CONTEXTS]: { languages: [context('xx'), context('yy')] },
	'words.txt': [
		'# A comment before any section.',
		'@format 1',
		'@frequent',
		'60\tcote œuf',
		'45\tcôté côte straße',
		'5\tcox æon',
		'@lexicon',
		'co\tcote côte côté cox coté',
		'ot\tœuf æon straße',
		'@end',
		''
	].join('\n'),
	'context.txt': [
		'@words',
		'75:zero one two',
		'70:three rude four five six seven eight nine ten eleven',
		'@pairs',
		'^\t80:1 2;70:0',
		'one\t80:3 4;60:2 3;50:a',
		'two\t80:5',
		'@triples',
		'^ one\t90:6',
		'one two\t90:7;80:5',
		'@end',
		''
	].join('\n'),
	'never.txt': '# Never offered.\nrude\ncox\n\n'
};

/** Puts the planted files in place of the package's, and counts their reads. */
function plant(t, changes = {}) {
	const files = { ...FILES, ...changes };
	const reads = [];
	const below = (file) => path.relative(PACKAGE, String(file)).split(path.sep).join('/');
	t.mock.method(fs, 'existsSync', (file) => files[below(file)] !== undefined);
	t.mock.method(fs, 'readFileSync', (file) => {
		const content = files[below(file)];
		assert.notEqual(content, undefined, `${file} is not of the package`);
		reads.push(below(file));
		return typeof content === 'string' ? content : JSON.stringify(content);
	});
	return reads;
}

test('each language comes with its own credits, those of the phones after', (t) => {
	plant(t);
	const info = (code) => ({
		code,
		title: `Title ${code}`,
		words: 9,
		license: 'CC0-1.0',
		credit: `Words ${code}`,
		contextCredit: `Context ${code}`
	});
	assert.deepEqual(listLanguages(), [info('xx'), info('yy')]);
	assert.deepEqual(openDictionary('yy').info, info('yy'));
});

test('a package without the lists of the phones offers the others', (t) => {
	plant(t, { [PHONES]: undefined });
	assert.deepEqual(
		listLanguages().map(({ code }) => code),
		['xx']
	);
});

test('a record that names no file of the package is refused', (t) => {
	plant(t, { [RECORDS]: { dictionaries: [record('xx', { path: 'elsewhere/words.txt' })] } });
	assert.throws(() => listLanguages(), /elsewhere\/words\.txt is elsewhere/);
});

test('a word has its frequency, and exists even when it is rare', (t) => {
	plant(t);
	const { has, frequency } = openDictionary('xx');
	assert.deepEqual(['cote', 'Côte', 'cox', 'coté', 'none'].map(frequency), [6, 4.5, 0.5, 0, 0]);
	assert.deepEqual(['cote', 'COTÉ', 'none', '@frequent', ''].map(has), [
		true,
		true,
		false,
		false,
		false
	]);
});

test('the accents of a word are found whatever way it is typed', (t) => {
	plant(t);
	const { accents } = openDictionary('xx');
	assert.deepEqual(accents('cote'), ['cote', 'côte', 'côté', 'coté']);
	assert.deepEqual(accents('CÔTE'), accents('cote'));
	assert.deepEqual(accents('oeuf'), ['œuf']);
	assert.deepEqual(accents('aeon'), ['æon']);
	assert.deepEqual(accents('strasse'), ['straße']);
	assert.deepEqual(accents('none'), []);
});

test('completions follow the frequency, up to the number asked, without a refused word', (t) => {
	plant(t);
	const { complete } = openDictionary('xx');
	assert.deepEqual(complete('co'), ['cote', 'côté', 'côte']);
	assert.deepEqual(complete('CÔ', 2), ['cote', 'côté']);
	assert.deepEqual(complete('co', 0), []);
	assert.deepEqual(complete('', 9), ['cote', 'œuf', 'côté', 'côte', 'straße', 'æon']);
});

test('what follows two words comes before what follows the last one', (t) => {
	plant(t);
	const { next } = openDictionary('xx');
	assert.deepEqual(next([]), ['one', 'two', 'zero'], 'the start of a sentence');
	assert.deepEqual(next(['one']), ['five', 'three', 'two', 'nine'], 'the first word of a sentence');
	assert.deepEqual(next(['zero', 'one']), ['three', 'two', 'nine'], 'the word before is unknown');
	assert.deepEqual(next(['zero', 'one', 'two']), ['six', 'four'], 'the last two alone');
	assert.deepEqual(next(['one'], 2), ['five', 'three']);
	assert.deepEqual(next(['none']), []);
});

test('five words are offered when no number is asked', (t) => {
	plant(t, {
		'words.txt': '@frequent\n9\ta ab ac ad ae af ag\n@lexicon\na\ta\n',
		'context.txt': '@words\n1:a b c d e f g\n@pairs\n^\t9:0 1 2 3 4 5 6\n@triples\n'
	});
	const { complete, next } = openDictionary('xx');
	assert.deepEqual(complete('a'), ['a', 'ab', 'ac', 'ad', 'ae']);
	assert.deepEqual(next([]), ['a', 'b', 'c', 'd', 'e']);
});

test('a file is read once, and only when it is needed', (t) => {
	const reads = plant(t);
	const { has, next, complete } = openDictionary('xx');
	const lists = () => reads.filter((file) => file.endsWith('.txt'));
	assert.deepEqual(lists(), []);
	has('cote');
	has('cox');
	assert.deepEqual(lists(), ['words.txt']);
	complete('co');
	complete('co');
	assert.deepEqual(lists(), ['words.txt', 'never.txt']);
	next([]);
	next([]);
	assert.deepEqual(lists(), ['words.txt', 'never.txt', 'context.txt']);
});

test('a comment of the refused words refuses none', (t) => {
	plant(t, {
		'words.txt': '@frequent\n9\t#tag tag\n@lexicon\nta\ttag\n',
		'never.txt': '#tag\ntag\n'
	});
	assert.deepEqual(openDictionary('xx').complete(''), ['#tag']);
});
