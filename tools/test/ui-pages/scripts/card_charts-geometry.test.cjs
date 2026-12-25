// tools/test/ui-pages/scripts/card_charts-geometry.test.cjs

/**
 * ==============================================================================
 * MODULE: Card Charts Geometry
 * DESCRIPTION:
 * Pins the exact marks of stacked columns, spans and paired bars: their places,
 * tints, tooltips and legends, the names under the axis and the refused charts.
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
for (const file of ['dom_utils.js', 'answer_drawing.js', 'answer_charts.js', 'card_charts.js'])
	vm.runInContext(fs.readFileSync(path.join(repoPaths.abs('lab.ui'), file), 'utf8'), context);
const C = context.CardCharts;

const base = {
	label: 'L',
	valuesLabel: 'T',
	format: (value) => `${value}u`,
	axis: (value) => `a${value}`,
	id: 'c1'
};
/** The drawing without its table, one tag per line. */
const drawn = (markup) =>
	markup.replace(/<details>[\s\S]*?<\/details>/, '[T]').replace(/></g, '>\n<');
const same = (markup, expected) => assert.equal(drawn(markup), expected.join('\n'));

assert.equal(C.MAX_PARTS, 5);

// ===== Stacked =====

same(
	C.stacked(
		{
			...base,
			head: ['D', 'P<1>', 'Q'],
			points: [
				{ name: 'd1', values: [30, 70] },
				{ name: 'd2', values: [0, -4] },
				{ name: 'd3', values: [0.4, 50] }
			]
		},
		{ width: 300, height: 200 }
	),
	[
		'<ul class="chart-parts">',
		'<li class="tint-1">P&lt;1&gt;</li>',
		'<li class="tint-2">Q</li>',
		'</ul>',
		'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 300 200" data-keyboard-equivalent="#c1">',
		'<line x1="46" x2="300" y1="174" y2="174"/>',
		'<text x="38" y="179" text-anchor="end">a0</text>',
		'<line x1="46" x2="300" y1="97" y2="97"/>',
		'<text x="38" y="102" text-anchor="end">a50</text>',
		'<line x1="46" x2="300" y1="20" y2="20"/>',
		'<text x="38" y="25" text-anchor="end">a100</text>',
		'<rect class="tint-1" x="68.3" y="127.8" width="40" height="45.2">',
		'<title>P&lt;1&gt; · 30u (d1)</title>',
		'</rect>',
		'<rect class="tint-2" x="68.3" y="20" width="40" height="106.8">',
		'<title>Q · 70u (d1)</title>',
		'</rect>',
		'<rect class="tint-1" x="237.7" y="173.4" width="40" height="0.3">',
		'<title>P&lt;1&gt; · 0.4u (d3)</title>',
		'</rect>',
		'<rect class="tint-2" x="237.7" y="96.4" width="40" height="76">',
		'<title>Q · 50u (d3)</title>',
		'</rect>',
		'<text x="88.3" y="194" text-anchor="middle">d1</text>',
		'<text x="173" y="194" text-anchor="middle">d2</text>',
		'<text x="257.7" y="194" text-anchor="middle">d3</text>',
		'</svg>[T]'
	]
);
same(
	C.stacked(
		{
			...base,
			head: ['D', 'P'],
			points: [
				{ name: 'a long name here', values: [3] },
				{ name: 'b long name here', values: [1] }
			]
		},
		{ width: 100, height: 200 }
	),
	[
		'<ul class="chart-parts">',
		'<li class="tint-1">P</li>',
		'</ul>',
		'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 100 200" data-keyboard-equivalent="#c1">',
		'<line x1="46" x2="100" y1="174" y2="174"/>',
		'<text x="38" y="179" text-anchor="end">a0</text>',
		'<line x1="46" x2="100" y1="97" y2="97"/>',
		'<text x="38" y="102" text-anchor="end">a1.5</text>',
		'<line x1="46" x2="100" y1="20" y2="20"/>',
		'<text x="38" y="25" text-anchor="end">a3</text>',
		'<rect class="tint-1" x="51.1" y="20" width="16.7" height="153">',
		'<title>P · 3u (a long name here)</title>',
		'</rect>',
		'<rect class="tint-1" x="78.1" y="122.7" width="16.7" height="50.3">',
		'<title>P · 1u (b long name here)</title>',
		'</rect>',
		'<text x="40" y="194" text-anchor="middle">b long name here</text>',
		'</svg>[T]'
	]
);
// A name that does not fit leaves nothing behind it.
assert.match(
	C.stacked(
		{
			...base,
			head: ['D', 'P'],
			points: ['aaaa', 'bbbb', 'cccc'].map((name) => ({ name, values: [1] }))
		},
		{ width: 130, height: 200 }
	),
	/<\/rect><text x="[\d.]+" y="194" text-anchor="middle">aaaa<\/text><text x="[\d.]+" y="194" text-anchor="middle">cccc<\/text><\/svg>/
);

const parts = (count) => ({
	...base,
	head: ['D', ...Array.from({ length: count }, (_, i) => `p${i}`)],
	points: [{ name: 'd', values: Array.from({ length: count }, () => 1) }]
});
const size = { width: 300, height: 200 };
assert.match(C.stacked(parts(5), size), /<li class="tint-5">p4<\/li>/);
for (const count of [0, 6])
	assert.throws(
		() => C.stacked(parts(count), size),
		/^Error: card_charts\.js: a column holds 1 to 5 parts$/
	);
assert.throws(
	() => C.stacked({ ...parts(1), points: [{ name: 'd', values: [NaN] }] }, size),
	/a chart needs finite numbers/
);

for (const id of ['a', 'a_2b', 'z9']) C.stacked({ ...parts(1), id }, size);
for (const id of [undefined, '', '1a', '_a', 'A', 'a-', 'aB']) {
	const refused = new RegExp(`^Error: card_charts\\.js: invalid id ${id}$`);
	assert.throws(() => C.stacked({ ...parts(1), id }, size), refused, `stacked ${id}`);
	assert.throws(() => C.spans({ ...parts(1), id }, size), refused, `spans ${id}`);
}

// ===== Spans =====

const hours = {
	...base,
	head: ['D', 'From', 'To'],
	bounds: [6, 26],
	ticks: [6, 16, 26],
	points: [
		{ name: 'd1', values: [8, 18] },
		{ name: 'd2', values: [12, 12] }
	]
};
same(C.spans(hours, size), [
	'<svg class="is-columns" role="img" aria-label="L" viewBox="0 0 300 200" data-keyboard-equivalent="#c1">',
	'<line x1="38.5" x2="300" y1="174" y2="174"/>',
	'<text x="30.5" y="179" text-anchor="end">a6</text>',
	'<line x1="38.5" x2="300" y1="97" y2="97"/>',
	'<text x="30.5" y="102" text-anchor="end">a16</text>',
	'<line x1="38.5" x2="300" y1="20" y2="20"/>',
	'<text x="30.5" y="25" text-anchor="end">a26</text>',
	'<rect class="tint-1" x="83.9" y="81.6" width="40" height="77">',
	'<title>d1 : 8u → 18u</title>',
	'</rect>',
	'<rect class="tint-1" x="214.6" y="127.8" width="40" height="2">',
	'<title>d2 : 12u → 12u</title>',
	'</rect>',
	'<text x="103.9" y="194" text-anchor="middle">d1</text>',
	'<text x="234.6" y="194" text-anchor="middle">d2</text>',
	'</svg>[T]'
]);
assert.throws(
	() => C.spans({ ...hours, points: [{ name: 'd', values: [1, NaN] }] }, size),
	/a chart needs finite numbers/
);

// ===== Pairs =====

const names = {
	...base,
	head: ['N', 'A', 'B'],
	points: [
		{ name: 'x<', values: [10, 4] },
		{ name: 'y', values: [0, 20] }
	]
};
same(C.pairs(names, { width: 300 }), [
	'<ul class="chart-parts">',
	'<li class="tint-1">A</li>',
	'<li class="tint-3">B</li>',
	'</ul>',
	'<svg class="is-rows" role="img" aria-label="L" viewBox="0 0 300 114" data-keyboard-equivalent="#c1">',
	'<text x="0" y="14">x&lt;</text>',
	'<rect class="tint-1" x="0" y="20" width="134.8" height="13" rx="3"/>',
	'<text x="300" y="32" text-anchor="end">10u</text>',
	'<rect class="tint-3" x="0" y="37" width="53.9" height="13" rx="3"/>',
	'<text x="300" y="49" text-anchor="end">4u</text>',
	'<text x="0" y="71">y</text>',
	'<rect class="tint-1" x="0" y="77" width="0" height="13" rx="3"/>',
	'<text x="300" y="89" text-anchor="end">0u</text>',
	'<rect class="tint-3" x="0" y="94" width="269.5" height="13" rx="3"/>',
	'<text x="300" y="106" text-anchor="end">20u</text>',
	'</svg>[T]'
]);
// Nothing counted anywhere draws empty bars, not broken ones.
same(C.pairs({ ...names, points: [{ name: 'x', values: [0, 0] }] }, { width: 300 }), [
	'<ul class="chart-parts">',
	'<li class="tint-1">A</li>',
	'<li class="tint-3">B</li>',
	'</ul>',
	'<svg class="is-rows" role="img" aria-label="L" viewBox="0 0 300 57" data-keyboard-equivalent="#c1">',
	'<text x="0" y="14">x</text>',
	'<rect class="tint-1" x="0" y="20" width="0" height="13" rx="3"/>',
	'<text x="300" y="32" text-anchor="end">0u</text>',
	'<rect class="tint-3" x="0" y="37" width="0" height="13" rx="3"/>',
	'<text x="300" y="49" text-anchor="end">0u</text>',
	'</svg>[T]'
]);
assert.throws(
	() => C.pairs({ ...names, points: [{ name: 'x', values: [1, NaN] }] }, { width: 300 }),
	/a chart needs finite numbers/
);
assert.throws(
	() => C.pairs({ ...names, points: [] }, { width: 300 }),
	/a chart needs finite numbers/
);

console.log('[OK] card charts geometry');
