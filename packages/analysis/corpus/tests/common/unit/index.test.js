// packages/analysis/corpus/tests/common/unit/index.test.js

/**
 * ==============================================================================
 * MODULE: Corpus Entry Tests
 * DESCRIPTION:
 * Holds the public entry of @ergopti/corpus to the catalog on disk: every
 * language it names has a folder and every language folder is named, the
 * register and source pins it points to exist, every file the register lists
 * sits below the catalog, and an unknown language is refused.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const corpus = require('../../../src/common/index.js');

test('the languages are exactly the catalog folders', () => {
	const folders = fs
		.readdirSync(corpus.LANGUAGES_DIR, { withFileTypes: true })
		.filter((entry) => entry.isDirectory())
		.map((entry) => entry.name)
		.sort();
	assert.deepEqual(folders, [...corpus.LANGUAGES]);
	for (const language of corpus.LANGUAGES)
		assert.equal(corpus.languageDir(language), path.join(corpus.LANGUAGES_DIR, language));
});

test('the register, the source pins and the code texts exist', () => {
	for (const file of [
		corpus.REGISTER_PATH,
		corpus.TEXT_SOURCES_PATH,
		corpus.COUNT_TABLE_SOURCES_PATH
	])
		assert.ok(fs.statSync(file).isFile(), file);
	assert.ok(fs.readdirSync(corpus.CODE_DIR).length > 0, 'code texts');
});

test('every register entry names a catalog file', () => {
	const register = JSON.parse(fs.readFileSync(corpus.REGISTER_PATH, 'utf8')).files;
	const root = path.dirname(corpus.CATALOG_DIR);
	assert.ok(Object.keys(register).length > 0);
	for (const file of Object.keys(register)) {
		assert.match(
			file,
			/^catalog\/(languages\/[a-z]+\/(original|frequency\/[a-z0-9_]+)|common\/code)\/[^/]+$/
		);
		assert.ok(fs.statSync(path.join(root, file)).isFile(), file);
	}
});

test('an unknown language is refused', () => {
	assert.throws(() => corpus.languageDir('klingon'), /unknown language « klingon »/);
	assert.throws(() => corpus.languageDir('fr'), /unknown language « fr »/);
});
