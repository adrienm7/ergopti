// tools/test/analyzer-comparer/pareto-group.cjs

/**
 * ==============================================================================
 * MODULE: Pareto Tab on Layouts of Known Values
 * DESCRIPTION:
 * The Comparer mounted on its Pareto tab, on layouts built for exact values.
 *
 * FEATURES & RATIONALE:
 * 1. Each pair of letters of a corpus is a same-finger pair, a lateral stretch or
 *    a hand change of a layout, so every SFB and LSB is a percentage chosen here.
 * 2. The main group's values run from 2 to 18 %, a range whose pixels are exact
 *    numbers, so each mark's place is a literal, not a second copy of the scale.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read } = require('../lib/comparer-mount.cjs');
require('./state-fast-ids.cjs');

// The letter pairs of the corpora, and the keys that make each kind of pair.
const PAIRS = ['ab', 'cd', 'ef', 'gh', 'ij'];
const SLOTS = {
	sfb: ['KeyW KeyS', 'KeyO KeyL', 'KeyQ KeyA', 'KeyP Semicolon', 'KeyR KeyF'],
	lsb: ['KeyG KeyD', 'KeyH KeyK', 'KeyT KeyE', 'KeyY KeyI', 'KeyB KeyC'],
	none: ['KeyX KeyM', 'KeyZ KeyN', 'KeyV Comma', 'KeyC Period', 'KeyB Slash']
};
const KEYS = Array.from('QWERTYUIOPASDFGHJKLZXCVBNM', (c) => `Key${c}`).concat(
	'Comma',
	'Period',
	'Semicolon',
	'Slash'
);

/** A layout whose pairs of the bits of `sfb` and `lsb` are of that kind. */
function layoutOf(name, sfb, lsb, options = {}) {
	const next = { sfb: 0, lsb: 0, none: 0 };
	const rows = { Space: [' ', ' ', null, null] };
	const put = (code, char) => (rows[code] = [char, char.toUpperCase(), null, null]);
	PAIRS.forEach((pair, i) => {
		const kind = sfb & (1 << i) ? 'sfb' : lsb & (1 << i) ? 'lsb' : 'none';
		SLOTS[kind][next[kind]++].split(' ').forEach((code, j) => put(code, pair[j]));
	});
	const free = KEYS.filter((code) => !rows[code]);
	if (options.reversed) free.reverse();
	Array.from('klmnopqrstuvwxyz')
		.filter((char) => char !== options.without)
		.forEach((char, i) => put(free[i], char));
	return { id: name.toLowerCase().replace(/ /g, '_'), name, rows, origin: 'user' };
}

/** A corpus of the pairs at these counts, filled to `total` with a doubled letter. */
function corpusOf(id, counts, total) {
	const chars = { ' ': 50 };
	Array.from('abcdefghijklmnopqrstuvwxyz').forEach((char, i) => (chars[char] = 100 + 7 * i));
	const bigrams = Object.fromEntries(PAIRS.map((pair, i) => [pair, counts[i]]));
	bigrams.zz = total - counts.reduce((sum, n) => sum + n, 0);
	return { id, title: id, tables: { chars, bigrams, trigrams: { zzz: 100 } } };
}

// The main group: [name, SFB %, LSB %, x px, y px, layer, the layouts beating it].
const MAIN = [
	['Main F1', 2, 12, 612, 225.5, 1, []],
	['Main F2', 4, 3, 542.5, 47.75, 1, []],
	['Main F3', 9, 2, 368.75, 28, 1, []],
	['Main B1', 5, 8, 507.75, 146.5, 2, ['Main F2']],
	['Main B2', 10, 4, 334, 67.5, 2, ['Main F2', 'Main F3']],
	['Main B4', 8, 18, 403.5, 344, 3, ['Main F1', 'Main F2', 'Main B1']],
	['Main T1', 18, 8, 56, 146.5, 3, ['Main F2', 'Main F3', 'Main B1', 'Main B2']],
	['Main T2', 18, 8, 56, 146.5, 3, ['Main F2', 'Main F3', 'Main B1', 'Main B2']]
];
const DESIGN = new Map(MAIN.map((entry) => [entry[0], entry]));
// SFB + LSB = 31 % for each: none beats another.
const FRONT = Array.from({ length: 14 }, (_, i) => [`Front ${10 + i}`, i, 31 - i]);
const LAYOUTS = MAIN.map(([name, sfb, lsb]) =>
	layoutOf(name, sfb, lsb, { reversed: name === 'Main T2' })
)
	.concat(FRONT.map(([name, sfb, lsb]) => layoutOf(name, sfb, lsb)))
	.concat([
		layoutOf('Main lacking', 1, 2, { without: 'q' }),
		layoutOf('Edge low', 0, 3),
		layoutOf('Edge middle', 2, 1),
		layoutOf('Edge high', 3, 0),
		layoutOf('Sample 1', 4, 1),
		layoutOf('Sample 2', 5, 2),
		layoutOf('Sample 3', 6, 1),
		layoutOf('Sample 4', 12, 0),
		layoutOf('Outside', 0, 0)
	]);
const idOf = (name) => name.toLowerCase().replace(/ /g, '_');

const SFB = 'Same finger twice (SFB)';
const LSB = 'Lateral stretches (LSB)';
// The strings tie a number to its noun by a no-break space: compared as a space.
const plain = (words) => words.replace(/\u00a0/g, ' ');
const percent = (value) => `${value.toFixed(2)}%`;

const attributes = (node) =>
	Object.fromEntries(node.attributes.map(({ name, value }) => [name, value]));
const numbers = (node, ...names) => names.map((name) => Number(node.getAttribute(name)));

/** Asserts lists of numbers equal but for rounding. */
function close(actual, expected, what) {
	assert.equal(actual.length, expected.length, `${what}: ${actual.length} values`);
	actual.forEach((value, i) =>
		assert.ok(
			Math.abs(value - expected[i]) < 1e-6,
			`${what}[${i}]: ${value} instead of ${expected[i]}`
		)
	);
}

/** A table's rows, each cell as « tag.class[scope] text ». */
const tableOf = (table) =>
	table
		.querySelectorAll('tr')
		.map((row) =>
			row.children.map(
				(cell) =>
					cell.localName +
					(cell.hasAttribute('class') ? `.${cell.className}` : '') +
					(cell.scope ? `[${cell.scope}]` : '') +
					` ${plain(cell.textContent)}`
			)
		);

/** The page on its Pareto tab (SFB against LSB), with what a test reads of it. */
async function openPareto() {
	const page = await mount({
		saved: {
			tab: 'pareto',
			selected: LAYOUTS.map((layout) => layout.id),
			pareto: { x: 'sfb', y: 'lsb', frontOnly: false }
		},
		host: {
			layouts: LAYOUTS,
			corpora: [
				corpusOf('whole', [1, 2, 4, 8, 16], 100),
				// 139 and 66 of 139: a point at the very middle of the drawing.
				corpusOf('middle', [66, 73, 5, 5, 5], 200),
				// A curve sampled exactly at its lowest and highest values, 40 and 56.
				corpusOf('ends', [3.741651137492834, 8, 40, 16, 1], 100)
			]
		}
	});
	let results = [];
	page.comparer.onResults((list) => (results = list));
	return Object.assign(page, {
		engine: read('LAYOUT_ANALYSIS'),
		words: (id) => plain(page.text(id)),
		svg: (selector) => page.all(`#la-pareto-chart ${selector}`),
		spread: (selector) => page.all(`#la-pareto-spread ${selector}`),
		filter: (name) => page.choose('la-row-name', name),
		/** The complete results of a group, in the ranking's order. */
		ranked: (prefix) => results.filter((r) => !r.incomplete && r.layout.name.startsWith(prefix)),
		async frame(main, comparison) {
			await page.choose('la-frame-main', idOf(main));
			await page.choose('la-frame-comp', idOf(comparison));
		}
	});
}

/** The main group shown, one of it detailed and another compared: its names by rank. */
async function openMain() {
	const page = await openPareto();
	await page.filter('main');
	await page.frame('Main B1', 'Main B2');
	page.rank = page.ranked('Main').map((r) => r.layout.name);
	assert.equal(page.rank.length, MAIN.length);
	return page;
}

module.exports = {
	MAIN,
	DESIGN,
	SFB,
	LSB,
	percent,
	attributes,
	numbers,
	close,
	tableOf,
	layoutOf,
	corpusOf,
	openMain
};
