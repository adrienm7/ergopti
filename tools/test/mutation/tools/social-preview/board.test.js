// tools/test/mutation/tools/social-preview/board.test.js

/**
 * ==============================================================================
 * MODULE: Social Preview Boards Mutation Suite
 * DESCRIPTION:
 * Pins the labels read from the layout, the tilted board and its light (by
 * digest, with its keys and counts spelled out) and the two small keyboards.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import paths from '../../../../lib/repo-paths.cjs';
import products from '../../../../lib/product/products.cjs';
import { digest, everyKey, fakeFiles, fakeKeyviz, source } from './lib/fakes.js';

fakeKeyviz();
const { PICTURE, boardMarkup, columnColor, keyLabels } = source('board.cjs');
const { comparisonMarkup, keyboardMarkup } = source('small_boards.cjs');
const content = source('content.cjs');

const SLUG = products.name('layout', 'slug');
const LAYOUT = paths.abs('layouts.registry', SLUG, `${SLUG}.keylayout`);
const label = (code) => code.at(-1);
const count = (text, part) => text.split(part).length - 1;

test('the picture size and the column colors', () => {
	assert.deepEqual(PICTURE, { width: 1280, height: 640 });
	assert.equal(columnColor(0), '#14a83a');
	assert.equal(columnColor(11), '#0a9c92');
	assert.equal(columnColor(5), '#d62f86');
	assert.equal(columnColor(1, content.BRIGHT_FINGERS), '#ffcb1f');
});

test('labels come from the layout file: capitals, and a dead key its terminator', async (t) => {
	const seen = fakeFiles(t, { '.keylayout': '<the layout/>' });
	t.after(() => delete globalThis.fakeKeys);
	const given = [];
	globalThis.fakeKeys = (xml) => {
		given.push(xml);
		return {
			KeyA: { base: { kind: 'char', text: 'é', terminator: 'x' } },
			KeyB: { base: { kind: 'dead', terminator: '^', text: 'y' } },
			KeyC: {}
		};
	};
	const read = await keyLabels();
	assert.deepEqual(seen, [LAYOUT]);
	assert.deepEqual(given, ['<the layout/>']);
	assert.equal(read('KeyA'), 'É');
	assert.equal(read('KeyB'), 'dead:^');
	for (const code of ['KeyC', 'KeyD'])
		assert.throws(() => read(code), {
			message: `social preview: ${LAYOUT} types nothing on ${code}`
		});
});

test('the board: its light, its keys and the Enter key', () => {
	const asked = [];
	const markup = boardMarkup((code) => {
		asked.push(code);
		return code === 'Digit1' ? '<' : label(code);
	});
	assert.equal(
		asked.length,
		content.ROWS.flatMap((row) => [...row.codes, row.first.code, row.last?.code].filter(Boolean))
			.length
	);
	assert.equal(count(markup, '<div class="key"'), 14 + 13 + 13 + 13 + 8);
	assert.equal(count(markup, '<div class="enter"'), 1);
	assert.equal(count(markup, '<div class="beam side"'), 2);
	assert.equal(count(markup, '<div class="beam top"'), 13);
	assert.equal(count(markup, '<div class="beam left"'), 5);
	assert.equal(count(markup, '<div class="beam right"'), 5);
	assert.equal(count(markup, '<div class="beam bottom"'), 13);
	// Only the ends of the first row are read
	assert.deepEqual(
		[...markup.matchAll(/<b>(.*?)<\/b>/g)].map((found) => found[1]),
		['h', '&lt;', '2', 'l', '⌫']
	);
	assert.equal(digest(markup), 'abd464cfb63fe827');
});

test('the small keyboard: three rows of eleven, home keys and marks', () => {
	const markup = keyboardMarkup((code) => (code === 'KeyQ' ? '&' : label(code)));
	assert.equal(count(markup, '<b class="small-key'), 33);
	assert.equal(count(markup, ' home'), 8);
	assert.equal(count(markup, ' mark'), 2);
	assert.equal(count(markup, ' right-hand'), 3);
	assert.ok(
		markup.startsWith(
			'<div class="demo keyboard"><b class="small-key" style="--finger:#22d05a">&amp;</b><b class="small-key" style="--finger:#ffcb1f">W</b>'
		)
	);
	assert.equal(digest(markup), '99a50c1d6649ebca');
});

test('heat maps: brighter for a frequent letter, the own one colored', () => {
	const rows = [['e', '?', 'Z', 'q', 't', 'a'], ['x']];
	const square = (x, y, color, heat) =>
		`<rect x="${x}" y="${y}" width="12.7" height="12.7" rx="3.05" fill="${color}" fill-opacity="${heat}"/>`;
	const heat = (share) => Math.min(1, 0.16 + 0.16 * share ** 0.8).toFixed(2);
	const colors = [content.BRIGHT_FINGERS.leftLittle, content.BRIGHT_FINGERS.leftRing];
	const places = ['0.00', '14.60', '29.20', '43.80', '58.40', '78.11'];
	const shares = [12.7, 0, 0.074, 0.095, 9.06, 8.17];
	const gray = places.map((x, i) => square(x, '0.00', '#d5d7e6', heat(shares[i])));
	gray.push(square('0.00', '14.60', '#d5d7e6', heat(0.15)));
	const map = (squares) =>
		`<svg class="heat-map" viewBox="0 0 149.21 27.30">${squares.join('')}</svg>`;
	assert.equal(heat(12.7), '1.00');
	assert.equal(heat(0), '0.16');
	assert.equal(
		comparisonMarkup({
			layouts: [{ words: 'a<b', share: 0.5, rows: rows.map((r) => r.join('')) }]
		}),
		`<div class="demo comparison"><div class="layout-line">${map(gray)}<div class="score"><span>a&lt;b</span><i style="--share:0.5"></i></div></div></div>`
	);
	const own = comparisonMarkup({ layouts: [{ words: 'm', share: 1, own: true, rows: ['ee'] }] });
	assert.equal(
		own,
		`<div class="demo comparison"><div class="layout-line own"><svg class="heat-map" viewBox="0 0 149.21 12.70">${square('0.00', '0.00', colors[0], '1.00')}${square('14.60', '0.00', colors[1], '1.00')}</svg><div class="score"><span>m</span><i style="--share:1"></i></div></div></div>`
	);
});

test('a heat map without rows of its own shows ten keys of the layout per row', () => {
	const asked = [];
	const markup = comparisonMarkup(
		{
			layouts: [
				{ words: 'n', share: 1 },
				{ words: 'o', share: 0 }
			]
		},
		(code) => {
			asked.push(code);
			return 'e';
		}
	);
	assert.equal(count(markup, '<rect'), 60);
	assert.equal(asked.length, 60);
	assert.deepEqual(asked.slice(0, 2), ['KeyQ', 'KeyW']);
	assert.equal(asked[10], 'KeyA');
	assert.equal(count(markup, '\n'), 0);
	assert.equal(digest(markup), 'b20bf3ac7f2663d2');
});
