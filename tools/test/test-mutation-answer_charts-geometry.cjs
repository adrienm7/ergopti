// tools/test/test-mutation-answer_charts-geometry.cjs

/**
 * ==============================================================================
 * MODULE: Answer Charts Geometry
 * DESCRIPTION:
 * Pins the exact marks of columns, rows, lines and donuts, and both sides of
 * every boundary that decides what is written: thinned and wrapped names, the
 * figure above a column, the marks under a line and the labels of a ring.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const context = vm.createContext(withMutant({}));
for (const file of ['dom_utils.js', 'answer_drawing.js', 'answer_charts.js'])
	vm.runInContext(fs.readFileSync(path.join(repoPaths.abs('lab.ui'), file), 'utf8'), context);
const A = context.AnswerCharts;

const words = {
	label: 'L',
	head: ['N', 'V'],
	valuesLabel: 'T',
	format: (value) => `${value}u`,
	share: (value) => `${Math.round(value * 1000) / 10}%`
};
/** A chart of the given values, named d1, d2… unless names are given. */
const chart = (values, more, names) => ({
	...words,
	points: values.map((value, i) => ({ name: names ? names[i] : `d${i + 1}`, value })),
	...more
});
const one = () => 'a';

/** The drawing without its table, one tag per line. */
const drawn = (markup) =>
	markup.replace(/<details>[\s\S]*?<\/details>/, '[T]').replace(/></g, '>\n<');
/** Asserts a whole drawing, tag by tag. */
const same = (markup, expected, message) =>
	assert.equal(drawn(markup), expected.join('\n'), message);
const kind = (markup) => /class="is-([a-z]+)"/.exec(markup)[1];

assert.equal(A.COLUMN_SHARE, 0.62);
assert.equal(A.COLUMN_WIDEST, 40);
assert.equal(A.PLOT_TOP, 20);
assert.equal(A.PLOT_BOTTOM, 26);
assert.equal(A.roundUp(7), 8);

// ===== Thinned names =====

const thin = (count, left, step, width, scale = 1) =>
	JSON.stringify(
		A.thinned(
			Array.from({ length: count }, () => ({ name: 'ab' })),
			left,
			step,
			width,
			scale
		)
	);
const ALL = '[["ab"],["ab"],["ab"]]';
const ENDS = '[["ab"],[],["ab"]]';
assert.equal(thin(3, 0, 23, 500), ALL, 'names that just touch their gap are all written');
assert.equal(thin(3, 0, 22.9, 500), ENDS);
assert.equal(thin(3, 10, 23, 500), ALL);
assert.equal(thin(3, 0, 23, 500, 2), ENDS, 'larger letters take more room');
assert.equal(thin(5, 0, 23, 60), '[["ab"],[],[],[],["ab"]]', 'the last one is held inside');
assert.equal(thin(3, 0, 100, 207.5), ALL);
assert.equal(thin(2, 0, 40, 50.5), '[["ab"],["ab"]]', 'the first may end where the last begins');
assert.equal(thin(2, 0, 40, 50.4), '[[],["ab"]]', 'the last keeps its name before the first');

// ===== Columns =====

same(A.columns(chart([50, 100, 0]), { width: 600, height: 200 }), [
	'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 600 200">',
	'<line x1="46" x2="600" y1="174" y2="174"/>',
	'<text x="38" y="179" text-anchor="end">0u</text>',
	'<line x1="46" x2="600" y1="97" y2="97"/>',
	'<text x="38" y="102" text-anchor="end">50u</text>',
	'<line x1="46" x2="600" y1="20" y2="20"/>',
	'<text x="38" y="25" text-anchor="end">100u</text>',
	'<path class="mark" d="M118.3 174V101q0-4 4-4h32q4 0 4 4V174Z"/>',
	'<text x="138.3" y="194" text-anchor="middle">d1</text>',
	'<path class="mark" d="M303 174V24q0-4 4-4h32q4 0 4 4V174Z"/>',
	'<rect class="ground" x="304" y="-1" width="38" height="16"/>',
	'<text x="323" y="11" text-anchor="middle" class="strong">100u</text>',
	'<text x="323" y="194" text-anchor="middle">d2</text>',
	'<text x="507.7" y="194" text-anchor="middle">d3</text>',
	'</svg>[T]'
]);
assert.match(
	A.columns(chart([50, 100, 0]), { width: 600, height: 200 }),
	/<details>.*<th scope="row">d3<\/th><td>0u<\/td>/
);

// Every value written; a target below, just clear above, and far above its column.
same(
	A.columns(chart([8, 2, 5], { every: true, target: { name: 'A', values: [0, 3, 8] } }), {
		width: 600,
		height: 246
	}),
	[
		'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 600 246">',
		'<line x1="31" x2="600" y1="220" y2="220"/>',
		'<text x="23" y="225" text-anchor="end">0u</text>',
		'<line x1="31" x2="600" y1="120" y2="120"/>',
		'<text x="23" y="125" text-anchor="end">4u</text>',
		'<line x1="31" x2="600" y1="20" y2="20"/>',
		'<text x="23" y="25" text-anchor="end">8u</text>',
		'<path class="mark" d="M105.8 220V24q0-4 4-4h32q4 0 4 4V220Z"/>',
		'<line class="target" x1="50" x2="201.7" y1="220" y2="220"/>',
		'<rect class="ground" x="114.3" y="-1" width="23" height="16"/>',
		'<text x="125.8" y="11" text-anchor="middle" class="strong">8u</text>',
		'<text x="125.8" y="240" text-anchor="middle">d1</text>',
		'<path class="mark" d="M295.5 220V174q0-4 4-4h32q4 0 4 4V220Z"/>',
		'<line class="target" x1="239.6" x2="391.4" y1="145" y2="145"/>',
		'<rect class="ground" x="304" y="149" width="23" height="16"/>',
		'<text x="315.5" y="161" text-anchor="middle" class="strong">2u</text>',
		'<text x="315.5" y="240" text-anchor="middle">d2</text>',
		'<path class="mark" d="M485.2 220V99q0-4 4-4h32q4 0 4 4V220Z"/>',
		'<line class="target" x1="429.3" x2="581" y1="20" y2="20"/>',
		'<rect class="ground" x="493.7" y="74" width="23" height="16"/>',
		'<text x="505.2" y="86" text-anchor="middle" class="strong">5u</text>',
		'<text x="505.2" y="240" text-anchor="middle">d3</text>',
		'</svg>[T]'
	]
);
// A target above every value raises the axis.
assert.match(
	A.columns(chart([2, 4], { target: { name: 'A', values: [30, 1] } }), { width: 300, height: 200 }),
	/text-anchor="end">30u</
);

const long = { axis: one, format: (value) => `${value} very long figure here` };
same(A.columns(chart([9, 1], long), { width: 200, height: 200 }), [
	'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 200 200">',
	'<line x1="23.5" x2="200" y1="174" y2="174"/>',
	'<text x="15.5" y="179" text-anchor="end">a</text>',
	'<line x1="23.5" x2="200" y1="97" y2="97"/>',
	'<text x="15.5" y="102" text-anchor="end">a</text>',
	'<line x1="23.5" x2="200" y1="20" y2="20"/>',
	'<text x="15.5" y="25" text-anchor="end">a</text>',
	'<path class="mark" d="M47.6 174V39.4q0-4 4-4h32q4 0 4 4V174Z"/>',
	'<rect class="ground" x="19.5" y="14.4" width="180.5" height="16"/>',
	'<text x="109.8" y="26.4" text-anchor="middle" class="strong">9 very long figure here</text>',
	'<text x="67.6" y="194" text-anchor="middle">d1</text>',
	'<path class="mark" d="M135.9 174V162.6q0-4 4-4h32q4 0 4 4V174Z"/>',
	'<text x="155.9" y="194" text-anchor="middle">d2</text>',
	'</svg>[T]'
]);
same(A.columns(chart([1, 9], long), { width: 200, height: 200 }), [
	'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 200 200">',
	'<line x1="23.5" x2="200" y1="174" y2="174"/>',
	'<text x="15.5" y="179" text-anchor="end">a</text>',
	'<line x1="23.5" x2="200" y1="97" y2="97"/>',
	'<text x="15.5" y="102" text-anchor="end">a</text>',
	'<line x1="23.5" x2="200" y1="20" y2="20"/>',
	'<text x="15.5" y="25" text-anchor="end">a</text>',
	'<path class="mark" d="M47.6 174V162.6q0-4 4-4h32q4 0 4 4V174Z"/>',
	'<text x="67.6" y="194" text-anchor="middle">d1</text>',
	'<path class="mark" d="M135.9 174V39.4q0-4 4-4h32q4 0 4 4V174Z"/>',
	'<rect class="ground" x="23.5" y="14.4" width="180.5" height="16"/>',
	'<text x="113.8" y="26.4" text-anchor="middle" class="strong">9 very long figure here</text>',
	'<text x="155.9" y="194" text-anchor="middle">d2</text>',
	'</svg>[T]'
]);

// A figure is written beside the highest only where the column is wider than it.
const every = { every: true, axis: one, format: (value) => `abc${value}` };
same(A.columns(chart([9, 5, 7], every), { width: 113.5, height: 200 }), [
	'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 113.5 200">',
	'<line x1="23.5" x2="113.5" y1="174" y2="174"/>',
	'<text x="15.5" y="179" text-anchor="end">a</text>',
	'<line x1="23.5" x2="113.5" y1="97" y2="97"/>',
	'<text x="15.5" y="102" text-anchor="end">a</text>',
	'<line x1="23.5" x2="113.5" y1="20" y2="20"/>',
	'<text x="15.5" y="25" text-anchor="end">a</text>',
	'<path class="mark" d="M29.2 174V39.4q0-4 4-4h10.6q4 0 4 4V174Z"/>',
	'<rect class="ground" x="19.5" y="14.4" width="38" height="16"/>',
	'<text x="38.5" y="26.4" text-anchor="middle" class="strong">abc9</text>',
	'<text x="38.5" y="194" text-anchor="middle">d1</text>',
	'<path class="mark" d="M59.2 174V101q0-4 4-4h10.6q4 0 4 4V174Z"/>',
	'<text x="68.5" y="194" text-anchor="middle">d2</text>',
	'<path class="mark" d="M89.2 174V70.2q0-4 4-4h10.6q4 0 4 4V174Z"/>',
	'<text x="98.5" y="194" text-anchor="middle">d3</text>',
	'</svg>[T]'
]);
same(A.columns(chart([9, 5, 7], every), { width: 116.5, height: 200 }), [
	'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 116.5 200">',
	'<line x1="23.5" x2="116.5" y1="174" y2="174"/>',
	'<text x="15.5" y="179" text-anchor="end">a</text>',
	'<line x1="23.5" x2="116.5" y1="97" y2="97"/>',
	'<text x="15.5" y="102" text-anchor="end">a</text>',
	'<line x1="23.5" x2="116.5" y1="20" y2="20"/>',
	'<text x="15.5" y="25" text-anchor="end">a</text>',
	'<path class="mark" d="M29.4 174V39.4q0-4 4-4h11.2q4 0 4 4V174Z"/>',
	'<rect class="ground" x="20" y="14.4" width="38" height="16"/>',
	'<text x="39" y="26.4" text-anchor="middle" class="strong">abc9</text>',
	'<text x="39" y="194" text-anchor="middle">d1</text>',
	'<path class="mark" d="M60.4 174V101q0-4 4-4h11.2q4 0 4 4V174Z"/>',
	'<rect class="ground" x="51" y="76" width="38" height="16"/>',
	'<text x="70" y="88" text-anchor="middle" class="strong">abc5</text>',
	'<text x="70" y="194" text-anchor="middle">d2</text>',
	'<path class="mark" d="M91.4 174V70.2q0-4 4-4h11.2q4 0 4 4V174Z"/>',
	'<rect class="ground" x="82" y="45.2" width="38" height="16"/>',
	'<text x="101" y="57.2" text-anchor="middle" class="strong">abc7</text>',
	'<text x="101" y="194" text-anchor="middle">d3</text>',
	'</svg>[T]'
]);
assert.equal(
	A.columns(chart([9, 5, 7], { ...every, every: false }), { width: 116.5, height: 200 }).split(
		'class="ground"'
	).length - 1,
	1
);

same(A.columns(chart([3, 2], {}, ['aaa bbb', 'ccc']), { width: 100, height: 200 }), [
	'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 100 200">',
	'<line x1="31" x2="100" y1="158" y2="158"/>',
	'<text x="23" y="163" text-anchor="end">0u</text>',
	'<line x1="31" x2="100" y1="89" y2="89"/>',
	'<text x="23" y="94" text-anchor="end">2u</text>',
	'<line x1="31" x2="100" y1="20" y2="20"/>',
	'<text x="23" y="25" text-anchor="end">4u</text>',
	'<path class="mark" d="M37.6 158V58.5q0-4 4-4h13.4q4 0 4 4V158Z"/>',
	'<rect class="ground" x="36.8" y="33.5" width="23" height="16"/>',
	'<text x="48.3" y="45.5" text-anchor="middle" class="strong">3u</text>',
	'<text x="48.3" y="178" text-anchor="middle">aaa</text>',
	'<text x="48.3" y="194" text-anchor="middle">bbb</text>',
	'<path class="mark" d="M72.1 158V93q0-4 4-4h13.4q4 0 4 4V158Z"/>',
	'<text x="82.8" y="178" text-anchor="middle">ccc</text>',
	'</svg>[T]'
]);
same(A.columns(chart([1, 2], {}, ['x', 'ABABAB']), { width: 157, height: 200 }), [
	'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 157 200">',
	'<line x1="31" x2="157" y1="174" y2="174"/>',
	'<text x="23" y="179" text-anchor="end">0u</text>',
	'<line x1="31" x2="157" y1="97" y2="97"/>',
	'<text x="23" y="102" text-anchor="end">1u</text>',
	'<line x1="31" x2="157" y1="20" y2="20"/>',
	'<text x="23" y="25" text-anchor="end">2u</text>',
	'<path class="mark" d="M43 174V101q0-4 4-4h31.1q4 0 4 4V174Z"/>',
	'<text x="62.5" y="194" text-anchor="middle">x</text>',
	'<path class="mark" d="M106 174V24q0-4 4-4h31.1q4 0 4 4V174Z"/>',
	'<rect class="ground" x="114" y="-1" width="23" height="16"/>',
	'<text x="125.5" y="11" text-anchor="middle" class="strong">2u</text>',
	'<text x="123.3" y="194" text-anchor="middle">ABABAB</text>',
	'</svg>[T]'
]);
same(A.columns(chart([1000, 1, 0, 3], { ordered: true }), { width: 80, height: 200 }), [
	'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 80 200">',
	'<line x1="53.5" x2="80" y1="174" y2="174"/>',
	'<text x="45.5" y="179" text-anchor="end">0u</text>',
	'<line x1="53.5" x2="80" y1="97" y2="97"/>',
	'<text x="45.5" y="102" text-anchor="end">500u</text>',
	'<line x1="53.5" x2="80" y1="20" y2="20"/>',
	'<text x="45.5" y="25" text-anchor="end">1000u</text>',
	'<path class="mark" d="M54.8 174V22.1q0-2.1 2.1-2.1h0q2.1 0 2.1 2.1V174Z"/>',
	'<rect class="ground" x="49.5" y="-1" width="45.5" height="16"/>',
	'<text x="72.3" y="11" text-anchor="middle" class="strong">1000u</text>',
	'<path class="mark" d="M61.4 174V174q0-0.2 0.2-0.2h3.8q0.2 0 0.2 0.2V174Z"/>',
	'<path class="mark" d="M74.6 174V174q0-0.5 0.5-0.5h3.2q0.5 0 0.5 0.5V174Z"/>',
	'<text x="72.5" y="194" text-anchor="middle">d4</text>',
	'</svg>[T]'
]);
same(
	A.columns(chart([25, 3], { ordered: true, axis: (value) => `axis${value}` }), {
		width: 300,
		height: 200,
		letters: 1.45
	}),
	[
		'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 300 200">',
		'<line x1="81.3" x2="300" y1="174" y2="174"/>',
		'<text x="73.3" y="179" text-anchor="end">axis0</text>',
		'<line x1="81.3" x2="300" y1="97" y2="97"/>',
		'<text x="73.3" y="102" text-anchor="end">axis15</text>',
		'<line x1="81.3" x2="300" y1="20" y2="20"/>',
		'<text x="73.3" y="25" text-anchor="end">axis30</text>',
		'<path class="mark" d="M115.9 174V49.7q0-4 4-4h32q4 0 4 4V174Z"/>',
		'<rect class="ground" x="115.6" y="19.3" width="40.6" height="23.2"/>',
		'<text x="135.9" y="36.7" text-anchor="middle" class="strong">25u</text>',
		'<text x="135.9" y="194" text-anchor="middle">d1</text>',
		'<path class="mark" d="M225.3 174V162.6q0-4 4-4h32q4 0 4 4V174Z"/>',
		'<text x="245.3" y="194" text-anchor="middle">d2</text>',
		'</svg>[T]'
	]
);
// Parts of a unit keep their own round top; one whole value among them changes nothing.
same(A.columns(chart([1.5, 0.5]), { width: 200, height: 200 }), [
	'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 200 200">',
	'<line x1="53.5" x2="200" y1="174" y2="174"/>',
	'<text x="45.5" y="179" text-anchor="end">0u</text>',
	'<line x1="53.5" x2="200" y1="97" y2="97"/>',
	'<text x="45.5" y="102" text-anchor="end">0.75u</text>',
	'<line x1="53.5" x2="200" y1="20" y2="20"/>',
	'<text x="45.5" y="25" text-anchor="end">1.5u</text>',
	'<path class="mark" d="M70.1 174V24q0-4 4-4h32q4 0 4 4V174Z"/>',
	'<rect class="ground" x="71.1" y="-1" width="38" height="16"/>',
	'<text x="90.1" y="11" text-anchor="middle" class="strong">1.5u</text>',
	'<text x="90.1" y="194" text-anchor="middle">d1</text>',
	'<path class="mark" d="M143.4 174V126.7q0-4 4-4h32q4 0 4 4V174Z"/>',
	'<text x="163.4" y="194" text-anchor="middle">d2</text>',
	'</svg>[T]'
]);
assert.match(
	A.columns(chart([1, 0.5]), { width: 200, height: 200 }),
	/text-anchor="end">0\.5u<\/text>[\s\S]*text-anchor="end">1u</
);
assert.match(A.columns(chart([0, 0]), { width: 200, height: 200 }), /text-anchor="end">2u</);

// Larger letters space the two lines of a name, and the room under the plot.
const tall = A.columns(chart([1], { axis: one }, ['aaa bbb']), {
	width: 81,
	height: 200,
	letters: 2
});
assert.match(tall, /<line x1="31" x2="81" y1="142" y2="142"\/>/);
assert.match(
	tall,
	/y="162" text-anchor="middle">aaa<\/text><text x="56" y="194" text-anchor="middle">bbb</
);

// ===== Wrapping of category names =====

/** The kind of drawing of one category whose column is `step` wide. */
const single = (name, step, more) =>
	kind(
		A.columns(chart([1], { axis: one }, [name]), {
			width: 16 + 7.5 * (more?.letters ?? 1) + step,
			height: 200,
			...more
		})
	);
assert.equal(single('abcd', 34), 'columns', 'four letters fit a column of 34');
assert.equal(single('abcd', 33.9), 'rows', 'a cut word is not a name');
assert.equal(single('ab cd', 19), 'columns', 'two lines are allowed');
assert.equal(single('ab cd ef', 19), 'rows', 'three lines are not');
assert.equal(single('ab  cd', 19), 'rows', 'lines that do not join back into the name are refused');
assert.equal(single('abcd', 64, { letters: 2 }), 'columns');
assert.equal(single('abcd', 63.9, { letters: 2 }), 'rows');
assert.equal(single('a', 5), 'columns', 'a column too narrow still holds one letter');
assert.equal(single('', 100), 'rows', 'a category without a name has no column');
assert.equal(
	kind(A.columns(chart([1], { rows: true }), { width: 500, height: 200 })),
	'rows',
	'rows are honoured at any width'
);

// ===== Rows =====

same(
	A.columns(
		chart([4, 10, 0], { rows: true, target: { name: 'A', values: [5, 8, 2] } }, [
			'ab',
			'cdefg',
			'h'
		]),
		{ width: 300, height: 200 }
	),
	[
		'<svg class="is-rows" role="img" aria-label="L" viewBox="0 0 300 84">',
		'<text x="0" y="19">ab</text>',
		'<rect class="mark" x="53.5" y="5.6" width="86.4" height="16.8" rx="3"/>',
		'<line class="target" x1="161.5" x2="161.5" y1="2" y2="26"/>',
		'<text x="300" y="19" text-anchor="end" class="strong">4u</text>',
		'<text x="0" y="47">cdefg</text>',
		'<rect class="mark" x="53.5" y="33.6" width="216" height="16.8" rx="3"/>',
		'<line class="target" x1="226.3" x2="226.3" y1="30" y2="54"/>',
		'<text x="300" y="47" text-anchor="end" class="strong">10u</text>',
		'<text x="0" y="75">h</text>',
		'<rect class="mark" x="53.5" y="61.6" width="0" height="16.8" rx="3"/>',
		'<line class="target" x1="96.7" x2="96.7" y1="58" y2="82"/>',
		'<text x="300" y="75" text-anchor="end" class="strong">0u</text>',
		'</svg>[T]'
	]
);
same(
	A.columns(chart([2, 4], { rows: true }, ['alpha beta gamma', '']), {
		width: 100,
		height: 200,
		letters: 1.2
	}),
	[
		'<svg class="is-rows" role="img" aria-label="L" viewBox="0 0 100 105.6">',
		'<text x="0" y="19.2">alpha beta</text>',
		'<text x="0" y="38.4">gamma</text>',
		'<rect class="mark" x="0" y="45.1" width="37" height="20.2" rx="3"/>',
		'<text x="100" y="60.2" text-anchor="end" class="strong">2u</text>',
		'<rect class="mark" x="0" y="78.7" width="74" height="20.2" rx="3"/>',
		'<text x="100" y="93.8" text-anchor="end" class="strong">4u</text>',
		'</svg>[T]'
	]
);
same(A.columns(chart([1, 2], { rows: true }, ['ab', 'c']), { width: 3, height: 100 }), [
	'<svg class="is-rows" role="img" aria-label="L" viewBox="0 0 3 104">',
	'<text x="0" y="16">a</text>',
	'<text x="0" y="32">b</text>',
	'<rect class="mark" x="0" y="37.6" width="0" height="16.8" rx="3"/>',
	'<text x="3" y="51" text-anchor="end" class="strong">1u</text>',
	'<text x="0" y="76">c</text>',
	'<rect class="mark" x="0" y="81.6" width="0" height="16.8" rx="3"/>',
	'<text x="3" y="95" text-anchor="end" class="strong">2u</text>',
	'</svg>[T]'
]);
// A name taking exactly its share of the width stays beside its bar.
assert.match(
	A.columns(chart([1], { rows: true }, ['a']), { width: 52.22222222222222, height: 100 }),
	/<rect class="mark" x="23\.5" /
);
assert.match(
	A.columns(chart([1], { rows: true }, ['a']), { width: 52, height: 100 }),
	/<rect class="mark" x="0" /
);
// A target beyond every value sets the scale of the bars.
assert.match(
	A.columns(chart([5], { rows: true, target: { name: 'A', values: [10] } }, ['a']), {
		width: 79,
		height: 100
	}),
	/<rect class="mark" x="23\.5" y="5\.6" width="16\.3" /
);

assert.throws(
	() =>
		A.columns(chart([1], { target: { name: 'A', values: [NaN] } }), { width: 100, height: 100 }),
	/a chart needs finite numbers/
);

// ===== Line =====

const room = { width: 600, height: 200 };
const days = {
	smooth: [40, 50, 60],
	bounds: [30, 90],
	marks: [
		{ index: 0, name: 'October' },
		{ index: 0, name: 'Hidden' },
		{ index: 1, name: 'November' },
		{ index: 2, name: 'December' }
	]
};
same(A.line(chart([40, 60, 80], days), room), [
	'<svg class="is-line" role="img" aria-label="L" viewBox="0 0 600 200">',
	'<line x1="38.5" x2="561.5" y1="174" y2="174"/>',
	'<text x="30.5" y="179" text-anchor="end">30u</text>',
	'<line x1="38.5" x2="561.5" y1="97" y2="97"/>',
	'<text x="30.5" y="102" text-anchor="end">60u</text>',
	'<line x1="38.5" x2="561.5" y1="20" y2="20"/>',
	'<text x="30.5" y="25" text-anchor="end">90u</text>',
	'<circle class="day" cx="38.5" cy="148.3" r="2"/>',
	'<circle class="day" cx="300" cy="97" r="2"/>',
	'<circle class="day" cx="561.5" cy="45.7" r="2"/>',
	'<path class="trend" d="M38.5 148.3L300 122.7L561.5 97"/>',
	'<circle class="mark" cx="561.5" cy="97" r="4.5"/>',
	'<text x="571.5" y="102" class="strong">60u</text>',
	'<text x="38.5" y="194">October</text>',
	'<text x="300" y="194">November</text>',
	'</svg>[T]'
]);
same(
	A.line(chart([5], { smooth: [5], bounds: [0, 10], axis: (value) => `ax${value}`, marks: [] }), {
		width: 200,
		height: 100,
		letters: 2
	}),
	[
		'<svg class="is-line" role="img" aria-label="L" viewBox="0 0 200 100">',
		'<line x1="76" x2="154" y1="74" y2="74"/>',
		'<text x="68" y="79" text-anchor="end">ax0</text>',
		'<line x1="76" x2="154" y1="47" y2="47"/>',
		'<text x="68" y="52" text-anchor="end">ax5</text>',
		'<line x1="76" x2="154" y1="20" y2="20"/>',
		'<text x="68" y="25" text-anchor="end">ax10</text>',
		'<circle class="day" cx="154" cy="47" r="2"/>',
		'<path class="trend" d="M154 47"/>',
		'<circle class="mark" cx="154" cy="47" r="4.5"/>',
		'<text x="164" y="52" class="strong">5u</text>',
		'</svg>[T]'
	]
);
/** A line of two days with a name under each. */
const pair = (width) =>
	A.line(
		chart([1, 2], {
			format: one,
			smooth: [1, 2],
			bounds: [0, 4],
			marks: [
				{ index: 0, name: 'ab' },
				{ index: 1, name: 'cd' }
			]
		}),
		{ width, height: 100 }
	);
same(
	pair(70),
	[
		'<svg class="is-line" role="img" aria-label="L" viewBox="0 0 70 100">',
		'<line x1="23.5" x2="46.5" y1="74" y2="74"/>',
		'<text x="15.5" y="79" text-anchor="end">a</text>',
		'<line x1="23.5" x2="46.5" y1="47" y2="47"/>',
		'<text x="15.5" y="52" text-anchor="end">a</text>',
		'<line x1="23.5" x2="46.5" y1="20" y2="20"/>',
		'<text x="15.5" y="25" text-anchor="end">a</text>',
		'<circle class="day" cx="23.5" cy="60.5" r="2"/>',
		'<circle class="day" cx="46.5" cy="47" r="2"/>',
		'<path class="trend" d="M23.5 60.5L46.5 47"/>',
		'<circle class="mark" cx="46.5" cy="47" r="4.5"/>',
		'<text x="56.5" y="52" class="strong">a</text>',
		'<text x="23.5" y="94">ab</text>',
		'<text x="46.5" y="94">cd</text>',
		'</svg>[T]'
	],
	'a name may start where the gap after the last one ends'
);
same(pair(69.9), [
	'<svg class="is-line" role="img" aria-label="L" viewBox="0 0 69.9 100">',
	'<line x1="23.5" x2="46.4" y1="74" y2="74"/>',
	'<text x="15.5" y="79" text-anchor="end">a</text>',
	'<line x1="23.5" x2="46.4" y1="47" y2="47"/>',
	'<text x="15.5" y="52" text-anchor="end">a</text>',
	'<line x1="23.5" x2="46.4" y1="20" y2="20"/>',
	'<text x="15.5" y="25" text-anchor="end">a</text>',
	'<circle class="day" cx="23.5" cy="60.5" r="2"/>',
	'<circle class="day" cx="46.4" cy="47" r="2"/>',
	'<path class="trend" d="M23.5 60.5L46.4 47"/>',
	'<circle class="mark" cx="46.4" cy="47" r="4.5"/>',
	'<text x="56.4" y="52" class="strong">a</text>',
	'<text x="23.5" y="94">ab</text>',
	'</svg>[T]'
]);
same(
	A.line(
		chart([1, 2], {
			format: one,
			smooth: [1, 2],
			bounds: [0, 4],
			marks: [{ index: 1, name: 'ab' }]
		}),
		{ width: 200, height: 100, letters: 16 / 7.5 }
	),
	[
		'<svg class="is-line" role="img" aria-label="L" viewBox="0 0 200 100">',
		'<line x1="32" x2="168" y1="74" y2="74"/>',
		'<text x="24" y="79" text-anchor="end">a</text>',
		'<line x1="32" x2="168" y1="47" y2="47"/>',
		'<text x="24" y="52" text-anchor="end">a</text>',
		'<line x1="32" x2="168" y1="20" y2="20"/>',
		'<text x="24" y="25" text-anchor="end">a</text>',
		'<circle class="day" cx="32" cy="60.5" r="2"/>',
		'<circle class="day" cx="168" cy="47" r="2"/>',
		'<path class="trend" d="M32 60.5L168 47"/>',
		'<circle class="mark" cx="168" cy="47" r="4.5"/>',
		'<text x="178" y="52" class="strong">a</text>',
		'<text x="168" y="94">ab</text>',
		'</svg>[T]'
	],
	'a name may end on the edge'
);
const flat = { smooth: [1, 2], bounds: [0, 4], marks: [] };
for (const [broken, message] of [
	[{ smooth: [1] }, /^Error: answer_charts\.js: the line and its days differ in length$/],
	[{ smooth: [1, NaN] }, /a chart needs finite numbers/],
	[{ bounds: [0, Infinity] }, /a chart needs finite numbers/],
	[{ bounds: [4, 4] }, /^Error: answer_charts\.js: a line needs two different bounds$/],
	[{ bounds: [4, 0] }, /a line needs two different bounds/]
])
	assert.throws(() => A.line(chart([1, 2], { ...flat, ...broken }), room), message);
assert.throws(() => A.line(chart([NaN, 2], flat), room), /a chart needs finite numbers/);

// ===== Donut =====

same(A.donut(chart([60, 38, 2])), [
	'<svg class="is-donut" role="img" aria-label="L" viewBox="0 0 240 240">',
	'<path class="part part-1" d="M121.1 44A76 76 0 1 1 76.2 182.1L92.9 158.4A47 47 0 1 0 120.7 73Z"/>',
	'<text x="205.6" y="152.8" text-anchor="middle" class="strong">1</text>',
	'<path class="part part-2" d="M74.5 180.9A76 76 0 0 1 109.4 44.7L113.5 73.5A47 47 0 0 0 91.8 157.6Z"/>',
	'<text x="32.8" y="102.6" text-anchor="middle" class="strong">2</text>',
	'<path class="part part-3" d="M111.5 44.5A76 76 0 0 1 118.9 44L119.3 73A47 47 0 0 0 114.8 73.3Z"/>',
	'</svg>',
	'<ol>',
	'<li>',
	'<strong>60%</strong> d1 <small>60u</small>',
	'</li>',
	'<li>',
	'<strong>38%</strong> d2 <small>38u</small>',
	'</li>',
	'<li>',
	'<strong>2%</strong> d3 <small>2u</small>',
	'</li>',
	'</ol>[T]'
]);
same(A.donut(chart([1, 10000])), [
	'<svg class="is-donut" role="img" aria-label="L" viewBox="0 0 240 240">',
	'<path class="part part-1" d="M121.1 44A76 76 0 0 1 121.1 44L120.7 73A47 47 0 0 0 120.7 73Z"/>',
	'<path class="part part-2" d="M121.1 44A76 76 0 1 1 118.9 44L119.3 73A47 47 0 1 0 120.7 73Z"/>',
	'<text x="120" y="215" text-anchor="middle" class="strong">2</text>',
	'</svg>',
	'<ol>',
	'<li>',
	'<strong>0%</strong> d1 <small>1u</small>',
	'</li>',
	'<li>',
	'<strong>100%</strong> d2 <small>10000u</small>',
	'</li>',
	'</ol>[T]'
]);
same(
	A.donut(chart([3.5, 96.5])),
	[
		'<svg class="is-donut" role="img" aria-label="L" viewBox="0 0 240 240">',
		'<path class="part part-1" d="M121.1 44A76 76 0 0 1 135.5 45.6L129.6 74A47 47 0 0 0 120.7 73Z"/>',
		'<text x="129.9" y="35.5" text-anchor="middle" class="strong">1</text>',
		'<path class="part part-2" d="M137.6 46.1A76 76 0 1 1 118.9 44L119.3 73A47 47 0 1 0 130.9 74.3Z"/>',
		'<text x="110.1" y="214.5" text-anchor="middle" class="strong">2</text>',
		'</svg>',
		'<ol>',
		'<li>',
		'<strong>3.5%</strong> d1 <small>3.5u</small>',
		'</li>',
		'<li>',
		'<strong>96.5%</strong> d2 <small>96.5u</small>',
		'</li>',
		'</ol>[T]'
	],
	'a share of exactly 3.5 % is labelled'
);

// A single part: its numbers and list. Its outline is not pinned here.
const whole = A.donut(chart([5]));
assert.equal(whole.split('class="part part-1"').length, 2);
assert.match(whole, /class="strong">1<\/text>/);
assert.match(whole, /<ol><li><strong>100%<\/strong> d1 <small>5u<\/small><\/li><\/ol>/);

assert.match(
	A.donut(chart([1], { share: () => '<s>', format: () => '<f>' }, ['<n>'])),
	/<li><strong>&lt;s&gt;<\/strong> &lt;n&gt; <small>&lt;f&gt;<\/small><\/li>/
);
assert.equal(A.donut(chart([1, 1, 1, 1, 1, 1])).split('class="part ').length, 7, 'six parts fit');
assert.throws(
	() => A.donut(chart([1, 1, 1, 1, 1, 1, 1])),
	/^Error: answer_charts\.js: a donut holds 6 parts at most$/
);
for (const bad of [
	[0, 0],
	[5, -1],
	[-5, 1]
])
	assert.throws(
		() => A.donut(chart(bad)),
		/^Error: answer_charts\.js: a donut needs the parts of a positive whole$/,
		String(bad)
	);
assert.match(A.donut(chart([1, 0])), /<strong>0%<\/strong> d2/, 'an empty part is allowed');
assert.throws(() => A.donut(chart([NaN])), /a chart needs finite numbers/);

console.log('[OK] answer charts geometry');
