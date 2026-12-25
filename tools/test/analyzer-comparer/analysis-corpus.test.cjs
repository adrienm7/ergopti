// tools/test/analyzer-comparer/analysis-corpus.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Corpus Loading Gate
 * DESCRIPTION:
 * A built-in corpus while it loads, one a newer choice replaces, one that
 * fails, and what is said when there is nothing to compare.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read, SAMPLE } = require('../lib/comparer-mount.cjs');
const h = require('./analysis-helpers.cjs');

const say = h.stringsOf('en');
const LIBRARY = ['qwerty', 'bepo', 'ergol'];
const BUSY = ['true', true];
const IDLE = ['false', false];
// The built-in corpora waiting for their tables, by id.
const waiting = new Map();

const answer = (page) => page.one('.answer').textContent;
const failure = () => new Error('offline');

/** Gives a waiting built-in corpus its tables. */
function arrive(id) {
	window.LAYOUT_ANALYSIS_CORPORA = window.LAYOUT_ANALYSIS_CORPORA || {};
	window.LAYOUT_ANALYSIS_CORPORA[id] = read('LAYOUT_ANALYSIS').ngramsFromText(SAMPLE);
	waiting.get(id).resolve();
}

/** Chooses a corpus and stops while it is still loading. */
async function start(page, id) {
	h.change(page, 'la-corpus', id);
	await h.turns(2);
}

/** A corpus replaced before it fails or arrives says and changes nothing. */
async function checkReplaced(page, ids, seen) {
	const status = () => page.text('la-status');
	await start(page, ids[0]);
	assert.equal(status(), say('status.loading'));
	assert.deepEqual(h.busy(page), BUSY);
	await page.choose('la-corpus', 'sample');
	const ready = status();
	const before = seen.calls;
	waiting.get(ids[0]).reject(failure());
	await h.turns(3);
	assert.equal(status(), ready, 'a replaced corpus that fails says nothing');

	await start(page, ids[1]);
	await page.choose('la-corpus', 'sample');
	const calls = seen.calls;
	arrive(ids[1]);
	await h.turns(5);
	assert.equal(seen.calls, calls, 'a replaced corpus that arrives is not compared');
	assert.equal(calls, before + 1);
}

/** A failure says so, unless a newer corpus is still loading. */
async function checkFailed(page, ids) {
	const status = () => page.text('la-status');
	await start(page, ids[2]);
	await start(page, ids[3]);
	waiting.get(ids[2]).reject(failure());
	await h.turns(3);
	assert.equal(status(), say('status.loading'));
	assert.deepEqual(h.busy(page), BUSY, 'the newer corpus is still loading');
	waiting.get(ids[3]).reject(failure());
	await page.settle();
	assert.equal(status(), say('status.corpus_failed'));
	assert.deepEqual(h.busy(page), IDLE);
}

function checkNothing(page) {
	assert.equal(page.text('la-status'), say('status.empty'));
	assert.deepEqual(h.busy(page), IDLE);
	assert.equal(page.all('#la-chart tr').length, 0);
}

/** No text, then no layout: nothing to compare, and the answer says why. */
async function checkEmpty(page, ids) {
	await page.choose('la-corpus', 'sample');
	await page.choose('la-corpus', 'custom');
	checkNothing(page);
	assert.equal(page.text('la-table-count'), '');
	assert.ok(answer(page).includes(say('status.empty')), answer(page));
	await page.choose('la-corpus', 'sample');
	for (const id of LIBRARY) h.toggle(page, id, false);
	await page.settle();
	checkNothing(page);
	// With nothing compared, the answer says what the status says.
	await start(page, ids[4]);
	assert.ok(answer(page).includes(say('status.loading')), answer(page));
	waiting.get(ids[4]).reject(failure());
	await page.settle();
	assert.ok(answer(page).includes(say('status.corpus_failed')), answer(page));
}

async function main() {
	const page = await mount({
		saved: { selected: LIBRARY },
		host: {
			loadCorpus: (id) => new Promise((resolve, reject) => waiting.set(id, { resolve, reject }))
		},
		before: () => h.harness(LIBRARY)
	});
	const seen = h.follow(page);
	const ids = read('LAYOUT_ANALYSIS_DATA').corpora.map((c) => c.id);
	await checkReplaced(page, ids, seen);
	await checkFailed(page, ids);
	await checkEmpty(page, ids);
	console.log('OK: the Comparer says what became of each corpus.');
	process.exit(0);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
