// tools/test/test-answer-charts.cjs

/**
 * ==============================================================================
 * MODULE: Answer Charts Contract
 * DESCRIPTION:
 * Holds what the drawings of the answer blocks promise a reader: columns start
 * at zero, a target never crosses a written figure, a name that does not fit is
 * left out of the picture but never of the table, and a donut numbers its parts
 * as its list does. Wrong data stops the drawing instead of misleading.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');

const context = vm.createContext({});
for (const file of ['dom_utils.js', 'answer_drawing.js', 'answer_charts.js'])
	vm.runInContext(fs.readFileSync(path.join(repoPaths.abs('lab.ui'), file), 'utf8'), context);
const { AnswerCharts } = context;

const words = {
	label: 'Characters per day',
	head: ['Day', 'Characters'],
	valuesLabel: 'Values',
	format: (value) => `${Math.round(value)} c`,
	share: (value) => `${Math.round(value * 100)} %`
};
const chart = (values, more) => ({
	...words,
	points: values.map((value, i) => ({ name: `Day ${i + 1}`, value })),
	...more
});
const size = { width: 600, height: 200 };
const count = (markup, pattern) => (markup.match(pattern) || []).length;
const numbers = (markup, pattern) => [...markup.matchAll(pattern)].map((match) => Number(match[1]));

// Columns: from zero, in proportion, every value in the table.
const columns = AnswerCharts.columns(chart([50, 100, 0]), size);
assert.match(columns, />0 c<\/text>/, 'the axis starts at zero');
assert.equal(count(columns, /class="mark"/g), 2, 'an empty day draws nothing');
assert.equal(count(columns, /<th scope="row">/g), 3, 'but stays in the table');
const base = numbers(columns, /y1="([\d.]+)"/g)[0];
const tops = numbers(columns, /class="mark" d="M[\d.]+ [\d.]+V([\d.]+)/g).map((y) => y - 4);
assert.ok(
	Math.abs((base - tops[1]) / (base - tops[0]) - 2) < 0.01,
	'twice the value is twice the height'
);

// A target above its column: the figure moves above the target.
const target = AnswerCharts.columns(
	chart([5, 20], { every: true, target: { name: 'Aim', values: [15, 10] } }),
	size
);
const aims = numbers(target, /class="target"[^>]*y1="([\d.]+)"/g);
const figures = numbers(
	target,
	/<text x="[\d.]+" y="([\d.]+)" text-anchor="middle" class="strong"/g
);
// The letters of a figure stand from 14 units above its foot to 2 below.
const crossed = (y, aim) => aim > y - 14 && aim < y + 2;
assert.ok(
	figures.every((y, i) => !crossed(y, aims[i])),
	'no target crosses a written figure'
);

// Narrow: fewer names in the picture, all in the table.
const many = chart(
	Array.from({ length: 30 }, (_, i) => i + 1),
	{ ordered: true }
);
const narrow = AnswerCharts.columns(many, { width: 320, height: 200 });
assert.ok(count(narrow, /<text[^>]*>Day \d+<\/text>/g) < 10);
assert.equal(count(narrow, /<th scope="row">/g), 30);
assert.ok(
	count(AnswerCharts.columns(many, { width: 900, height: 200, letters: 1.45 }), /<text[^>]*>Day/g) <
		count(AnswerCharts.columns(many, { width: 900, height: 200 }), /<text[^>]*>Day/g),
	'larger letters leave room for fewer names'
);

assert.match(narrow, /<text[^>]*>Day 30<\/text>/, 'the last day keeps its name');

// Categories: every name is written, on two lines, then as rows.
const apps = {
	...chart([3, 2, 1]),
	points: ['Visual Studio Code', 'Mail', 'Terminal'].map((name, i) => ({ name, value: 3 - i }))
};
const two = AnswerCharts.columns(apps, { width: 380, height: 200 });
assert.ok(two.includes('>Visual Studio<') && two.includes('>Code<'), two);
const rowed = AnswerCharts.columns(apps, { width: 300, height: 200, letters: 1.45 });
assert.match(rowed, /class="is-rows"/);
for (const { name, value } of apps.points) {
	assert.ok(rowed.includes(`>${name}<`), `${name} is written`);
	assert.ok(rowed.includes(`class="strong">${value} c<`), `${name} carries its value`);
}
// At 200 % text on a phone a name takes the lines it needs, never the page's margin.
const phone = AnswerCharts.columns(apps, { width: 70, height: 180, letters: 1.25 });
for (const words of ['Visual', 'Studio', 'Code', 'Terminal'])
	assert.ok(phone.includes(`>${words}<`), `${words} has its line`);
assert.doesNotMatch(phone, /width="-/, 'no bar is drawn backwards');

// Line: its own bounds, written; its last value named; names that overlap left out.
const line = AnswerCharts.line(
	chart([40, 60, 80], {
		smooth: [40, 50, 60],
		bounds: [30, 90],
		marks: [
			{ index: 0, name: 'October' },
			{ index: 0, name: 'Hidden' },
			{ index: 1, name: 'November' }
		]
	}),
	size
);
assert.match(line, />30 c<\/text>/);
assert.match(line, /class="strong">60 c</);
assert.ok(line.includes('>November<') && !line.includes('>Hidden<'));

// Donut: the numbers on the ring are those of the list.
const donut = AnswerCharts.donut(chart([60, 38, 2]));
assert.equal(count(donut, /class="part /g), 3);
assert.match(donut, /class="strong">1<\/text>[\s\S]*class="strong">2<\/text>/);
assert.ok(!/class="strong">3<\/text>/.test(donut), 'a sliver has no room for its number');
assert.match(donut, /<ol><li><strong>60 %<\/strong> Day 1/);
assert.equal(count(AnswerCharts.donut(chart([5])), /class="part /g), 1, 'one part is a full ring');

// Wrong data is refused, and names are escaped.
assert.throws(() => AnswerCharts.donut(chart([1, 1, 1, 1, 1, 1, 1])), /6 parts at most/);
assert.throws(() => AnswerCharts.donut(chart([0, 0])), /positive whole/);
assert.throws(() => AnswerCharts.columns(chart([NaN]), size), /finite numbers/);
assert.throws(() => AnswerCharts.columns(chart([]), size), /finite numbers/);
assert.throws(() => AnswerCharts.columns(chart([1], { label: '' }), size), /needs its label/);
assert.ok(
	!AnswerCharts.columns({ ...chart([1]), points: [{ name: '<b>', value: 1 }] }, size).includes(
		'<b>'
	)
);

// The axis ends on a round number, never below the value.
for (const value of [0.03, 1, 7, 12, 99, 101, 6577])
	assert.ok(AnswerCharts.roundUp(value) >= value && AnswerCharts.roundUp(value) <= value * 2);

console.log('[OK] answer charts keep honest axes, whole tables and named parts');
