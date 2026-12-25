// tools/test/analyzer-comparer/movement-matrix.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Key Pair Matrix
 * DESCRIPTION:
 * The matrix of key pairs by share and by points, its legend, its sortable
 * table, and the texts at the edges: no pair, no word table, a pair worth no
 * point, more keys than the matrix shows.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	NBSP,
	say,
	metric,
	num,
	plus,
	points,
	col,
	row,
	td,
	grid,
	bars,
	run
} = require('./movement-helpers.cjs');

// What a pair's cell looks like: by share, or by the sign of its points.
const byCount = () => ['count', ''];
const bySign = (v) => (v > 0 ? ['gain', '+'] : v < 0 ? ['loss', '−'] : ['zero', '']);

/** What a key of a layout types alone, as the tables name it. */
function keyName(s, id, code) {
	if (code === 'Space') return '␣';
	const [base] = s.last.layouts.get(id).rows[code] || [];
	return typeof base === 'string' ? base : code;
}

/** A pair's sentence, for its cell's tooltip and assistive technology. */
function pairText(s, id, pair) {
	return say('matrix.cell', {
		first: keyName(s, id, pair.keys[0]),
		second: keyName(s, id, pair.keys[1]),
		share: num(pair.share, 2),
		count: num(pair.count, 0),
		events: pair.events.map(metric).join(', '),
		points: plus(pair.points, 2)
	});
}

/** The matrix as the reader sees it, against the engine's pairs. */
function matrixIs(s, id, value, look) {
	const { $, engine, text } = s;
	const { keys, pairs } = engine('bigramMatrix', id);
	const busiest = keys.slice(0, 32);
	assert.equal(
		text('la-matrix-caption'),
		say('matrix.caption', { keys: busiest.length, all: keys.length })
	);
	const at = new Map(pairs.map((pair) => [pair.keys.join(), pair]));
	const inside = pairs.filter((pair) => pair.keys.every((code) => busiest.includes(code)));
	const most = inside.reduce((max, pair) => Math.max(max, Math.abs(value(pair))), 0);
	const { head, body } = grid($('la-matrix'));
	assert.deepEqual(head, [['td ', ...busiest.map((c) => `th[col].la-keys ${keyName(s, id, c)}`)]]);
	assert.deepEqual(
		body,
		busiest.map((first) => [
			`th[row].la-keys ${keyName(s, id, first)}`,
			...busiest.map((second) => {
				const pair = at.get([first, second].join());
				if (!pair) return 'td.la-cell ';
				const [kind, mark] = look(value(pair));
				return `td.la-cell la-cell-${kind} ${mark}${pairText(s, id, pair)}`;
			})
		])
	);
	for (const [y, line] of $('la-matrix').children[1].children.entries())
		for (const [x, node] of line.children.slice(1).entries()) {
			const pair = at.get([busiest[y], busiest[x]].join());
			assert.equal(node.title || '', pair ? pairText(s, id, pair) : '');
			const spoken = node.querySelector('.la-sr-only');
			assert.equal(spoken ? spoken.textContent : '', pair ? pairText(s, id, pair) : '');
			assert.equal(
				node.style.getPropertyValue('--la-share'),
				pair ? `${most > 0 ? Math.round((Math.abs(value(pair)) / most) * 100) : 0}%` : ''
			);
		}
	return most;
}

/** The matrix's legend, each part as one line. */
function legend(s) {
	return s
		.$('la-matrix-legend')
		.childNodes.map((node) =>
			node.nodeType === 3 ? node.data : `${node.localName}.${node.className} ${node.textContent}`
		);
}

/** The matrix by share and by points, then every pair in the sortable table. */
async function matrixCase(s) {
	const { choose, shown } = s;
	await shown('personal');
	const most = matrixIs(s, 'personal', (pair) => pair.share, byCount);
	assert.deepEqual(legend(s), [
		'0.00%',
		'span.la-heat-ramp ',
		`${num(most, 2)}%`,
		`small.la-muted ${say('heat.scale', { metric: say('matrix.by_count') })}`
	]);
	await choose('la-matrix-by', 'points');
	const widest = matrixIs(s, 'personal', (pair) => pair.points, bySign);
	assert.deepEqual(legend(s), [
		'span.la-heat-key + Points gained',
		'span.la-heat-key − Points lost',
		`small.la-muted ± ${points(num(widest, 2))}`
	]);
	assert.deepEqual(
		s.all('#la-matrix-legend .la-swatch').map((node) => node.className),
		['la-swatch la-swatch-less', 'la-swatch la-swatch-more']
	);
	await choose('la-matrix-by', 'count');
}

/** Each header sorts its own column: a number from the most, a text from A. */
async function pairsCase(s) {
	const { $, engine, press, text } = s;
	const { pairs } = engine('bigramMatrix', 'personal');
	assert.ok(pairs.length > 100);
	const kept = pairs.slice(0, 100);
	assert.equal(
		text('la-matrix-count'),
		say('matrix.table_count', { shown: 100, total: pairs.length })
	);
	const columns = [
		['matrix.first', (pair) => keyName(s, 'personal', pair.keys[0]), 'ascending'],
		['matrix.second', (pair) => keyName(s, 'personal', pair.keys[1]), 'ascending'],
		['worst.count', (pair) => pair.count, 'descending'],
		['worst.share', (pair) => pair.share, 'descending'],
		['matrix.events', (pair) => pair.events.map(metric).join(', '), 'ascending'],
		['matrix.points', (pair) => pair.points, 'descending']
	];
	const line = (pair) => [
		`td.la-keys ${keyName(s, 'personal', pair.keys[0])}`,
		`td.la-keys ${keyName(s, 'personal', pair.keys[1])}`,
		td(`${num(pair.count, 0)}${NBSP}times`),
		td(`${num(pair.share, 2)}%`),
		td(pair.events.map(metric).join(', ')),
		td(points(plus(pair.points, 2)))
	];
	const heads = () => $('la-matrix-pairs').children[0].children[0].children;
	const sorts = () => heads().map((th) => th.getAttribute('aria-sort'));
	const check = (index, direction) => {
		const { head, body } = grid($('la-matrix-pairs'));
		assert.deepEqual(head, [columns.map(([key]) => `th[col].la-sortable ${say(key)}`)]);
		assert.deepEqual(
			sorts(),
			columns.map((_, i) => (i === index ? direction : null))
		);
		const read = columns[index][1];
		const turn = direction === 'ascending' ? 1 : -1;
		const order = (a, b) =>
			typeof read(a) === 'string' ? read(a).localeCompare(read(b), 'en') : read(a) - read(b);
		assert.deepEqual(body, kept.toSorted((a, b) => turn * order(a, b)).map(line));
	};
	check(2, 'descending');
	for (const [index, [, , first]] of columns.entries()) {
		if (index === 2) continue;
		await press(heads()[index].querySelector('button'));
		check(index, first);
	}
	await press(heads()[2].querySelector('button'));
	check(2, 'descending');
	await press(heads()[2].querySelector('button'));
	check(2, 'ascending');
}

/** A text without a pair, one hand change, no word table, and pairs beyond the 32 busiest keys. */
async function edgeCorporaCase(s) {
	const { $, choose, openView, shown, text } = s;
	await shown('twin');
	await openView('load');
	await choose('la-corpus', 'lone');
	// « q » alone: one finger moves and bears the whole load, over any ideal.
	for (const id of ['la-travel', 'la-fingers'])
		assert.deepEqual(
			bars($(id))
				.filter(([, , width]) => width > 0)
				.map(([label, , width]) => [label, width]),
			[['Left pinky', 100]]
		);
	await openView('trace');
	assert.deepEqual([$('la-words-none').hidden, $('la-words-body').hidden], [false, true]);
	await openView('chains');
	assert.deepEqual(legend(s).slice(0, 3), ['0.00%', 'span.la-heat-ramp ', '0.00%']);
	assert.equal(text('la-matrix-count'), say('matrix.table_count', { shown: 0, total: 0 }));
	assert.deepEqual(grid($('la-matrix')), { head: [['td ']], body: [] });

	await choose('la-corpus', 'calm');
	await choose('la-matrix-by', 'points');
	assert.equal(
		matrixIs(s, 'twin', (pair) => pair.points, bySign),
		0
	);
	assert.equal(s.all('#la-matrix .la-cell-zero').length, 1);
	await openView('trace');
	// « fj » rests on the home keys: no effort, so nothing it comes from.
	const [ed, fj] = grid($('la-words')).body;
	assert.equal(ed[0], 'td.la-keys ed');
	assert.ok(ed[3].endsWith(`${NBSP}points`));
	assert.deepEqual(fj, ['td.la-keys fj', td(`3${NBSP}times`), td(points('0.0')), td('')]);

	await choose('la-corpus', 'rare');
	assert.deepEqual([$('la-words-none').hidden, $('la-words-body').hidden], [false, true]);
	await openView('chains');
	assert.equal(
		matrixIs(s, 'twin', (pair) => pair.points, bySign),
		0
	);
	assert.equal(text('la-matrix-caption'), say('matrix.caption', { keys: 32, all: 35 }));
	// The costly pairs hold a key out of the matrix: its scale ignores them.
	assert.equal(legend(s)[2], `small.la-muted ± ${points('0.00')}`);
	assert.equal(grid($('la-matrix-pairs')).body.length, 19);
	await choose('la-matrix-by', 'count');
}

run('chains', [matrixCase, pairsCase, edgeCorporaCase]);
