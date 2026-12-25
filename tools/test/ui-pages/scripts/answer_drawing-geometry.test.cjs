// tools/test/ui-pages/scripts/answer_drawing-geometry.test.cjs

/**
 * ==============================================================================
 * MODULE: Answer Drawing Contract
 * DESCRIPTION:
 * Pins every output of the drawing primitives the answer charts share: round
 * numbers and their tolerance, refused data, the texts and grid of a drawing,
 * the room a word takes, and the figure with its table of values.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const context = vm.createContext(withMutant({}));
for (const file of ['dom_utils.js', 'answer_drawing.js'])
	vm.runInContext(fs.readFileSync(path.join(repoPaths.abs('lab.ui'), file), 'utf8'), context);
const D = context.AnswerDrawing;

assert.equal(D.AXIS_GAP, 8);
assert.equal(D.LETTER, 7.5);

// Every round step, from just above the one below it.
for (const [value, expected] of [
	[1, 1],
	[1.2, 1.5],
	[1.5, 1.5],
	[1.7, 2],
	[2.2, 2.5],
	[2.7, 3],
	[3.5, 4],
	[4.5, 5],
	[5.5, 6],
	[7, 8],
	[9, 10],
	[15, 15],
	[101, 150],
	[0.012, 0.015],
	[0, 1],
	[-5, 1],
	[NaN, 1],
	// The tolerance of one part in a billion, on both sides of it.
	[1 + 5e-10, 1],
	[1 + 1e-8, 1.5],
	// Exactly at the edge of the tolerance the step still holds.
	[1.5000000015, 1.5]
])
	assert.equal(D.roundUp(value), expected, `roundUp(${value})`);
// Its power of ten underflows to zero: it is refused, not answered with zero.
assert.throws(
	() => D.roundUp(Number.MIN_VALUE),
	/^Error: answer_drawing\.js: no round number above 5e-324$/
);

assert.equal(D.fixed(1.25), '1.3');
assert.equal(D.fixed(1.04), '1');
assert.equal(D.fixed(-2.36), '-2.4');

D.requireNumbers([0]);
D.requireNumbers([1, -2.5]);
for (const bad of [[], [NaN], [Infinity], ['1'], [1, NaN], [null]])
	assert.throws(
		() => D.requireNumbers(bad),
		/^Error: answer_drawing\.js: a chart needs finite numbers$/
	);

assert.equal(D.text(1.25, 2, '<a>'), '<text x="1.3" y="2">&lt;a&gt;</text>');
assert.equal(
	D.text(0, 3.04, 'w', { anchor: 'end', strong: true }),
	'<text x="0" y="3" text-anchor="end" class="strong">w</text>'
);

assert.equal(D.roomFor(['ab'], 1), 15);
assert.equal(D.roomFor(['a', 'abcd', 'ab'], 2), 60);
assert.equal(D.roomFor(['A'], 1), 7.5, 'one capital is a letter');
assert.equal(D.roomFor(['AB'], 1), 22.5, 'two capitals take the room of three');
assert.equal(D.roomFor(['ABCD'], 1), 45);
assert.equal(D.roomFor([1234], 1), 30, 'a number is measured as written');

assert.equal(
	D.grid(
		[0, 10],
		(tick) => 100 - tick,
		40,
		200.26,
		(tick) => `${tick}<`
	),
	'<line x1="40" x2="200.3" y1="100" y2="100"/><text x="32" y="105" text-anchor="end">0&lt;</text>' +
		'<line x1="40" x2="200.3" y1="90" y2="90"/><text x="32" y="95" text-anchor="end">10&lt;</text>'
);

const chart = {
	label: 'L"',
	head: ['<N>', 'V', 'W'],
	valuesLabel: 'T&',
	format: (value) => `${value}<u`,
	points: [
		{ name: '<a>', value: 1 },
		{ name: 'b', values: [2, 3] }
	]
};
const table =
	'<table><thead><tr><th scope="col">&lt;N&gt;</th><th scope="col">V</th><th scope="col">W</th></tr></thead>' +
	'<tbody><tr><th scope="row">&lt;a&gt;</th><td>1&lt;u</td></tr>' +
	'<tr><th scope="row">b</th><td>2&lt;u</td><td>3&lt;u</td></tr></tbody></table></details>';
assert.equal(
	D.figure('rows', chart, 10.26, 20, '<m/>'),
	'<svg class="is-rows" role="img" aria-label="L&quot;" viewBox="0 0 10.3 20"><m/></svg>' +
		`<details><summary>T&amp;</summary>${table}`
);
assert.equal(
	D.figure('line', { ...chart, id: 'k1' }, 10, 20.26, ''),
	'<svg class="is-line" role="img" aria-label="L&quot;" viewBox="0 0 10 20.3" data-keyboard-equivalent="#k1"></svg>' +
		`<details><summary id="k1">T&amp;</summary>${table}`
);
for (const missing of ['label', 'head', 'valuesLabel'])
	assert.throws(
		() => D.figure('rows', { ...chart, [missing]: undefined }, 1, 1, ''),
		/^Error: answer_drawing\.js: a chart needs its label, its table head and its values label$/,
		missing
	);

console.log('[OK] answer drawing primitives');
