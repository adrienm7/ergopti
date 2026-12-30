// packages/analysis/corpus/tests/common/unit/tables.test.js

/**
 * ==============================================================================
 * MODULE: Frequency Tables Tests
 * DESCRIPTION:
 * The entry npm receives lists only tables whose licence lets anyone reuse them
 * with credit, and reads both file formats into one shape.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { test } = require('node:test');
const { LANGUAGES, listTables, readTable } = require('../../../src/node/index.js');

test('every listed table has an open licence, a credit and a source', () => {
	const tables = listTables();
	assert.ok(tables.length > 20);
	for (const { id, licence, attribution, url } of tables) {
		assert.match(licence, /^CC BY/, id);
		assert.ok(attribution && url, id);
	}
	assert.ok(!tables.some(({ id }) => id.includes('norvig')), 'no licence, no table');
});

test('a language lists its own tables', () => {
	for (const language of LANGUAGES)
		assert.ok(listTables(language).every((table) => table.language === language));
	assert.ok(listTables('french').length > 1);
	assert.throws(() => listTables('klingon'), /unknown language/);
});

test('a count table and a word list have one shape', () => {
	const table = readTable('french/leipzig/fr_news_2024_1M');
	assert.ok(table.chars.e > table.chars.z);
	assert.ok(table.bigrams.es > 0 && table.trigrams.ent > 0);
	assert.equal(Object.keys(table.words)[0], 'de');
	const list = readTable('french/opensubtitles_2018/fr_50k');
	assert.ok(list.words.je > 1000);
	assert.deepEqual(list.chars, {});
	assert.throws(() => readTable('french/none'), /unknown table/);
});

test('a file of another format is refused, never read as counts', (t) => {
	const id = 'french/leipzig/fr_news_2024_1M';
	const read = fs.readFileSync;
	t.mock.method(fs, 'readFileSync', (file, ...rest) =>
		String(file).includes('fr_news_2024_1M') ? '{"format":"other"}' : read(file, ...rest)
	);
	assert.throws(() => readTable(id), new RegExp(`${id} is no count table`));
});
