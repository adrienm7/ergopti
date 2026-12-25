// tools/test/analyzer-comparer/answers-ranking.test.cjs

/**
 * ==============================================================================
 * MODULE: Answers of the Ranking Views
 * DESCRIPTION:
 * The block that opens the views of the ranking (and what every view says with
 * nothing shown): its title, note, figure, unit and drawing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	say,
	T,
	result,
	marked,
	pageOf,
	answerOf,
	answered,
	columns,
	layoutHead,
	whole,
	one,
	share
} = require('./answers-page.cjs');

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

for (const check of [emptyPage, ranking, spread, frontier, otherAnalysers]) check();
console.log('comparer answers: the ranking views state their title, figure and drawing');
