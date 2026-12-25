// tools/test/analyzer-comparer/trace-words.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Trace Words Test
 * DESCRIPTION:
 * The words of the corpus that hold a penalised pair: found once, on the chosen
 * board and the visitor's own fingering, and absent without a word table.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read } = require('../lib/comparer-mount.cjs');
const { ED_WORDS, WORDS, plain, openTrace } = require('./trace-group.cjs');

/** A pair's words, searched once, at the first opening. */
async function searchedOnce({ $, choose, press }) {
	await choose('la-trace-text', 'ed');
	const E = read('LAYOUT_ANALYSIS');
	const search = E.wordsWithKeys;
	let searches = 0;
	E.wordsWithKeys = (...args) => {
		searches++;
		return search(...args);
	};
	const button = $('la-trace-out').querySelector('button');
	const found = $('la-trace-0-words-0');
	const expected = `${ED_WORDS.slice(0, 12).join(', ')} (${ED_WORDS.reduce((sum, word) => sum + WORDS[word], 0)} occurrences in the word table)`;
	for (const open of [true, false, true]) {
		await press(button);
		assert.equal(button.getAttribute('aria-expanded'), String(open));
		assert.equal(found.hidden, !open);
		assert.equal(plain(found.textContent), expected);
	}
	assert.equal(searches, 1);
	E.wordsWithKeys = search;
}

/** A pair on the board's own extra key, and one in no word. */
async function boardKeys({ wordsOf }) {
	assert.equal(await wordsOf('ßk'), 'ßk (4 occurrences in the word table)');
	assert.equal(
		await wordsOf('ki'),
		"No word of the corpus's word table holds these keys in a row."
	);
}

/** The visitor's own fingering, for the trace and for the words. */
async function ownFingering({ choose, settle, strip, wordsOf }) {
	await choose('la-frame-main', 'gamma');
	await choose('la-trace-text', 'ŧy');
	assert.deepEqual(strip(0), [['ŧ?'], ['y', 'y RI']]);
	const FINGERING = read('window.LAYOUT_ANALYSIS_FINGERING');
	FINGERING.restore({ version: 2, profiles: { abnt: { fingers: { KeyT: 'ri' } } } });
	await settle();
	assert.deepEqual(strip(0), [
		['ŧ', 'ŧ RI!'],
		['y', 'y RI!']
	]);
	assert.equal(await wordsOf('ŧy'), 'ŧy (3 occurrences in the word table)');
	FINGERING.restore(null);
}

/** A corpus without a word table: the groups, and no words to open. */
async function noWordTable({ $, choose }) {
	await choose('la-corpus', 'bare');
	await choose('la-frame-main', 'alpha');
	await choose('la-trace-text', 'ed');
	const item = $('la-trace-out').querySelector('.la-trace-groups li');
	assert.deepEqual([item.textContent, item.children.length], ['e d: Same finger twice (SFB)', 0]);
}

async function main() {
	const page = await openTrace();
	await page.choose('la-frame-main', 'alpha');
	await searchedOnce(page);
	await boardKeys(page);
	await ownFingering(page);
	await noWordTable(page);
	console.log('comparer trace words: ok');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
