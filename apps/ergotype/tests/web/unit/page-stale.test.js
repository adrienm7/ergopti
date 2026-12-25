// apps/ergotype/tests/web/unit/page-stale.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Stale Exercise Tests
 * DESCRIPTION:
 * A word table that arrives, or fails, after the visitor picked another drill
 * changes nothing on screen.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { openPage, settle, TABLES } = require('./page-fixture.cjs');

/** A page reading a text while its words drill still waits for the host. */
async function overtaken() {
	let resolve;
	let reject;
	const answer = new Promise((done, fail) => ([resolve, reject] = [done, fail]));
	const page = await openPage({
		text: 'ab.',
		prefs: { drill: 'words_100' },
		tables: null,
		before: (window) => (window.LAYOUT_ANALYSIS_HOST = { loadCorpus: () => answer })
	});
	assert.equal(page.progress().join(''), '', 'the words still wait for the host');
	page.pick('tr-drill', 'text');
	await settle();
	assert.equal(page.progress().join(''), 'ab.');
	return { page, resolve, reject };
}

test('words that arrive late do not replace the text being typed', async () => {
	const { page, resolve } = await overtaken();
	page.window.LAYOUT_ANALYSIS_CORPORA.fr_books_words = TABLES;
	resolve();
	await settle();
	assert.equal(page.progress().join(''), 'ab.');
});

test('a late refusal of the words says nothing over the text being typed', async () => {
	const { page, reject } = await overtaken();
	reject(Object.assign(new Error('refused'), { code: 'corpus_text_unavailable' }));
	await settle();
	assert.equal(page.$('tr-error').hidden, true);
	assert.equal(page.progress().join(''), 'ab.');
});
