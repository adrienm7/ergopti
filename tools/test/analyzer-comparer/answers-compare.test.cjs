// tools/test/analyzer-comparer/answers-compare.test.cjs

/**
 * ==============================================================================
 * MODULE: Answers of the Comparing Views
 * DESCRIPTION:
 * The block of the face to face and of the views that name the best layout on
 * one measure: its title, note, figure, unit and drawing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	say,
	T,
	percent,
	metricName,
	result,
	pageOf,
	answerOf,
	answered,
	columns,
	layoutHead,
	whole,
	one
} = require('./answers-page.cjs');

// =============================
// ======= Face to face ========
// =============================

function faceToFace() {
	const a = result('A', 120);
	const b = result('B', 95);
	/** The duel of A and B with these verdicts. */
	const duel = (verdicts) => {
		const page = pageOf(
			[a, b],
			{
				differences: (x, y) => {
					assert.deepEqual([x, y], [a, b]);
					return verdicts.map((verdict) => ({ verdict }));
				}
			},
			{ details: 'a', versus: 'b' }
		);
		return answered(page, 'duel');
	};
	const wins = (name) => say('wins', { a: name });
	const expected = (title, k, n, points) => ({
		title: say(title, { a: 'A', b: 'B', k: whole(k), n: whole(n) }),
		figure: one(120),
		unit: `A · B ${one(95)}`,
		draw: {
			kind: 'donut',
			label: say('duel_chart'),
			head: layoutHead(say('duel_chart')),
			valuesLabel: 'common.chart_values',
			points,
			written: points.map(([, value]) => whole(value)),
			share: percent(25, 0)
		}
	});

	// A measure without a verdict is not scored; the parts are the largest first.
	assert.deepEqual(
		duel(['worse', 'better', 'none', 'same', 'worse', 'same', 'worse']),
		expected('duel', 1, 6, [
			[wins('B'), 3],
			[say('same'), 2],
			[wins('A'), 1]
		])
	);
	// As many wins each is level; a part of nothing is left out.
	assert.deepEqual(
		duel(['better', 'worse']),
		expected('duel_level', 1, 2, [
			[wins('A'), 1],
			[wins('B'), 1]
		])
	);

	const nobody = pageOf([a, b], {}, { details: 'a', versus: null });
	assert.deepEqual(answerOf(nobody, 'duel'), { title: T('frame.diff_title_none') });
}

// ==================================
// ======= Best on a measure ========
// ==================================

function bestOnMeasure() {
	const of = (name, id, value, more) => result(name, 1, { metrics: { [id]: value }, ...more });
	const better = (way) => {
		const words = T(`analysers.better.${way}`);
		return `${words.charAt(0).toUpperCase()}${words.slice(1)}.`;
	};
	/** The answer of a view whose best is first of these drawn values. */
	const expected = (id, way, points, title) => ({
		title: say(title, {
			metric: metricName(id),
			a: points[0][0],
			b: title === 'near_on' ? points[1][0] : ''
		}),
		note: better(way),
		figure: `${id}=${points[0][1]}`,
		unit: points[0][0],
		draw: columns(metricName(id), layoutHead(metricName(id)), points, (v) => `${id}=${v}`, {
			every: true
		})
	});
	const lower = [
		['A', 2],
		['C', 5],
		['B', 8]
	];
	const higher = [...lower].reverse();

	// Each themed view answers with its own measure.
	for (const [view, id] of [
		['fingers', 'finger_imbalance'],
		['bigrams', 'sfb'],
		['trigrams', 'redirect'],
		['rows', 'distance'],
		['misc', 'simplicity'],
		['heatmaps', 'home_row']
	]) {
		const results = [of('B', id, 8), of('A', id, 2), of('C', id, 5), of('No', id, NaN)];
		for (const [way, points] of [
			['lower', lower],
			['higher', higher]
		]) {
			const page = pageOf(results, { better: (got) => (got === id ? way : 'unknown') });
			assert.deepEqual(
				answered(page, view),
				expected(id, way, points, 'best_on'),
				`${view}, ${way}`
			);
		}
	}

	const close = [of('A', 'sfb', 100), of('B', 'sfb', 100.5)];
	assert.deepEqual(
		answered(pageOf(close), 'bigrams'),
		expected(
			'sfb',
			'lower',
			[
				['A', 100],
				['B', 100.5]
			],
			'near_on'
		)
	);

	// A layout that cannot type the text costs nothing: it is left out, unless
	// all are so. The boards side by side are drawn as chosen.
	const half = [of('Half', 'sfb', 0, { incomplete: true }), of('A', 'sfb', 4)];
	assert.equal(answerOf(pageOf(half), 'bigrams').unit, 'A');
	const allHalf = [half[0], of('Half2', 'sfb', 1, { incomplete: true })];
	assert.equal(answerOf(pageOf(allHalf), 'bigrams').unit, 'Half');
	const boards = [of('Shown', 'home_row', 7)];
	assert.equal(answerOf(pageOf(half, { boards: () => boards }), 'heatmaps').unit, 'Shown');

	// With no value to compare, the view answers with the ranking.
	const unmeasured = [of('A', 'sfb', NaN), of('B', 'sfb', undefined)];
	assert.equal(
		answerOf(pageOf(unmeasured), 'bigrams').title,
		say('near', { a: 'A', b: 'B', n: whole(2) })
	);
}

for (const check of [faceToFace, bestOnMeasure]) check();
console.log('comparer answers: the comparing views state their title, figure and drawing');
