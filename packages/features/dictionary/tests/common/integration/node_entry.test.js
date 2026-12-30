// packages/features/dictionary/tests/common/integration/node_entry.test.js

/**
 * ==============================================================================
 * MODULE: Word Lists For Node Tests
 * DESCRIPTION:
 * What a program that installs @ergopti/dictionary gets, on the shipped data: a
 * license and a credit for each language, words, accents, completions and the
 * words that follow others.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { test } = require('node:test');
const { listLanguages, openDictionary } = require('../../../src/node/index.js');

test('every language has a license that lets anyone reuse it, and its credits', () => {
	const languages = listLanguages();
	assert.ok(languages.some(({ code }) => code === 'fr'));
	assert.ok(languages.some(({ code }) => code === 'en'));
	for (const { code, license, credit, contextCredit, words } of languages) {
		assert.equal(license, 'CC-BY-SA-4.0', code);
		assert.ok(credit && contextCredit && words > 50_000, code);
	}
});

test('every language opens and answers', () => {
	for (const { code } of listLanguages()) {
		const dictionary = openDictionary(code);
		assert.ok(dictionary.next([]).length > 1, code);
		assert.ok(dictionary.complete('a', 50).every(dictionary.has), code);
		assert.ok(dictionary.complete('a').length > 1, code);
		assert.equal(dictionary.has('xqztk'), false, code);
	}
	assert.throws(() => openDictionary('tlh'), /unknown language « tlh »/);
});

test('a word is known whatever its capitals, and its frequency ranks it', () => {
	const french = openDictionary('fr');
	assert.ok(french.has('Bonjour') && french.has('BONJOUR'));
	assert.ok(french.frequency('de') > french.frequency('abbaye'));
	assert.equal(french.frequency('xqztk'), 0);
});

test('a word typed without its accents finds them, the most frequent first', () => {
	const french = openDictionary('fr');
	assert.deepEqual(french.accents('etait'), ['était']);
	assert.equal(french.accents('coeur')[0], 'cœur');
	assert.deepEqual(french.accents('xqztk'), []);
	const several = french.accents('cote');
	assert.ok(['côte', 'côté'].every((word) => several.includes(word)));
	const uses = several.map(french.frequency);
	assert.deepEqual(
		uses,
		[...uses].sort((a, b) => b - a)
	);
	assert.notEqual(uses[0], uses.at(-1), 'the order is one of real frequencies');
});

test('completions start as typed, accents aside, and never offer a refused word', () => {
	const french = openDictionary('fr');
	const found = french.complete('probl', 3);
	assert.equal(found[0], 'problème');
	assert.equal(french.complete('p', 2).length, 2);
	assert.ok(french.has('bordel'));
	assert.ok(!french.complete('borde', 50).includes('bordel'));
});

test('the words before decide what follows', () => {
	const french = openDictionary('fr');
	assert.ok(french.next(['je', 'ne'], 5).includes('suis'));
	assert.notDeepEqual(french.next(['je', 'ne']), french.next(['bonjour']));
	assert.equal(french.next(['je'], 1).length, 1);
	assert.deepEqual(french.next(['xqztk']), []);
});

test('a language without its context, or a record of elsewhere, is refused', (t) => {
	const read = fs.readFileSync;
	const damaged = (name, change) =>
		t.mock.method(fs, 'readFileSync', (file, ...rest) => {
			const text = read(file, ...rest);
			if (!String(file).endsWith(name)) return text;
			const records = JSON.parse(text);
			change(records.languages);
			return JSON.stringify(records);
		});
	damaged('context_sources.json', (languages) => languages.splice(0, languages.length));
	assert.throws(() => listLanguages(), /no context for/);
	damaged('context_sources.json', (languages) => {
		for (const record of languages) record.context.path = 'elsewhere/context.txt';
	});
	assert.throws(() => openDictionary('fr'), /elsewhere\/context\.txt is elsewhere/);
});
