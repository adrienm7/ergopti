// packages/layout/keyviz/tests/common/unit/mutation_action_legend.test.js

/**
 * ==============================================================================
 * MODULE: Action Legend Layout Tests
 * DESCRIPTION:
 * The drawn places and sizes of an action's sign, words, corner and held band,
 * in hundredths of a key unit, and how words wrap, break and end with an
 * ellipsis when every character of a text is one em wide.
 * ==============================================================================
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fitWords, renderActionLegend, wordEms } from '../../../src/common/action_legend.js';

const perChar = (text) => Array.from(text).length;
const noWidth = () => 0;

/** What one action draws on a key, at a hundred pixels per unit. */
function draw(action, { box = { w: 1, h: 1 }, sign = 1, ems = perChar, unit = 100 } = {}) {
	const markup = renderActionLegend(action, box, unit, () => sign, ems);
	const texts = [
		...markup.matchAll(
			/keyviz-action-(\w+)" x="([^"]+)" y="([^"]+)" font-size="([^"]+)"[^>]*>([^<]*)</g
		)
	].map(([, part, x, y, size, text]) => [part, text, Number(x), Number(y), Number(size)]);
	return { markup, texts };
}

const places = (texts) => texts.map(([part, text, , y]) => [part, text, y]);

/** A width in key units that holds exactly this many one-em characters at the largest size. */
const chars = (count) => 0.19 * count;

// ============================
// ===== 1) Letter widths =====
// ============================

test('each kind of letter has its own width', () => {
	for (const [text, ems] of [
		['없', 0.92],
		['m', 0.93],
		['A', 0.72],
		['í', 0.29]
	])
		assert.equal(wordEms(text), ems, text);
});

// ===========================
// ===== 2) Placement ========
// ===========================

test('a sign alone is large and centered', () => {
	assert.deepEqual(draw({ sign: '↑' }, { box: { w: 1.5, h: 1 }, ems: noWidth }).texts, [
		['sign', '↑', 75, 40, 28]
	]);
});

test('a sign over two lines of words', () => {
	const { texts } = draw({ sign: '↑', words: 'abcd efgh' }, { box: { w: 1, h: 1 } });
	assert.deepEqual(places(texts), [
		['sign', '↑', 24],
		['words', 'abcd', 50.5],
		['words', 'efgh', 69.5]
	]);
	assert.deepEqual(texts[1].slice(2), [50, 50.5, 19]);
});

test('words without a sign take up to three lines around their own middle', () => {
	assert.deepEqual(places(draw({ words: 'abcd efgh ijkl' }).texts), [
		['words', 'abcd', 23],
		['words', 'efgh', 42],
		['words', 'ijkl', 61]
	]);
	const four = draw({ words: 'abcd efgh ijkl mnop' }).texts;
	assert.equal(four.length, 3);
	assert.ok(four[2][1].endsWith('…'), four[2][1]);
});

test('a held action is a band under the sign and one line of words', () => {
	const { markup, texts } = draw({ sign: '↑', words: 'ab', held: 'cd' });
	assert.deepEqual(places(texts), [
		['sign', '↑', 18],
		['words', 'ab', 45],
		['held', 'cd', 75]
	]);
	assert.equal(texts[2][2], 50);
	assert.ok(
		markup.includes('class="keyviz-action-band" x="5" y="62" width="90" height="26" rx="6"')
	);
	assert.deepEqual(places(draw({ words: 'ab', held: 'cd' }).texts)[0], ['words', 'ab', 32]);
});

test('on a key more than a unit high the band moves down with the legend', () => {
	const { markup } = draw({ held: 'ab' }, { box: { w: 1, h: 2 } });
	assert.ok(markup.includes('class="keyviz-action-band" x="5" y="112" '), markup);
});

test('the words held stay on one line, made smaller', () => {
	const [held] = draw({ held: 'ab cd' }, { ems: (text) => 0.99 * perChar(text) }).texts;
	assert.deepEqual([held[1], held[4]], ['ab cd', 17]);
});

test('a short key draws its sign or its words in its middle, and no band', () => {
	const box = { w: 1, h: 0.5 };
	const signed = draw({ sign: '↑', words: 'ab', held: 'cd' }, { box });
	assert.deepEqual(places(signed.texts), [['sign', '↑', 25]]);
	assert.ok(!signed.markup.includes('<rect'));
	assert.deepEqual(places(draw({ words: 'ab', corner: 'e' }, { box }).texts), [
		['words', 'ab', 25]
	]);
});

test('a key exactly seven tenths of a unit high is not a short one', () => {
	const { texts } = draw({ sign: '↑', words: 'ab' }, { box: { w: 1, h: 0.7 } });
	assert.deepEqual(
		texts.map(([part]) => part),
		['sign', 'words']
	);
});

test('a sign leaves the corner its room, on a key that draws the corner', () => {
	const size = (action, sign, h = 1) =>
		draw(action, { box: { w: 1, h }, sign, ems: noWidth }).texts[0][4];
	assert.equal(size({ sign: '↑', corner: 'e' }, 2), 21.5);
	assert.equal(size({ sign: '↑' }, 4), 20.75);
	assert.equal(size({ sign: '↑', corner: 'e' }, 4, 0.5), 20.75);
});

test('words have the width of the key but for its rim', () => {
	const [words] = draw({ words: 'abcd' }, { ems: (text) => 1.1 * perChar(text) }).texts;
	assert.equal(words[4], 18);
});

test('a rotated key turns its legend back about its middle', () => {
	const turned = draw({ sign: '↑' }, { box: { w: 1.5, h: 2, r: 15 } }).markup;
	assert.ok(turned.startsWith('<g class="keyviz-action" transform="rotate(-15 75 100)"><text '));
	const flat = draw({ sign: '↑', words: 'ab' }).markup;
	assert.ok(flat.startsWith('<g class="keyviz-action"><text '));
	assert.ok(flat.includes('</text><text '));
});

test('drawn numbers keep three decimals', () => {
	const { markup } = draw({ sign: '↑', words: 'ab', held: 'cd' }, { unit: 33.3333 });
	const numbers = [...markup.matchAll(/ (?:x|y|width|height|rx|font-size)="([^"]+)"/g)];
	assert.ok(numbers.some(([, value]) => /\.\d{3}$/.test(value)));
	for (const [, value] of numbers) assert.match(value, /^\d+(\.\d{1,3})?$/);
});

// =============================
// ===== 3) Line breaking ======
// =============================

test('words that exactly fill a line stay on it, and spaces part them', () => {
	assert.deepEqual(fitWords('abcd', chars(4), 1, perChar), { size: 0.19, lines: ['abcd'] });
	assert.deepEqual(fitWords('ab cd', chars(2), 2, perChar), { size: 0.19, lines: ['ab', 'cd'] });
	assert.deepEqual(fitWords('  ', chars(2), 2, perChar).lines, []);
});

test('a written hyphen is a break point, kept at the end of its line', () => {
	assert.deepEqual(fitWords('abc-de', chars(4), 2, perChar), { size: 0.19, lines: ['abc-', 'de'] });
});

test('a word that fits the next line whole goes there unbroken', () => {
	assert.deepEqual(fitWords('a b-cd', chars(4), 2, perChar).lines, ['a', 'b-cd']);
});

test('a word too wide even alone moves down and breaks there', () => {
	assert.deepEqual(fitWords('abc de-fg', chars(4), 3, perChar).lines, ['abc', 'de-', 'fg']);
});

test('ideographs break only between two of them', () => {
	assert.deepEqual(fitWords('漢漢ab', chars(3), 2, perChar), { size: 0.19, lines: ['漢', '漢ab'] });
	assert.ok(fitWords('abc漢', chars(3), 2, perChar).lines[0].endsWith('…'));
});

test('a break point before the first letter draws no lone hyphen', () => {
	assert.ok(!fitWords('\u00ADab-cd', chars(3), 3, perChar).lines.includes('-'));
});

test('the smallest size still breaks words before cutting them', () => {
	const { size, lines } = fitWords('abcd\u00ADefgh', 0.76, 2, perChar);
	assert.ok(Math.abs(size - 0.15) < 1e-9);
	assert.deepEqual(lines, ['abcd-', 'efgh']);
});

// ==========================
// ===== 4) Ellipsis ========
// ==========================

test('a cut line keeps every character that fits with the ellipsis', () => {
	assert.deepEqual(fitWords('abcdefgh', 0.6, 1, perChar).lines, ['abc…']);
	assert.deepEqual(fitWords('abc', 0.001, 1, perChar).lines, ['a…']);
});

test('lines of text too long are filled word by word, and only what is lost is cut', () => {
	// Four characters to a line at the smallest size; a long word forces the ellipsis path.
	for (const [words, lines] of [
		['ab c defghij', ['ab c', 'def…']],
		['defghij ab', ['def…', 'ab']],
		['ab cd efghij', ['ab', 'cd…']],
		['abcdefg hi jk', ['abc…', 'hi…']]
	])
		assert.deepEqual(fitWords(words, 0.6, 2, perChar), { size: 0.15, lines }, words);
});
