// packages/analysis/analyzer/tests/common/unit/reports/pareto_density.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Pareto And Density Gate
 * DESCRIPTION:
 * pareto() layers points over several values and densityCurve() smooths a
 * distribution with a Gaussian kernel and Silverman's bandwidth.
 *
 * WHAT IS CHECKED:
 * 1. Layers, dominators and directions on small sets, every refusal.
 * 2. Bandwidth for each shape of spread, the sampled range and the densities,
 *    against a brute-force estimate, and every refusal.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const { engine } = loadAnalysis();
const check = createChecks('reports: pareto_density');

const TOLERANCE = 1e-12;
const near = (actual, expected, what) =>
	assert.ok(
		Math.abs(actual - expected) <= Math.abs(expected) * 1e-9 + TOLERANCE,
		`${what}: ${actual} != ${expected}`
	);

// ==================================
// ======= 1/ Pareto ================
// ==================================

const point = (id, ...values) => ({ id, values });

check('pareto: layers, front and dominators in the points order', () => {
	const points = [
		point('a', 1, 1),
		point('b', 2, 2),
		point('c', 0, 3),
		point('d', 1, 1),
		point('e', 3, 3),
		point('f', 1, 2)
	];
	assert.deepEqual(engine.pareto(points, ['lower', 'lower']), [
		{ id: 'a', layer: 1, front: true, dominatedBy: [] },
		{ id: 'b', layer: 3, front: false, dominatedBy: ['a', 'd', 'f'] },
		{ id: 'c', layer: 1, front: true, dominatedBy: [] },
		{ id: 'd', layer: 1, front: true, dominatedBy: [] },
		{ id: 'e', layer: 4, front: false, dominatedBy: ['a', 'b', 'c', 'd', 'f'] },
		{ id: 'f', layer: 2, front: false, dominatedBy: ['a', 'd'] }
	]);
});

check('pareto: « higher » turns a value around', () => {
	const out = engine.pareto([point('a', 1, 1), point('b', 1, 2)], ['lower', 'higher']);
	assert.deepEqual(
		out.map((p) => p.dominatedBy),
		[['b'], []]
	);
});

check('pareto: no point', () => {
	assert.deepEqual(engine.pareto([], ['lower']), []);
});

check('pareto: directions are refused', () => {
	for (const directions of [undefined, 'lower', []])
		assert.throws(() => engine.pareto([], directions), {
			message: 'layout_analysis: pareto needs at least one direction'
		});
	assert.throws(() => engine.pareto([], ['lower', 'best']), {
		message: 'layout_analysis: pareto direction "best" is unknown'
	});
});

check('pareto: points and ids are refused', () => {
	for (const points of [undefined, {}])
		assert.throws(() => engine.pareto(points, ['lower']), {
			message: 'layout_analysis: pareto needs a list of points'
		});
	for (const [points, shown] of [
		[[null], 'null'],
		[[{ values: [1] }], 'undefined'],
		[[{ id: 4, values: [1] }], '4'],
		[[point('a', 1), point('a', 2)], '"a"']
	])
		assert.throws(() => engine.pareto(points, ['lower']), {
			message: `layout_analysis: pareto point ${shown} is not a distinct id`
		});
});

check('pareto: values are refused', () => {
	for (const values of [undefined, 'a', [], [1, 2], [Number.NaN], [Infinity], ['1']])
		assert.throws(() => engine.pareto([{ id: 'p', values }], ['lower']), {
			message: 'layout_analysis: pareto point p needs 1 finite values'
		});
	// One finite value does not excuse the other.
	assert.throws(() => engine.pareto([point('p', 1, Number.NaN)], ['lower', 'lower']), {
		message: 'layout_analysis: pareto point p needs 2 finite values'
	});
});

// ==================================
// ======= 2/ Density ===============
// ==================================

// Silverman's rule of thumb and the documented sampling.
const FACTOR = 0.9;
const IQR_SCALE = 1.34;
const TAIL = 3;
const DEFAULT_POINTS = 64;
const FLAT_SHARE = 0.05;

/** The bandwidth of n values of a given spread. */
const rule = (spread, n) => FACTOR * spread * n ** -0.2;

/** The kernel density at x, by brute force. */
function density(values, h, x) {
	const terms = values.map((v) => Math.exp(-(((x - v) / h) ** 2) / 2));
	return terms.reduce((a, b) => a + b, 0) / (values.length * h * Math.sqrt(2 * Math.PI));
}

check('density: the interquartile range when it is the smaller spread', () => {
	// Sorted 0 1 2 3 4 50: quartiles at places 1.25 and 3.75, that is 1.25 and 3.75.
	const { bandwidth } = engine.densityCurve([4, 50, 0, 2, 1, 3]);
	near(bandwidth, rule(2.5 / IQR_SCALE, 6), 'bandwidth');
});

check('density: the deviation when it is smaller, or the quartiles meet', () => {
	// 0 0 10 10: population deviation 5, interquartile range 10.
	near(engine.densityCurve([10, 0, 10, 0]).bandwidth, rule(5, 4), 'deviation');
	// Seven 1 and one 9: quartiles equal, deviation sqrt(7).
	near(engine.densityCurve([9, 1, 1, 1, 1, 1, 1, 1]).bandwidth, rule(Math.sqrt(7), 8), 'iqr 0');
});

check('density: equal values are smoothed over a share of their size', () => {
	near(engine.densityCurve([3, 3, 3]).bandwidth, rule(3 * FLAT_SHARE, 3), 'positive');
	near(engine.densityCurve([-4, -4]).bandwidth, rule(4 * FLAT_SHARE, 2), 'negative');
	near(engine.densityCurve([0, 0]).bandwidth, rule(FLAT_SHARE, 2), 'zeros');
});

check('density: values nearly equal are smoothed over a share of their range', () => {
	// The squared deviations of 0 and 1e-200 underflow: no spread, a tiny range.
	const { bandwidth } = engine.densityCurve([1e-200, 0]);
	const expected = rule(1e-200 * FLAT_SHARE, 2);
	assert.ok(Math.abs(bandwidth - expected) < expected * 1e-9, `${bandwidth}`);
});

check('density: 64 samples from three bandwidths below to three above', () => {
	const values = [10, 9, 1];
	const { bandwidth, points } = engine.densityCurve(values);
	// The caller's values keep their order.
	assert.deepEqual(values, [10, 9, 1]);
	assert.equal(points.length, DEFAULT_POINTS);
	const from = 1 - TAIL * bandwidth;
	const to = 10 + TAIL * bandwidth;
	points.forEach((p, i) => {
		near(p.x, from + ((to - from) * i) / (DEFAULT_POINTS - 1), `x ${i}`);
		near(p.density, density(values, bandwidth, p.x), `density ${i}`);
	});
});

check('density: a fixed bandwidth and number of samples', () => {
	const { bandwidth, points } = engine.densityCurve([5], { bandwidth: 0.5, points: 3 });
	assert.equal(bandwidth, 0.5);
	assert.deepEqual(
		points.map((p) => p.x),
		[3.5, 5, 6.5]
	);
	near(points[1].density, 1 / (0.5 * Math.sqrt(2 * Math.PI)), 'peak');
	near(points[0].density, density([5], 0.5, 3.5), 'tail');
	assert.equal(engine.densityCurve([1], { points: 2 }).points.length, 2);
});

check('density: values that are not finite numbers are refused', () => {
	for (const values of [undefined, 'ab', [], [1, Number.NaN], [Infinity], ['1']])
		assert.throws(() => engine.densityCurve(values), {
			message: 'layout_analysis: densityCurve needs finite values'
		});
});

check('density: a number of samples or a bandwidth is refused', () => {
	for (const points of [1, 0, 2.5, Number.NaN, '3'])
		assert.throws(() => engine.densityCurve([1, 2], { points }), {
			message: 'layout_analysis: densityCurve needs at least two points'
		});
	for (const bandwidth of [0, -1, Number.NaN, Infinity])
		assert.throws(() => engine.densityCurve([1, 2], { bandwidth }), {
			message: 'layout_analysis: densityCurve needs a bandwidth above 0'
		});
});
