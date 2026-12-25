// packages/analysis/analyzer/tests/common/unit/measure/context_shares.test.cjs

/**
 * ==============================================================================
 * MODULE: Context Keys On Counts Of Any Unit
 * DESCRIPTION:
 * How often a repeat or magic key types a character is a share of the counts, so
 * counting a corpus per thousand or per million characters changes none of it,
 * and counts that add up but for a rounding leave nothing over.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('measure: context_shares');
const { engine } = loadAnalysis();
const EMPTY = [null, null, null, null];

/** F types x after each of these characters. */
const layoutAfter = (...before) => ({
	id: 't',
	rows: { KeyA: ['a', null, null, null], KeyU: ['b', null, null, null], KeyF: EMPTY },
	context: { KeyF: [{ magic: 'm' }, null, null, null] },
	magic: { m: { rules: before.map((after) => ({ after, types: 'x' })), fallback: '' } }
});

const near = (actual, expected) =>
	assert.ok(Math.abs(actual - expected) < 1e-9, `${actual}, expected ${expected}`);

/** A table's counts, each times a factor. */
const scaled = (table, factor) =>
	Object.fromEntries(
		['chars', 'bigrams', 'trigrams'].map((size) => [
			size,
			Object.fromEntries(Object.entries(table[size]).map(([gram, n]) => [gram, n * factor]))
		])
	);

check('a count in another unit gives the same shares', () => {
	// « axb », « xb », « x »: one x of three follows an a, and is typed; the two
	// others are 2 of the 6 characters.
	const table = engine.ngramsFromText('axb\nxb\nx');
	for (const factor of [1, 10, 0.5, 0.1, 0.001]) {
		const { metrics } = engine.measure(layoutAfter('a'), scaled(table, factor));
		near(metrics.unsupported, 100 / 3);
		// A share of the characters typed: 1 of 4.
		near(metrics.context_key_usage, 25);
	}
});

check('counts that add up but for a rounding leave no character over', () => {
	// 4.3 - 3.1 - 1.2 is a few 1e-16 away from 0, on one side or the other.
	for (const [first, second] of [
		[3.1, 1.2],
		[1.2, 3.1],
		[0.1, 0.2],
		[0.7, 0.1]
	]) {
		const total = first + second;
		const { metrics } = engine.measure(layoutAfter('a', 'b'), {
			chars: { a: first, b: second, x: Number(total.toFixed(1)) },
			bigrams: { ax: first, bx: second },
			trigrams: {}
		});
		near(metrics.unsupported, 0);
	}
});

check('one count in a billion is the most a rounding takes', () => {
	// The x that no a precedes is typed by nothing, once it is more than that.
	const whole = 1e9;
	for (const [left, expected] of [
		[1, 0],
		[2, 2]
	]) {
		const { metrics } = engine.measure(layoutAfter('a'), {
			chars: { a: whole, x: whole },
			bigrams: { ax: whole - left },
			trigrams: {}
		});
		near((metrics.unsupported / 100) * 2 * whole, expected);
	}
});

check('a table cut to its most frequent n-grams keeps its pairs whole', () => {
	// The triples hold 49 « xb » for one in the pairs: they are scaled to it, and
	// the F then U it gives is the one pair, though 1 - 49/49 rounds above 0.
	const { bigrams, board, KEY_BASE } = engine.keyNgrams(layoutAfter('a', 'b', 'c'), {
		chars: { x: 1, b: 9, a: 13, c: 19 },
		bigrams: { ax: 13, bx: 17, cx: 19, xb: 1 },
		trigrams: { axb: 13, bxb: 17, cxb: 19 }
	});
	const key = board.index.get('KeyF') * KEY_BASE + board.index.get('KeyU');
	near(bigrams.get(key), 1);
});
