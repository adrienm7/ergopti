// tools/test/tools-codegen/a-g/analysis-data-around-counts.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Data Around Its Counts
 * DESCRIPTION:
 * All that codegen-layout-analysis-data-js.cjs writes beside the counts of the
 * corpora, compared with the committed files, and the whole file of one text and
 * of one count table, counted for real.
 *
 * ROOT CAUSE ENCODED:
 * committed-analysis-data.test.cjs compares every byte, but any change of the
 * generator counts each corpus again: minutes, more than a mutation run gives a
 * check, so nothing judged the header, the sources or the Shift pairs there.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { load } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = 'layouts/codegen-layout-analysis-data-js.cjs';
// The smallest of each: a German story and the words of the Lexique.
const COUNTED = ['de_kafka_verwandlung', 'fr_lexique_words'];
const EMPTY = { tables: { chars: { a: 2 }, bigrams: {}, trigrams: {}, references: {} } };

/** Counts the chosen corpora, in place of the cache that keeps every count. */
const derived = (_name, [, entry], count) =>
	COUNTED.includes(JSON.parse(entry).id) ? count() : EMPTY;

const { writes, exports: generator } = load(SCRIPT, {
	main: true,
	modules: { '../../lib/host/derived-cache.cjs': { derived } }
});
const committed = (file) => fs.readFileSync(file, 'utf8');
const corpusOf = (file) => /^corpus_(.+)\.js$/.exec(path.basename(file))?.[1];
const corpora = [...writes.keys()].filter(corpusOf);

test('the main file holds the committed model, boards, layouts and sources', () => {
	// What a corpus states of its own counts: two figures, and whether it is only words.
	const bare = (text) =>
		text.replace(/"characters":\d+,"words":\d+|"word_list":(?:true|false)/g, '');
	assert.ok(bare(writes.get(generator.OUT_PATH)) === bare(committed(generator.OUT_PATH)));
});

test('each corpus file starts with the committed text up to its tables', () => {
	assert.ok(corpora.length > 50);
	for (const file of corpora) {
		const head = (text) => text.slice(0, text.indexOf('\nLAYOUT_ANALYSIS_CORPORA["'));
		assert.ok(head(writes.get(file)).length > 0, file);
		assert.equal(head(writes.get(file)), head(committed(file)));
	}
});

test('a text and a count table give their whole committed file', () => {
	const whole = corpora.filter((file) => COUNTED.includes(corpusOf(file)));
	assert.equal(whole.length, COUNTED.length);
	for (const file of whole) assert.ok(writes.get(file) === committed(file), file);
});
