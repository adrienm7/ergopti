// packages/services/i18n/tests/common/unit/fallback_languages.test.js

/**
 * ==============================================================================
 * MODULE: Translator Fallback Tests
 * DESCRIPTION:
 * What a user reads when their language lacks a string: the English one, then
 * the French one, never an empty label, and each language file read once.
 *
 * ROOT CAUSE ENCODED:
 * A string left empty by a translator is a string: taken as it is, it draws a
 * button without a word.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { createTranslator, listLocales } = require('../../../src/node/index.js');

const PLANTED = {
	de: { own: 'eigen', blank: '', number: 5 },
	en: { own: 'own', blank: 'english', number: 'five', both: 'english' },
	fr: {
		own: 'propre',
		blank: 'français',
		both: 'français',
		last: 'français',
		two: '{@app} {@APP2}'
	}
};

/** Puts the planted strings in place of the language files, and counts their reads. */
function plant(t) {
	const reads = [];
	const read = fs.readFileSync;
	t.mock.method(fs, 'readFileSync', (file, ...rest) => {
		const language = /locales[\\/](\w+)\.json$/.exec(String(file))?.[1];
		if (!language) return read(file, ...rest);
		reads.push(language);
		return JSON.stringify(PLANTED[language]);
	});
	return reads;
}

test('a language falls back to English, then to French', (t) => {
	plant(t);
	const { get, has } = createTranslator('de');
	assert.deepEqual(['own', 'blank', 'number', 'both', 'last'].map(get), [
		'eigen',
		'english',
		'five',
		'english',
		'français'
	]);
	assert.equal(has('last'), true);
	assert.equal(has('none'), false);
	assert.equal(get('none'), 'none');
});

test('a language file is read once, and only when it is needed', (t) => {
	const reads = plant(t);
	const { get } = createTranslator('de');
	assert.deepEqual(reads, []);
	get('own');
	get('own');
	assert.deepEqual(reads, ['de']);
	get('last');
	get('none');
	assert.deepEqual(reads, ['de', 'en', 'fr']);
});

test('every name of a string is filled, or the missing one is said', (t) => {
	plant(t);
	const names = { app: 'Mine', APP2: '' };
	assert.equal(createTranslator('fr', { names }).get('two'), 'Mine ');
	assert.throws(
		() => createTranslator('fr', { names: { app: 'Mine' } }).get('two'),
		/no name for \{@APP2\}/
	);
});

test('the languages come in the order of the menus, each with its own name', () => {
	const catalog = (file) =>
		JSON.parse(fs.readFileSync(path.join(__dirname, '../../../catalog/common', file), 'utf8'));
	const locales = listLocales();
	assert.deepEqual(
		locales.map(({ code }) => code),
		catalog('locale_order.json').order
	);
	const { name } = catalog('locale_names.json').locales.fr;
	assert.equal(locales.find(({ code }) => code === 'fr').name, name);
});
