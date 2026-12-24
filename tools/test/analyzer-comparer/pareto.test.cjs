// tools/test/analyzer-comparer/pareto.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Pareto Tab Test
 * DESCRIPTION:
 * Reads the Pareto tab as a visitor does: its summary, its scatter plot, the
 * spread of the horizontal value with its quantiles, and its table.
 *
 * FEATURES & RATIONALE:
 * 1. The layouts are built for exact values: each pair of letters of the corpus
 *    is a same-finger pair, a lateral stretch or a hand change of a layout, so
 *    every SFB and LSB is a whole percentage chosen here.
 * 2. The values run from 2 to 18 %, a range whose pixels are exact numbers, so
 *    each mark's place is a literal and not a second copy of the scale.
 * 3. The marks and the density are read from the page's results and the engine.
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

/** The points of a path « M x y L x y … ». */
const pointsOf = (path) =>
	path
		.replace(/ ?Z$/, '')
		.split(/ ?[ML] /)
		.slice(1)
		.map((pair) => pair.split(' ').map(Number));

async function main() {
	const page = await mount({
		saved: {
			tab: 'pareto',
			selected: LAYOUTS.map((layout) => layout.id),
			details: null,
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
	const E = read('LAYOUT_ANALYSIS');
	const { $, all, choose, press } = page;
	const text = (id) => plain(page.text(id));
	let results = [];
	page.comparer.onResults((list) => (results = list));
	const svg = (selector) => all(`#la-pareto-chart ${selector}`);
	const spread = (selector) => all(`#la-pareto-spread ${selector}`);
	const filter = (name) => choose('la-row-name', name);
	const ranked = (prefix) =>
		results.filter((r) => !r.incomplete && r.layout.name.startsWith(prefix));

	// ------ The main group, the detailed layout and the comparison among it ------

	await filter('main');
	await choose('la-frame-main', 'main_b1');
	await choose('la-frame-comp', 'main_b2');
	const rank = ranked('Main').map((r) => r.layout.name);
	assert.equal(rank.length, 8);
	assert.equal(
		text('la-pareto-summary'),
		`On the frontier: 3 of 8 complete layouts, on ${SFB} and ${LSB}. Incomplete layouts left out: 1.`
	);

	// The choices: every value with a better way, the other axis's left out.
	const offered = ['mark'].concat(
		Object.keys(E.METRICS).filter((id) => E.METRICS[id].better !== 'none')
	);
	const values = (id) => $(id).options.map((option) => option.value);
	assert.deepEqual(values('la-pareto-x'), offered);
	assert.deepEqual(
		values('la-pareto-y'),
		offered.filter((id) => id !== 'sfb')
	);
	assert.equal($('la-pareto-x').options[0].textContent, 'Global score');
	assert.equal($('la-pareto-x').selectedOptions[0].textContent, SFB);
	assert.equal($('la-pareto-y').selectedOptions[0].textContent, LSB);
	assert.equal($('la-pareto-front').checked, false);

	// The chart: one drawing, its axes, titles and ends.
	assert.equal($('la-pareto-chart').children.length, 1);
	const drawing = $('la-pareto-chart').firstElementChild;
	assert.equal(drawing.namespaceURI, 'http://www.w3.org/2000/svg');
	assert.deepEqual(attributes(drawing), {
		viewBox: '0 0 640 400',
		class: 'la-pareto-svg',
		role: 'img',
		'aria-labelledby': 'la-pareto-chart-label la-pareto-summary'
	});
	assert.deepEqual(svg('line').map(attributes), [
		{ x1: '56', y1: '344', x2: '612', y2: '344', class: 'la-pareto-axis' },
		{ x1: '56', y1: '344', x2: '56', y2: '28', class: 'la-pareto-axis' }
	]);
	assert.deepEqual(
		svg('.la-pareto-axis-title').map((node) => [node.textContent, attributes(node)]),
		[
			[
				`${SFB} (better →)`,
				{ x: '334', y: '386', class: 'la-pareto-axis-title', 'text-anchor': 'middle' }
			],
			[
				`${LSB} (better →)`,
				{
					x: '14',
					y: '186',
					class: 'la-pareto-axis-title',
					'text-anchor': 'middle',
					transform: 'rotate(-90 14 186)'
				}
			]
		]
	);
	const tick = (x, y, anchor) => ({ x, y, class: 'la-pareto-tick', 'text-anchor': anchor });
	assert.deepEqual(
		svg('.la-pareto-tick').map((node) => [node.textContent, attributes(node)]),
		[
			['2.00%', tick('612', '362', 'middle')],
			['18.00%', tick('56', '362', 'middle')],
			['2.00%', tick('50', '32', 'end')],
			['18.00%', tick('50', '348', 'end')]
		]
	);

	// The frontier, from left to right, in steps.
	assert.deepEqual(svg('path').map(attributes), [
		{ d: 'M368.75 28 H542.5 V47.75 H612 V225.5', class: 'la-pareto-front-line' }
	]);

	// The points: the beaten ones under the frontier's, each group by rank.
	const onFront = (name) => DESIGN.get(name)[5] === 1;
	const drawn = rank
		.filter((name) => !onFront(name))
		.concat(rank.filter(onFront))
		.map((name) => {
			const [, , , x, y] = DESIGN.get(name);
			return {
				cx: String(x),
				cy: String(y),
				r: onFront(name) ? '5' : '3.5',
				class: onFront(name) ? 'la-pareto-point la-pareto-point-front' : 'la-pareto-point'
			};
		});
	assert.deepEqual(svg('.la-pareto-point').map(attributes), drawn);
	assert.deepEqual(
		svg('.la-pareto-label').map((node) => [node.textContent, attributes(node)]),
		rank.filter(onFront).map((name) => {
			const [, , , x, y] = DESIGN.get(name);
			return [
				name,
				{ x: String(x - 9), y: String(y - 8), class: 'la-pareto-label', 'text-anchor': 'end' }
			];
		})
	);
	// The detailed layout ringed, the comparison squared, over everything.
	assert.deepEqual(drawing.children.slice(-2).map(attributes), [
		{ cx: '507.75', cy: '146.5', r: '9', class: 'la-pareto-ring' },
		{ x: '327', y: '60.5', width: '14', height: '14', class: 'la-pareto-versus' }
	]);

	// ------ The spread of the horizontal value ------

	assert.equal(text('la-pareto-spread-label'), `Where the layout stands on ${SFB}`);
	assert.equal(
		text('la-pareto-spread-text'),
		'Main B1: 5.00%, better than 5 of the other 7 layouts. Main B2: 10.00% (Principal − Comparison: -5.00%).'
	);
	assert.equal($('la-pareto-spread').children.length, 1);
	assert.deepEqual(attributes($('la-pareto-spread').firstElementChild), {
		viewBox: '0 0 640 112',
		class: 'la-pareto-svg',
		role: 'img',
		'aria-labelledby': 'la-pareto-spread-label la-pareto-spread-text'
	});
	const [density, strip] = $('la-pareto-spread').firstElementChild.children;
	assert.deepEqual(attributes(density), { 'aria-hidden': 'true' });
	assert.deepEqual(attributes(strip), { transform: 'translate(0 44)' });
	assert.deepEqual(attributes(strip.firstElementChild), {
		x1: '56',
		y1: '28',
		x2: '612',
		y2: '28',
		class: 'la-pareto-axis'
	});
	assert.deepEqual(
		spread('.la-pareto-spread-tick').map(attributes),
		rank.map((name) => {
			const x = String(DESIGN.get(name)[3]);
			return { x1: x, x2: x, y1: '20', y2: '36', class: 'la-pareto-spread-tick' };
		})
	);
	// 2, 4, 5, 8, 9, 10, 18, 18: the inner quantiles 3.4, 4.75, 8.5, 12 and 18.
	const at = [563.35, 516.4375, 386.125, 264.5, 56];
	const marks = spread('.la-pareto-quantile');
	close(
		marks.map((node) => numbers(node, 'x1')[0]),
		at,
		'quantile x1'
	);
	close(
		marks.map((node) => numbers(node, 'x2')[0]),
		at,
		'quantile x2'
	);
	for (const mark of marks) assert.deepEqual(numbers(mark, 'y1', 'y2'), [14, 42]);
	const names = spread('text');
	close(
		names.map((node) => numbers(node, 'x')[0]),
		at,
		'quantile names'
	);
	assert.deepEqual(
		names.map((node) => [
			node.textContent,
			node.getAttribute('y'),
			node.getAttribute('text-anchor'),
			node.getAttribute('class')
		]),
		['P10', 'P25', 'P50', 'P75', 'P90'].map((name, i) => [
			name,
			i % 2 === 0 ? '54' : '66',
			'middle',
			'la-pareto-tick'
		])
	);
	assert.deepEqual(strip.children.slice(-2).map(attributes), [
		{ x: '327', y: '21', width: '14', height: '14', class: 'la-pareto-versus' },
		{ cx: '507.75', cy: '28', r: '8', class: 'la-pareto-ring' }
	]);

	/** The smoothed curve: the engine's samples in the values' range, the peak at the top. */
	const checkDensity = (shownValues, pixels) => {
		const low = Math.min(...shownValues);
		const high = Math.max(...shownValues);
		const inside = E.densityCurve(shownValues, { points: 160 }).points.filter(
			(point) => !(point.x < low) && !(point.x > high)
		);
		const peak = inside.reduce((best, point) => Math.max(best, point.density), 0);
		const [fill, outline] = spread('g[aria-hidden="true"] path');
		assert.equal(fill.getAttribute('class'), 'la-pareto-density-fill');
		assert.equal(outline.getAttribute('class'), 'la-pareto-density');
		const curve = pointsOf(outline.getAttribute('d'));
		assert.match(outline.getAttribute('d'), /^M [\d.]+ [\d.]+( L [\d.]+ [\d.]+)+$/);
		close(
			curve.map(([x]) => x),
			inside.map((point) => pixels(point.x)),
			'curve x'
		);
		// The band's floor is at 42 and its top at 4: the share of the peak reached.
		close(
			curve.map(([, y]) => (42 - y) / 38),
			inside.map((point) => point.density / peak),
			'curve height'
		);
		assert.match(fill.getAttribute('d'), /^M [\d.]+ 42( L [\d.]+ [\d.]+)+ L [\d.]+ 42 Z$/);
		const closed = pointsOf(fill.getAttribute('d'));
		assert.deepEqual(closed.slice(1, -1), curve);
		close([closed[0], closed.at(-1)].flat(), [pixels(low), 42, pixels(high), 42], 'floor');
		return inside;
	};
	const sfbPixels = (value) => 612 - (value - 2) * 34.75;
	checkDensity(
		rank.map((name) => DESIGN.get(name)[1]),
		sfbPixels
	);

	assert.equal(text('la-pareto-quantiles-label'), `Quantiles of ${SFB} among the 8 layouts shown`);
	const quantiles = [
		['th[col] Quantile', 'th[col] Value'],
		['th[row] P0', 'td.la-num 2.00%'],
		['th[row] P10', 'td.la-num 3.40%'],
		['th[row] P25', 'td.la-num 4.75%'],
		['th[row] P50', 'td.la-num 8.50%'],
		['th[row] P75', 'td.la-num 12.00%'],
		['th[row] P90', 'td.la-num 18.00%'],
		['th[row] P100', 'td.la-num 18.00%']
	];
	assert.deepEqual(tableOf($('la-pareto-quantiles')), quantiles);
	assert.deepEqual(
		$('la-pareto-quantiles').children.map((part) => [part.localName, part.children.length]),
		[
			['thead', 1],
			['tbody', 7]
		]
	);

	// ------ The table ------

	const head = [
		'th[col] Layout',
		`th[col] ${SFB}`,
		`th[col] ${LSB}`,
		'th[col] Pareto layer',
		'th[col] Beaten by'
	];
	const beatenBy = (name) => {
		const by = rank.filter((other) => DESIGN.get(name)[6].includes(other));
		return by.length > 3 ? `${by.slice(0, 3).join(', ')} and ${by.length - 3} more` : by.join(', ');
	};
	const rowOf = (name) => {
		const [, sfb, lsb, , , layer] = DESIGN.get(name);
		return [
			`th[row] ${name}`,
			`td.la-num ${percent(sfb)}`,
			`td.la-num ${percent(lsb)}`,
			`td.la-rank ${layer === 1 ? '1 (frontier)' : layer}`,
			`td ${beatenBy(name)}`
		];
	};
	// By layer, then the better SFB first, then the better rank.
	const twins = rank.filter((name) => name.startsWith('Main T'));
	assert.notEqual(ranked('Main T')[0].rank, ranked('Main T')[1].rank);
	const order = ['Main F1', 'Main F2', 'Main F3', 'Main B1', 'Main B2', 'Main B4', ...twins];
	const table = () => $('la-pareto-table');
	assert.deepEqual(tableOf(table()), [head, ...order.map(rowOf)]);
	assert.deepEqual(
		table().children.map((part) => part.localName),
		['thead', 'tbody']
	);
	const classes = () =>
		table()
			.querySelectorAll('tbody tr')
			.map((row) => row.getAttribute('class'));
	assert.deepEqual(classes(), [
		'la-pareto-row-front',
		'la-pareto-row-front',
		'la-pareto-row-front',
		'la-selected',
		'la-versus',
		null,
		null,
		null
	]);
	for (const button of table().querySelectorAll('tbody th button'))
		assert.deepEqual(attributes(button), { class: 'la-chart-name', type: 'button' });

	// The frontier alone, with the detailed layout kept.
	await press('la-pareto-front');
	assert.deepEqual(tableOf(table()), [head, ...order.slice(0, 4).map(rowOf)]);
	assert.equal(page.saved().pareto.frontOnly, true);
	await press('la-pareto-front');
	assert.equal(tableOf(table()).length, 9);

	// A gap above zero carries its sign, no gap has none.
	await choose('la-frame-main', 'main_b2');
	await choose('la-frame-comp', 'main_b1');
	assert.match(text('la-pareto-spread-text'), /\. Main B1: 5\.00% \(.*: \+5\.00%\)\.$/);
	await choose('la-frame-main', 'main_t1');
	await choose('la-frame-comp', 'main_t2');
	// Its twin is as good: neither is beaten by it.
	assert.equal(
		text('la-pareto-spread-text'),
		'Main T1: 18.00%, better than 0 of the other 7 layouts. Main T2: 18.00% (Principal − Comparison: 0.00%).'
	);

	// ------ A value better the higher: the mark, against the same LSB ------

	await choose('la-pareto-x', 'mark');
	const marksOf = ranked('Main').map((r) => r.score.mark);
	const best = Math.max(...marksOf);
	const worst = Math.min(...marksOf);
	assert.deepEqual(
		svg('.la-pareto-tick')
			.slice(0, 2)
			.map((node) => [node.textContent, node.getAttribute('x')]),
		[
			[worst.toFixed(1), '56'],
			[best.toFixed(1), '612']
		]
	);
	assert.equal(text('la-pareto-spread-label'), 'Where the layout stands on Global score');
	const t1 = ranked('Main T1')[0].score.mark;
	assert.ok(
		text('la-pareto-spread-text').startsWith(
			`Main T1: ${t1.toFixed(1)}, better than ${marksOf.filter((mark) => mark < t1).length} of the other 7 layouts.`
		),
		text('la-pareto-spread-text')
	);
	const layers = new Map(
		E.pareto(
			ranked('Main').map((r) => ({ id: r.layout.id, values: [r.score.mark, r.metrics.lsb] })),
			['higher', 'lower']
		).map((entry) => [entry.id, entry.layer])
	);
	assert.ok(new Set(layers.values()).size > 1);
	const byMark = ranked('Main')
		.slice()
		.sort((a, b) => layers.get(a.layout.id) - layers.get(b.layout.id) || a.rank - b.rank);
	assert.deepEqual(
		tableOf(table())
			.slice(1)
			.map((row) => row.slice(0, 2)),
		byMark.map((r) => [`th[row] ${r.layout.name}`, `td.la-num ${r.score.mark.toFixed(1)}`])
	);
	await choose('la-pareto-x', 'sfb');
	await choose('la-pareto-y', 'lsb');

	// ------ Neither chosen layout among those shown ------

	await choose('la-frame-main', 'outside');
	await choose('la-frame-comp', idOf(rank[0]));
	assert.equal(svg('.la-pareto-ring').length, 0);
	assert.equal(svg('.la-pareto-versus').length, 1);
	// The spread then speaks of the best ranked, which is not compared with itself.
	const first = DESIGN.get(rank[0]);
	assert.equal(
		text('la-pareto-spread-text'),
		`${rank[0]}: ${percent(first[1])}, better than ${MAIN.filter((entry) => entry[1] > first[1]).length} of the other 7 layouts.`
	);
	assert.equal(spread('.la-pareto-versus').length, 0);
	assert.deepEqual(
		spread('.la-pareto-ring').map((node) => node.getAttribute('cx')),
		[String(first[3])]
	);

	// ------ A long frontier: the first twelve named, the names kept inside ------

	await filter('front');
	assert.equal(
		text('la-pareto-summary'),
		`On the frontier: 14 of 14 complete layouts, on ${SFB} and ${LSB}.`
	);
	assert.equal(svg('.la-pareto-versus').length, 0);
	const labels = svg('.la-pareto-label');
	const front = ranked('Front');
	assert.deepEqual(
		labels.map((node) => node.textContent),
		front.slice(0, 12).map((r) => r.layout.name)
	);
	const points = svg('.la-pareto-point-front').map((node) => numbers(node, 'cx')[0]);
	labels.forEach((node, i) => {
		const left = points[i] < 320;
		assert.equal(node.getAttribute('text-anchor'), left ? 'start' : 'end');
		close(numbers(node, 'x'), [points[i] + (left ? 9 : -9)], 'label x');
	});
	assert.equal(new Set(labels.map((node) => node.getAttribute('text-anchor'))).size, 2);

	// ------ One layout: a value alone sits in the middle, with no frontier line ------

	await filter('main f2');
	assert.equal(svg('path').length, 0);
	assert.deepEqual(numbers(svg('.la-pareto-point')[0], 'cx', 'cy'), [334, 186]);
	assert.equal(spread('.la-pareto-density-fill')[0].getAttribute('d'), 'M 334 42 L 334 42 Z');

	// ------ A point at the very middle reads rightwards ------

	await choose('la-corpus', 'middle');
	await filter('edge');
	const middle = svg('.la-pareto-label').find((node) => node.textContent === 'Edge middle');
	assert.deepEqual(numbers(middle, 'x'), [329]);
	assert.equal(middle.getAttribute('text-anchor'), 'start');

	// ------ The curve holds the samples that fall on the end values themselves ------

	await choose('la-corpus', 'ends');
	await filter('sample');
	const samples = ranked('Sample').map((r) => r.metrics.sfb);
	const held = checkDensity(samples, (value) => 612 - ((value - 40) * 556) / 16);
	assert.equal(held[0].x, Math.min(...samples));
	assert.equal(held[held.length - 1].x, Math.max(...samples));

	// ------ No layout: every figure is emptied ------

	await filter('no such layout');
	assert.equal(text('la-pareto-summary'), 'Choose a corpus and at least one layout.');
	for (const id of [
		'la-pareto-chart',
		'la-pareto-spread',
		'la-pareto-spread-text',
		'la-pareto-quantiles',
		'la-pareto-quantiles-label',
		'la-pareto-table'
	])
		assert.equal($(id).childNodes.length, 0, `${id} is emptied`);

	// ------ A row's name opens its details ------

	await choose('la-corpus', 'whole');
	await filter('main');
	const row = table()
		.querySelectorAll('button')
		.find((button) => button.textContent === 'Main B4');
	await press(row);
	assert.equal($('la-frame-main').value, 'main_b4');
	assert.equal($('view_details').hidden, false);

	// ------ The frame shows where its two layouts are read ------

	const framed = {
		overview: false,
		table: false,
		analysers: false,
		heatmaps: false,
		pareto: true,
		trace: true,
		details: true
	};
	for (const [view, shown] of Object.entries(framed)) {
		await page.openView(view);
		assert.equal($('la-frame').hidden, !shown, `the frame on ${view}`);
	}
	console.log('comparer Pareto tab: ok');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
