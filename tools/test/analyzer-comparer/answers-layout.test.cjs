// tools/test/analyzer-comparer/answers-layout.test.cjs

/**
 * ==============================================================================
 * MODULE: Answers of the Views of One Layout
 * DESCRIPTION:
 * The block that opens each view of the layout in detail: its title, note,
 * figure, unit and drawing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	say,
	T,
	metricName,
	result,
	pageOf,
	answerOf,
	answered,
	columns,
	layoutHead,
	whole,
	one,
	share
} = require('./answers-page.cjs');

// ===========================
// ======= One layout ========
// ===========================

function place() {
	const names = ['A', 'B', 'C', 'D', 'E'];
	const ranked = names.map((name, i) => result(name, 140 - 10 * i, { rank: i + 1 }));
	const score = T('table.score');
	const detailsOf = (results, id, standing = {}) =>
		answered(pageOf(results, { standing: () => standing }, { details: id }), 'details');
	const drawn = (points) =>
		columns(score, layoutHead(score), points, one, { every: true, axis: whole(7) });

	// Its mark beside the best, the middle one and QWERTY.
	assert.deepEqual(detailsOf(ranked, 'e'), {
		title: say('place', { a: 'E', rank: whole(5), n: whole(5) }),
		note: '',
		figure: one(100),
		unit: say('score_unit', { a: 'E' }),
		draw: drawn([
			['E', 100],
			['A', 140],
			['C', 120],
			['QWERTY', 100]
		])
	});

	// The layout in detail is not repeated when it is the best or the middle one.
	for (const [id, points] of [
		['a', ['A', 'C', 'QWERTY']],
		['c', ['C', 'A', 'QWERTY']],
		// An unknown choice falls back to the first of the ranking.
		['gone', ['A', 'C', 'QWERTY']]
	])
		assert.deepEqual(
			detailsOf(ranked, id).draw.points.map(([name]) => name),
			points,
			id
		);

	// A compared QWERTY keeps its own mark; a mark below zero draws none.
	const withQwerty = [
		result('A', 140, { rank: 1 }),
		result('QWERTY', 101, { rank: 2 }),
		result('C', -3, { rank: 3 })
	];
	assert.deepEqual(detailsOf(withQwerty, 'c').draw.points, [
		['C', 0],
		['A', 140],
		['QWERTY', 101]
	]);

	// The strong point is the measure where it beats the largest share of the
	// others; a measure nobody else has does not count.
	const standing = {
		empty: { beats: 5, others: 0 },
		wide: { beats: 3, others: 10 },
		best: { beats: 2, others: 4 },
		weak: { beats: 1, others: 10 }
	};
	assert.equal(detailsOf(ranked, 'b', standing).note, say('strong', { metric: 'M(best)' }));
	assert.equal(detailsOf(ranked, 'b', { wide: { beats: 0, others: 4 } }).note, '');
}

function fingers() {
	const own = result('Own', 1, {
		fingerShares: { pinky: 10, index: 45, thumb: 45, ring: 20 },
		idealLoad: { pinky: 8, index: 40, thumb: 30, ring: 22 }
	});
	const name = (id) => T(`finger.${id}`);
	// The busiest finger; of two as busy, the first one.
	assert.deepEqual(answered(pageOf([own]), 'load'), {
		title: say('finger', { a: 'Own', finger: name('index') }),
		figure: share(45),
		unit: say('finger_unit'),
		draw: columns(
			T('details.fingers'),
			[say('finger_head'), T('details.share_mark')],
			[
				[name('pinky'), 10],
				[name('index'), 45],
				[name('thumb'), 45],
				[name('ring'), 20]
			],
			share,
			{ target: { name: T('details.ideal_mark'), values: [8, 40, 30, 22] } }
		)
	});
}

function shares() {
	const classes = {
		hand_change: 40,
		roll_in: 25,
		roll_out: 15,
		sfb: 3,
		lsb: 4,
		scissors: 1,
		repeat: 2
	};
	const layers = { modifier_usage: 9, altgr_usage: 12, dead_key_usage: 5 };
	const other = result('Other', 2, { metrics: { sfb: 50 } });
	const own = result('Own', 1, { metrics: { ...classes, ...layers, unlisted: 99 } });
	const page = pageOf([other, own], {}, { details: 'own' });
	const metricHead = [T('details.metric_column'), 'Own'];
	const named = (ids, values) => ids.map((id) => [metricName(id), values[id]]);

	assert.deepEqual(answered(page, 'chains'), {
		title: say('chain', { a: 'Own', v: share(3) }),
		figure: share(3),
		unit: 'M(sfb)',
		draw: columns(
			T('classes.bigrams'),
			metricHead,
			named(['hand_change', 'roll_in', 'roll_out', 'lsb', 'sfb', 'repeat', 'scissors'], classes),
			share,
			{ every: true }
		)
	});
	assert.deepEqual(answered(page, 'typing'), {
		title: say('layers', { a: 'Own', v: share(9) }),
		figure: share(9),
		unit: 'M(modifier_usage)',
		draw: columns(
			T('layers.title'),
			metricHead,
			named(['altgr_usage', 'modifier_usage', 'dead_key_usage'], layers),
			share,
			{ every: true }
		)
	});
}

function hardestWords() {
	const own = result('Own', 1);
	for (const efforts of [null, { words: [], unsupported: [] }])
		assert.deepEqual(answerOf(pageOf([own], { words: () => efforts }), 'trace'), {
			title: say('follow')
		});

	const words = Array.from({ length: 9 }, (_, i) => ({ word: `w${i}`, effort: 20 - i }));
	const page = pageOf([own], {
		words: () => ({ words, mean: 7.5, unsupported: ['x', 'y'] })
	});
	const points = T('unit.points');
	assert.deepEqual(answered(page, 'trace'), {
		title: say('word', { a: 'Own', word: 'w0' }),
		note: T('words.mean', { mean: one(7.5), words: whole(9), unsupported: whole(2) }),
		figure: one(20),
		unit: points,
		draw: columns(
			T('words.hardest'),
			[T('words.word'), points],
			words.slice(0, 8).map(({ word, effort }) => [word, effort]),
			one,
			{ every: true }
		)
	});
}

function measuresBeaten() {
	const own = result('Own', 100, { rank: 1 });
	// Nine measures, beating 0 to 80 % of the others, out of order.
	const beats = [3, 8, 0, 5, 6, 1, 7, 2, 4];
	const standing = Object.fromEntries(beats.map((n) => [`m${n}`, { beats: n, others: 10 }]));
	standing.alone = { beats: 0, others: 0 };
	const page = pageOf([own], { standing: () => standing });
	// Half is not « more than half ».
	assert.deepEqual(answered(page, 'figures'), {
		title: say('half', { a: 'Own', k: whole(3), n: whole(9) }),
		draw: columns(
			say('half_chart'),
			[T('details.metric_column'), say('half_chart')],
			[8, 7, 6, 5, 4, 3, 2, 1].map((n) => [`M(m${n})`, n * 10]),
			share,
			{ every: true }
		)
	});

	// With no other layout to beat, the view answers with the layout's place.
	const solo = pageOf([own], { standing: () => ({ alone: { beats: 0, others: 0 } }) });
	assert.equal(
		answerOf(solo, 'figures').title,
		say('place', { a: 'Own', rank: whole(1), n: whole(1) })
	);
}

function ownMeasures() {
	const own = result('Own', 1);
	assert.deepEqual(answerOf(pageOf([own], { own: () => [] }), 'custom'), {
		title: T('user_metrics.title')
	});
	const values = Array.from({ length: 9 }, (_, i) => ({
		name: `U${i}`,
		value: 30 - i,
		text: `${30 - i} %`
	}));
	assert.deepEqual(answered(pageOf([own], { own: () => values }), 'custom'), {
		title: say('custom', { metric: 'U0', a: 'Own', v: '30 %' }),
		draw: columns(
			T('user_metrics.title'),
			[T('details.metric_column'), 'Own'],
			values.slice(0, 8).map(({ name, value }) => [name, value]),
			share,
			{ every: true }
		)
	});
}

for (const check of [place, fingers, shares, hardestWords, measuresBeaten, ownMeasures]) check();
console.log('comparer answers: the views of one layout state their title, figure and drawing');
