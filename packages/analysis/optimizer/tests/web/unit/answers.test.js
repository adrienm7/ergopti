// packages/analysis/optimizer/tests/web/unit/answers.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Answers Tests
 * DESCRIPTION:
 * Holds the answer that opens each view of the Optimiser: its sentence, its
 * figure and its drawing, from the state the page holds, drawn by the real
 * AnswerCharts.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { createRequire } = require('node:module');

const ROOT = path.resolve(__dirname, '../../../../../..');
const repoPaths = createRequire(path.join(ROOT, 'package.json'))('#paths');
const SHARED_UI = repoPaths.abs('lab.ui');

const context = vm.createContext({
	// Stryker's instrumented sources read the active mutant here.
	process: { env: process.env }
});
context.window = context;
for (const file of [
	path.join(SHARED_UI, 'dom_utils.js'),
	path.join(SHARED_UI, 'answer_drawing.js'),
	path.join(SHARED_UI, 'answer_charts.js'),
	path.join(__dirname, '../../../src/web/optimizer_answers.js')
])
	new vm.Script(fs.readFileSync(file, 'utf8'), { filename: file }).runInContext(context);
const { LAYOUT_OPTIMIZER_ANSWERS, AnswerCharts } = context;

const t = (key, values) => (values ? `${key} ${JSON.stringify(values)}` : key);
const number = (value, digits) => value.toFixed(digits).replace('.', ',');
const SIZE = { width: 640 };

/** A view's answer on a page state; a total's mark is 200 plus it. */
function answer(view, state = {}, swaps = null) {
	const answers = LAYOUT_OPTIMIZER_ANSWERS.create({
		state,
		t,
		number,
		markOf: (total) => 200 + total,
		swaps: () => swaps
	});
	const given = answers(view);
	const { draw, ...words } = given;
	return { words: JSON.parse(JSON.stringify(words)), draw: draw && draw(SIZE) };
}

/** The drawing of named values as bars, one a row. */
const bars = (label, unit, points, format) =>
	AnswerCharts.columns(
		{
			label,
			head: [unit.name, unit.value],
			points,
			format,
			valuesLabel: 'common.chart_values',
			rows: true
		},
		SIZE
	);
/** The drawing of layouts' marks. */
const marks = (points) =>
	bars(
		'layout_analysis.table.score',
		{ name: 'layout_analysis.table.layout', value: 'layout_analysis.table.score' },
		points.map(([name, value]) => ({ name, value })),
		(value) => number(value, 1)
	);
const scoreOf = (name) => `layout_analysis.answer.score_unit {"a":"${name}"}`;
const say = (key, values) => t(`layout_optimizer.answer.${key}`, values);

// ============================
// ======= 1/ Prepare =========
// ============================

test('before the start layout is measured, the first view says what to prepare', () => {
	assert.deepEqual(answer('prepare', { preparedMark: null }), {
		words: { title: say('prepare'), note: 'layout_optimizer.intro' },
		draw: undefined
	});
});

test("the start layout's mark is shown beside QWERTY's 100", () => {
	assert.deepEqual(answer('prepare', { preparedMark: { name: 'AZERTY', mark: 84.25 } }), {
		words: {
			title: say('prepare'),
			note: 'layout_optimizer.intro',
			figure: '84,3',
			unit: scoreOf('AZERTY')
		},
		draw: marks([
			['AZERTY', 84.25],
			['QWERTY', 100]
		])
	});
});

test('a QWERTY start is not set beside QWERTY again', () => {
	const { draw } = answer('prepare', { preparedMark: { name: 'QWERTY (US)', mark: 100 } });

	assert.equal(draw, marks([['QWERTY (US)', 100]]));
});

test('a mark below zero draws as an empty bar', () => {
	const { words, draw } = answer('prepare', { preparedMark: { name: 'Awful', mark: -12 } });

	assert.equal(words.figure, '-12,0');
	assert.equal(
		draw,
		marks([
			['Awful', 0],
			['QWERTY', 100]
		])
	);
});

// ============================
// ======= 2/ Result ==========
// ============================

const run = (from, total) => ({
	bestLayout: { name: 'AZERTY optimized' },
	bestTotal: total,
	startResult: { score: { mark: from } },
	startInUse: { name: 'AZERTY' }
});

test('before a run the result view says there is none', () => {
	const none = { words: { title: say('none') }, draw: undefined };

	assert.deepEqual(answer('result', { bestLayout: null, startResult: null }), none);
	assert.deepEqual(answer('result', { ...run(90, -50), bestLayout: null }), none);
	assert.deepEqual(answer('result', { ...run(90, -50), startResult: null }), none);
});

test("a run's answer says the gain from the start and draws both beside QWERTY", () => {
	assert.deepEqual(answer('result', run(84.25, -50)), {
		words: {
			title: say('gain', { name: 'AZERTY', from: '84,3', to: '150,0' }),
			figure: '150,0',
			unit: scoreOf('AZERTY optimized')
		},
		draw: marks([
			['AZERTY', 84.25],
			['layout_optimizer.result.best', 150],
			['QWERTY', 100]
		])
	});
});

test('a run whose mark reads the same as the start says nothing was gained', () => {
	const { words } = answer('result', run(150.01, -50));

	assert.equal(words.title, say('same', { name: 'AZERTY', from: '150,0', to: '150,0' }));
});

// ============================
// ======= 3/ Others ==========
// ============================

const existing = (id, mark) => ({ id, name: id.toUpperCase(), mark });

test('before the library is compared, its view says there is nothing yet', () => {
	assert.deepEqual(answer('others', { librarySummary: null }), {
		words: { title: say('none') },
		draw: undefined
	});
});

test('the library answer names the best layout and ranks five existing ones', () => {
	const best = existing('best', 130);
	const closest = [
		existing('a', 90),
		existing('best', 130),
		existing('b', 160),
		existing('c', 80),
		existing('d', 120),
		existing('e', 200)
	];

	assert.deepEqual(
		answer('others', {
			librarySummary: { verdict: 'small_gap', best, closest },
			bestTotal: -50
		}),
		{
			words: {
				title: say('library.small_gap', { name: 'BEST' }),
				figure: '130,0',
				unit: scoreOf('BEST')
			},
			// The sixth existing layout, E, is left out.
			draw: marks([
				['B', 160],
				['layout_optimizer.result.best_board', 150],
				['BEST', 130],
				['D', 120],
				['A', 90],
				['C', 80]
			])
		}
	);
});

// ============================
// ======= 4/ Swaps ===========
// ============================

test('before the swaps are looked for, their view says what it holds', () => {
	assert.deepEqual(answer('swaps', {}, null), {
		words: { title: say('swaps') },
		draw: undefined
	});
});

test('a layout no swap improves is said so, with the pairs tried', () => {
	assert.deepEqual(answer('swaps', {}, { swaps: [], total: 496 }), {
		words: { title: 'layout_analysis.swaps.none {"total":496}' },
		draw: undefined
	});
});

test('the answer names the best swap and draws the six best', () => {
	const swaps = [7, 6, 5, 4, 3, 2, 1].map((gain) => ({ keys: [`k${gain}`, `l${gain}`], gain }));
	const unit = 'layout_analysis.unit.points';
	const pairs = 'layout_analysis.swaps.pairs_title';

	assert.deepEqual(answer('swaps', {}, { swaps, total: 496 }), {
		words: { title: say('swap', { a: 'k7', b: 'l7' }), figure: '+7,00', unit },
		draw: bars(
			pairs,
			{ name: pairs, value: unit },
			[7, 6, 5, 4, 3, 2].map((gain) => ({ name: `k${gain} ↔ l${gain}`, value: gain })),
			(value) => `+${number(value, 2)}`
		)
	});
});
