// tools/test/analyzer-comparer/answers.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Answer Blocks
 * DESCRIPTION:
 * comparer/answers.js writes the block that opens each view of the Comparer:
 * a title, a note, a figure with its unit and a drawing. This gate calls it with
 * hand-built page objects, so each sentence, figure and drawn value is stated
 * for a known set of layouts.
 *
 * FEATURES & RATIONALE:
 * 1. The words and formats of the page are stand-ins that keep their arguments,
 *    so an expected text names the locale key and every value put in it.
 * 2. The drawings are the real AnswerCharts: each call is noted, then drawn, so
 *    a chart the renderer refuses fails here too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

globalThis.window = globalThis;
for (const file of [
	'dom_utils.js',
	'answer_drawing.js',
	'answer_charts.js',
	'layout_analysis/comparer/answers.js'
]) {
	const full = path.join(shared('ui'), file);
	vm.runInThisContext(fs.readFileSync(full, 'utf8'), { filename: full });
}

// The last chart asked of the renderer.
let asked = null;
for (const kind of ['columns', 'donut']) {
	const real = AnswerCharts[kind];
	AnswerCharts[kind] = (chart, size) => {
		const markup = real(chart, size);
		asked = { kind, chart, size, markup };
		return markup;
	};
}

// ================================
// ======= The page stand-in ======
// ================================

/** A translation that keeps its key and its values. */
const t = (key, values) => (values === undefined ? key : `${key}${JSON.stringify(values)}`);
const T = (key, values) => t(`layout_analysis.${key}`, values);
const say = (key, values) => T(`answer.${key}`, values);
const format = (value, digits) => `n${digits}:${value}`;
const percent = (value, digits) => `p${digits}:${value}`;
const metricName = (id) => `M(${id})`;

const SIZE = { width: 900, height: 300 };

/** One compared result. */
function result(name, mark, more = {}) {
	return { layout: { id: name.toLowerCase(), name }, score: { mark }, metrics: {}, ...more };
}

/** Results by mark, in the order given. */
const marked = (...marks) => marks.map((mark, i) => result(`L${i}`, mark));

/** A page over some results; `more` replaces any of its members. */
function pageOf(results, more = {}, state = {}) {
	return {
		state: { results, details: null, versus: null, ...state },
		t,
		format,
		percent,
		measured: (id, value) => `${id}=${value}`,
		metricName,
		shown: () => results,
		status: () => '',
		standing: () => ({}),
		better: () => 'lower',
		boards: () => results,
		...more
	};
}

const answerOf = (page, view) => window.LAYOUT_ANALYSIS_ANSWERS.create(page)(view);

/**
 * An answer with its drawing read: the values handed to the renderer, each
 * written as the chart writes it.
 */
function read(answer) {
	if (!answer.draw) return answer;
	asked = null;
	const markup = answer.draw(SIZE);
	const { kind, chart, size } = asked;
	assert.equal(markup, asked.markup);
	// The donut has a size of its own.
	if (kind === 'columns') assert.equal(size, SIZE);
	const drawing = {
		kind,
		label: chart.label,
		head: chart.head,
		valuesLabel: chart.valuesLabel,
		points: chart.points.map(({ name, value }) => [name, value]),
		written: chart.points.map(({ value }) => chart.format(value))
	};
	if (chart.axis) drawing.axis = chart.axis(7);
	if (chart.share) drawing.share = chart.share(0.25);
	for (const key of ['every', 'ordered', 'target'])
		if (chart[key] !== undefined) drawing[key] = chart[key];
	return { ...answer, draw: drawing };
}

const answered = (page, view) => read(answerOf(page, view));

/** The drawing of a chart of named values, as most views ask for it. */
function columns(label, head, points, write, more = {}) {
	return {
		kind: 'columns',
		label,
		head,
		valuesLabel: 'common.chart_values',
		points,
		written: points.map(([, value]) => write(value)),
		...more
	};
}

const layoutHead = (label) => [T('table.layout'), label];
const whole = (v) => format(v, 0);
const one = (v) => format(v, 1);
const share = (v) => percent(v, 1);

// ==============================
// ======= Nothing shown ========
// ==============================

function emptyPage() {
	const loading = pageOf([], { status: () => 'Loading' });
	assert.deepEqual(answerOf(loading, 'overview'), { title: 'Loading' });
	assert.deepEqual(answerOf(pageOf([]), 'table'), { title: T('status.empty') });

	assert.throws(() => answerOf(pageOf(marked(1)), 'nowhere'), {
		message: 'comparer/answers.js: no answer for nowhere'
	});
}

// ==============================
// ======= Ranking views ========
// ==============================

function ranking() {
	const score = T('table.score');
	const scoreAnswer = (title, figure, leader, points) => ({
		title,
		note: say('score_note'),
		figure: one(figure),
		unit: say('score_unit', { a: leader }),
		draw: columns(score, layoutHead(score), points, one, { every: true, axis: whole(7) })
	});

	// An incomplete layout never leads, but counts among those shown.
	const rows = [result('Half', 200, { incomplete: true }), result('A', 120), result('B', 90)];
	assert.deepEqual(
		answered(pageOf(rows), 'overview'),
		scoreAnswer(say('lead', { a: 'A', n: whole(3) }), 120, 'A', [
			['A', 120],
			['B', 90]
		])
	);

	// Marks 1 % apart or less are level; further apart they are not.
	for (const [first, second, level] of [
		[100, 99, true],
		[99, 100, true],
		[100, 98.9, false],
		[-100, -99, true],
		[0, 0, true]
	]) {
		const answer = answerOf(pageOf([result('A', first), result('B', second)]), 'overview');
		const expected = level
			? say('near', { a: 'A', b: 'B', n: whole(2) })
			: say('lead', { a: 'A', n: whole(2) });
		assert.equal(answer.title, expected, `${first} and ${second}`);
	}

	// Alone complete: no one to be level with. A mark below zero draws no column.
	const alone = [result('Only', -5), result('Half', -5, { incomplete: true })];
	assert.deepEqual(
		answered(pageOf(alone), 'overview'),
		scoreAnswer(say('lead', { a: 'Only', n: whole(2) }), -5, 'Only', [['Only', 0]])
	);

	// With none complete, all are ranked; a drawing names eight at most.
	const none = marked(90, 80, 70, 60, 50, 40, 30, 20, 10).map((r) => ({ ...r, incomplete: true }));
	const answer = answered(pageOf(none), 'overview');
	assert.equal(answer.title, say('lead', { a: 'L0', n: whole(9) }));
	assert.deepEqual(
		answer.draw.points,
		none.slice(0, 8).map((r) => [r.layout.name, r.score.mark])
	);
}

function spread() {
	/** The table view of some marks: the title, the figure and the ranges drawn. */
	const table = (marks, above, step, ranges) =>
		assert.deepEqual(
			answered(pageOf(marked(...marks)), 'table'),
			{
				title: say('above', { k: whole(above), n: whole(marks.length) }),
				note: say('above_note', { step: whole(step) }),
				figure: share((100 * above) / marks.length),
				unit: say('above_unit'),
				draw: columns(say('above_chart'), [T('table.score'), T('layouts.label')], ranges, whole, {
					ordered: true
				})
			},
			`marks ${marks.slice(0, 6)}`
		);
	const from = (value) => whole(value);

	// A mark of exactly 100 is not above QWERTY; the highest has its range.
	table([130, 100, 105, 112, 100.5], 4, 10, [
		[from(100), 3],
		[from(110), 1],
		[from(120), 0],
		[from(130), 1]
	]);
	// Wider ranges, rounded up to a ten, for marks far apart.
	table([500, 100, 160], 2, 50, [
		[from(100), 1],
		[from(150), 1],
		[from(200), 0],
		[from(250), 0],
		[from(300), 0],
		[from(350), 0],
		[from(400), 0],
		[from(450), 0],
		[from(500), 1]
	]);
	table([430, 100], 1, 50, [
		[from(100), 1],
		[from(150), 0],
		[from(200), 0],
		[from(250), 0],
		[from(300), 0],
		[from(350), 0],
		[from(400), 1]
	]);
	// Of fifty marks, the lowest one shares the first column instead of
	// stretching the ranges down to it.
	table([12, ...Array(48).fill(107), 125], 49, 10, [
		[`< ${whole(110)}`, 49],
		[from(110), 0],
		[from(120), 1]
	]);
	// Of forty-nine, the lowest one still opens the ranges.
	table([80, ...Array(48).fill(107)], 48, 10, [
		[from(80), 1],
		[from(90), 0],
		[from(100), 48]
	]);
}

function frontier() {
	const results = marked(10, 9, 8, 7, 6, 5, 4, 3, 2, 1);
	const best = results.slice(1);
	const page = pageOf(results, {
		front: () => best,
		choice: {
			name: (id) => `name ${id}`,
			value: (r, id) => (id === 'sfb' ? r.score.mark * 2 : -1),
			text: (id, value) => `${id}:${value}`
		}
	});
	page.state.pareto = { x: 'sfb', y: 'mark' };
	assert.deepEqual(answered(page, 'pareto'), {
		title: say('front', { k: whole(9), n: whole(10) }),
		note: 'name sfb · name mark',
		draw: columns(
			'name sfb',
			layoutHead('name sfb'),
			best.slice(0, 8).map((r) => [r.layout.name, r.score.mark * 2]),
			(v) => `sfb:${v}`,
			{ every: true }
		)
	});
}

function otherAnalysers() {
	const results = marked(1);
	const computing = { title: T('analysers.title'), note: '' };
	for (const found of [null, { count: 4, firsts: [] }])
		assert.deepEqual(answerOf(pageOf(results, { analysers: () => found }), 'analysers'), computing);

	const firsts = Array.from({ length: 9 }, (_, i) => ({ name: `F${i}`, value: 9 - i }));
	const page = pageOf(results, { analysers: () => ({ count: 12, firsts }) });
	assert.deepEqual(answered(page, 'analysers'), {
		title: say('analysers', { a: 'F0', k: whole(9), n: whole(12) }),
		draw: columns(
			say('analysers_chart'),
			layoutHead(say('analysers_chart')),
			firsts.slice(0, 8).map(({ name, value }) => [name, value]),
			whole,
			{ every: true }
		)
	});
}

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

for (const check of [
	emptyPage,
	ranking,
	spread,
	frontier,
	otherAnalysers,
	place,
	fingers,
	shares,
	hardestWords,
	measuresBeaten,
	ownMeasures,
	faceToFace,
	bestOnMeasure
])
	check();
console.log('comparer answers: every view states its title, figure and drawing');
