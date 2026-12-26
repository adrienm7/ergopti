// tools/test/analyzer-comparer/movement-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's One Layout Views at Their Edges
 * DESCRIPTION:
 * What each difference is a difference of, the order each column of the key
 * pairs gives, and the words view of a corpus without a word list.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { E, run } = require('./movement-helpers.cjs');

/** Without a word list the view says so and writes nothing under it. */
async function noWords({ choose, openView, shown, $, text }) {
	await choose('la-corpus', 'lone');
	await shown('twin');
	await openView('trace');
	assert.deepEqual([$('la-words-none').hidden, $('la-words-body').hidden], [false, true]);
	assert.equal(text('la-words-mean'), '');
	await choose('la-corpus', 'text');
}

/** Each difference names the two columns it subtracts, for the reader's figure. */
async function differences({ shown, openView, all }) {
	await openView('chains');
	await shown('personal', 'aptv3');
	for (const [table, columns] of [
		['#la-movement', ['4, 2', '5, 3']],
		['#la-rhythm', ['4, 2']]
	]) {
		const [first] = all(`${table} tbody tr`);
		const figures = [...first.children]
			.map((cell) => cell.dataset.figureOf)
			.filter(Boolean)
			.map((said) => said.replace(/td:nth-child\((\d+)\)/g, '$1'));
		assert.deepEqual(
			figures,
			columns.map((pair) => `difference: ${pair}`),
			table
		);
	}
}

/** Every column of the key pairs sorts by what it shows, both ways. */
async function pairColumns({ $, press, openView, shown }) {
	await openView('chains');
	await shown('personal');
	const header = (key) => $('la-matrix-pairs').querySelector(`button[data-sort="${key}"]`);
	const column = (index) =>
		[...$('la-matrix-pairs').querySelectorAll('tbody tr')].map(
			(tr) => tr.children[index].textContent
		);
	const number = (words) => Number.parseFloat(words.replace(/[^\d.+−-]/g, '').replace('−', '-'));
	const keys = ['first', 'second', 'count', 'share', 'events', 'points'];
	assert.deepEqual(
		[...$('la-matrix-pairs').querySelectorAll('thead button')].map((b) => b.dataset.sort),
		keys
	);
	for (const [index, key] of keys.entries()) {
		const seen = [];
		for (let way = 0; way < 2; way++) {
			await press(header(key));
			const th = header(key).parentNode;
			const descending = th.getAttribute('aria-sort') === 'descending';
			const cells = column(index);
			const text = key === 'first' || key === 'second' || key === 'events';
			const sorted = cells
				.slice()
				.sort((a, b) => (text ? a.localeCompare(b) : number(a) - number(b)));
			if (descending) sorted.reverse();
			if (text) assert.deepEqual(cells, sorted, key);
			else assert.deepEqual(cells.map(number), sorted.map(number), key);
			seen.push(cells.join('|'));
		}
		assert.notEqual(seen[0], seen[1], `${key} sorts both ways`);
	}
}

run('chains', [noWords, differences, pairColumns]);
