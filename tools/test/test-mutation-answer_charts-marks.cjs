// tools/test/test-mutation-answer_charts-marks.cjs

/**
 * ==============================================================================
 * MODULE: Answer Charts Marks Of Rows, Lines And Rings
 * DESCRIPTION:
 * Pins the exact marks of rows, lines and donuts, and the values each refuses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { chartMaker, loadAnswerCharts } = require('./support/mutation-answer-charts.cjs');

const A = loadAnswerCharts();
const chart = chartMaker((value) => `${Math.round(value * 1000) / 10}%`);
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

console.log('[OK] answer charts marks');
