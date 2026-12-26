// tools/test/test-mutation-metrics-data-cards-ergonomics.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Ergonomic Bigrams
 * DESCRIPTION:
 * Types one pair at a time on the real page and reads which ergonomic shares
 * the card gives it: same hand, roll, lateral stretch or scissor.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { typingPage, item } = require('./support/metrics-data-page.cjs');

let passed = 0;
let failed = 0;

function test(name, callback) {
	try {
		callback();
		passed++;
		console.log(`ok ${name}`);
	} catch (error) {
		failed++;
		console.error(`FAIL ${name}: ${error.message}`);
	}
}

const SHARES = ['ergo_shu_val', 'ergo_roll_in_pct', 'ergo_roll_out_pct', 'ergo_lsb_pct'];
const CARD = [...SHARES, 'ergo_scissor_pct'];
const NAMES = ['same hand', 'roll in', 'roll out', 'stretch', 'scissor'];

function shown(bigrams, { layout, missing = [] } = {}) {
	const page = typingPage();
	for (const id of missing) page.page.elements.delete(id);
	page.publish({ '2026-09-02': { a: { chars: 1 } } }, { historical: { bg: bigrams }, today: {} });
	if (layout) {
		page.context.keycode_layout = layout;
		page.filter();
	}
	return page;
}

/** The names of the shares above zero, or null when the card counts nothing. */
function kinds(pair, options) {
	const page = shown({ [pair]: item(1) }, options);
	if (page.element('ergo_bigram_details').style.display !== 'flex') return null;
	return NAMES.filter((_, index) => Number.parseFloat(page.text(CARD[index])) > 0);
}

function reads(cases) {
	for (const [pair, expected] of Object.entries(cases))
		assert.deepEqual(kinds(pair), expected, pair);
}

test('one hand rolls inward from the little finger and outward toward it', () => {
	reads({
		as: ['same hand', 'roll in'],
		sa: ['same hand', 'roll out'],
		qr: ['same hand', 'roll in'],
		lm: ['same hand', 'roll in']
	});
});

test('a doubled key, one finger twice and two hands are counted but roll nowhere', () => {
	reads({ dd: [], de: [], aj: [], ja: [] });
});

test('a key a column and a half from its finger is a lateral stretch', () => {
	reads({
		db: ['same hand', 'roll in', 'stretch'],
		bd: ['same hand', 'roll out', 'stretch'],
		dg: ['same hand', 'roll in']
	});
});

test('two rows apart with the shorter finger below is a scissor, in either order', () => {
	reads({
		z3: ['same hand', 'roll in', 'scissor'],
		'3z': ['same hand', 'roll out', 'scissor'],
		a2: ['same hand', 'roll in', 'scissor'],
		c3: ['same hand', 'roll out', 'scissor'],
		'.7': ['same hand', 'roll in', 'scissor']
	});
});

test('the longer finger below, or one row apart, is no scissor', () => {
	reads({
		x2: ['same hand', 'roll out'],
		'2x': ['same hand', 'roll in'],
		c2: ['same hand', 'roll out'],
		zr: ['same hand', 'roll in'],
		rz: ['same hand', 'roll out']
	});
});

test('thumbs and keys no finger is known for are left out of the card', () => {
	assert.equal(kinds('zs', { layout: { 49: 'z', 1: 's' } }), null);
	assert.equal(kinds('sz', { layout: { 49: 'z', 1: 's' } }), null);
	assert.equal(kinds('qs', { layout: { 999: 'q', 1: 's' } }), null);
	assert.equal(kinds('sq', { layout: { 999: 'q', 1: 's' } }), null);
});

test('each share is a part of every pair counted', () => {
	const page = shown({ as: item(1), dd: item(3) });
	assert.equal(page.text('ergo_shu_val'), '25,0 % SHU');
	assert.equal(page.text('ergo_roll_in_pct'), '25,0 %');
	assert.equal(page.text('ergo_lsb_pct'), '0,00 %');
});

test('the pair table opens on the most frequent pairs', () => {
	const page = shown({ as: item(2), sa: item(7), db: item(4) });
	const head = /<th [^>]*aria-sort="(\w+)"[^>]*><button[^>]*>([^<]*)</.exec(
		page.html('ergo_bigram_table_container')
	);
	assert.deepEqual(head.slice(1), [
		'descending',
		`${page.context._t(['ui_typing', 'errors_table_occ'].join('.'))}\u00A0↓`
	]);
	assert.equal(page.rows('ergo_bigram_table_container')[0][1], '7');
});

test('a page without one of the figures still draws the others', () => {
	for (const id of CARD) {
		const page = shown({ as: item(1) }, { missing: [id] });
		assert.equal(page.element('ergo_bigram_details').style.display, 'flex', id);
		if (id !== 'ergo_roll_in_pct') assert.equal(page.text('ergo_roll_in_pct'), '100,0 %', id);
	}
});

console.log(`typing metrics ergonomic bigrams: ${passed} passed, ${failed} failed`);
process.exitCode = failed ? 1 : 0;
