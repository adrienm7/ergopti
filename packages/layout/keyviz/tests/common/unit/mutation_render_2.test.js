// packages/layout/keyviz/tests/common/unit/mutation_render_2.test.js

/**
 * The drawing of one key at a time, read as elements: where its box, its
 * surface, its legends and its marks sit in both looks, what assistive
 * technology gets, and how the classic look stacks a pair on its ink.
 *
 * Boards are drawn 100 pixels to the key unit, so a key 1 unit wide, less the
 * gap of 0.1, is 90 pixels wide. In the contrast look its top surface leaves a
 * rim of 5.5 on the sides, 3.5 at the top and 10 at the bottom: 79 by 76.5
 * pixels from (5.5, 3.5). In the classic look, which is flat, it is the whole key.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	UNIT,
	KEY,
	CONTRAST,
	CLASSIC,
	round,
	el,
	text,
	pair,
	draw,
	places,
	ENTER,
	classicLegends,
	TOP,
	BOTTOM,
	EDGE,
	onInk
} from './mutation_render_helpers.js';

test('a key less than a unit high keeps its sign inside its surface', () => {
	const size = (h, options) => places({ h, legends: [text('single', '↑')] }, options)[0].size;
	// Half a unit: a surface of 26.5 in the contrast look, of 40 in the classic one.
	assert.equal(size(0.5), round(0.85 * 26.5));
	assert.equal(size(0.5, CLASSIC), 0.85 * 40);
	const thin = { w: 1.5, legends: [text('single', '↑')] };
	const [full] = places(thin, { ...CONTRAST, gap: 0.5 });
	assert.equal(full.size, 44, 'a full unit keeps the type scale, however thin the gap leaves it');
	const [tap] = places({ h: 0.5, legends: [text('tap', 'a')] });
	assert.equal(tap.size, 20, 'a tap-hold pair is small already');
	const [slot] = places({ h: 0.5, legends: [text('base', '.')] });
	assert.equal(slot.size, 34, 'only a sign alone on the key is cut down');
});

test('a no-break space beside a character is a fainter mark, alone it is the legend', () => {
	const content = (value) => draw({ legends: [text('single', value)] }).legends[0].children;
	const mark = el('tspan', { class: 'keyviz-mark' }, '⍽');
	assert.deepEqual(content('<⍽'), ['<', mark]);
	assert.deepEqual(content('⍽?&'), [mark, '?&']);
	assert.deepEqual(content('⍽'), ['⍽']);
});

test('the legend of a key that runs an action is the page’s to draw', () => {
	const action = { sign: '⇧', words: 'Select', corner: 'q', held: '' };
	const legends = [{ slot: 'single', kind: 'action', text: '⇧', action }];
	const calls = [];
	const actionLegend = (...args) => {
		calls.push(args);
		return '<g class="drawn"/>';
	};
	assert.throws(() => draw({ legends }), {
		message: 'keyviz: drawing a key that runs an action needs the actionLegend option'
	});
	const drawn = draw({ w: 2, h: 1.5, r: 10, rx: 0, ry: 0, legends }, { ...CONTRAST, actionLegend });
	assert.deepEqual(drawn.legends, [el('g', { class: 'drawn' })]);
	draw({ ...ENTER, legends }, { ...CONTRAST, actionLegend });
	const [[given, box, unit, ems], [, enter]] = calls;
	assert.deepEqual(given, action);
	assert.deepEqual([round(box.w), round(box.h), box.r], [1.9, 1.4, 10], 'the key less its gap');
	assert.equal(unit, UNIT);
	assert.equal(ems('漢漢'), 2, 'and a way to estimate a width');
	assert.deepEqual([round(enter.w), round(enter.h)], [1.4, 0.9], 'the upper row of an ISO Enter');
});

test('the classic look centres the first layer and stacks a different Shift over it', () => {
	assert.deepEqual(classicLegends([text('base', 'a')]), [
		['a', 'slot-single kind-text size-single']
	]);
	assert.deepEqual(classicLegends(pair(':', '.')), [
		['.', 'slot-single kind-text size-stacked stacked stack-bottom'],
		[':', 'slot-single kind-text size-stacked stacked stack-top']
	]);
	assert.deepEqual(
		classicLegends(pair('⍽', '.')).map(([value]) => value),
		['.', '⍽'],
		'a Shift output that is only a no-break space stays marked'
	);
	assert.deepEqual(
		classicLegends(pair('␣\u0332%⍽', '%')).map(([value]) => value),
		['%'],
		'the same character once its spaces are left out says nothing more'
	);
});

test('the classic look puts the other layers in the corners, small', () => {
	const legends = [text('base', 'a'), text('option', 'b'), text('shift_option', 'c')];
	assert.deepEqual(classicLegends(legends), [
		['a', 'slot-single kind-text size-single'],
		['b', 'slot-option kind-text size-corner corner'],
		['c', 'slot-shift_option kind-text size-corner corner']
	]);
	// A line box sits 0.04 of its size above the centre an SVG text takes.
	const lift = 0.04 * 19;
	assert.deepEqual(places({ legends }, CLASSIC), [
		{ text: 'a', x: 45, y: round(45 - 0.04 * 40), size: 40 },
		{ text: 'b', x: 72, y: round(0.78 * KEY - lift), size: 19 },
		{ text: 'c', x: 72, y: round(0.22 * KEY - lift), size: 19 }
	]);
	const spans = [text('base', 'a', { span: 'left' }), text('option', 'b', { span: 'right' })];
	assert.deepEqual(classicLegends(spans), [
		['a', 'slot-single kind-text size-single'],
		['b', 'slot-option kind-text size-corner span-right corner']
	]);
	assert.deepEqual(places({ legends: spans }, CLASSIC)[1], {
		text: 'b',
		x: 72,
		y: round(45 - lift),
		size: 19
	});
});

test('a legend filling the left column is the first layer, one filling the right is not', () => {
	// Both levels already say « a »: another Shift legend is one more layer, in its corner.
	const merged = [text('base', 'a', { span: 'left' }), text('shift', 'b')];
	assert.deepEqual(classicLegends(merged), [
		['a', 'slot-single kind-text size-single'],
		['b', 'slot-shift kind-text size-corner corner']
	]);
	const [, corner] = places({ legends: merged }, CLASSIC);
	assert.deepEqual([corner.x, corner.y], [18, round(0.22 * KEY - 0.04 * 19)]);
	const moved = [text('base', 'a', { span: 'right' }), text('shift', 'b', { span: 'left' })];
	assert.deepEqual(classicLegends(moved), [
		['a', 'slot-base kind-text size-corner span-right corner'],
		['b', 'slot-single kind-text size-single']
	]);
});

test('a classic key with no first layer, or with a tap-hold pair, keeps the slots', () => {
	assert.deepEqual(classicLegends([text('shift', 'b'), text('option', 'c')]), [
		['b', 'slot-shift kind-text size-slot'],
		['c', 'slot-option kind-text size-slot']
	]);
	for (const slot of ['tap', 'hold'])
		assert.deepEqual(classicLegends([text('base', 'a'), text(slot, 'b')]), [
			['a', 'slot-base kind-text size-slot'],
			['b', `slot-${slot} kind-text size-tapHold`]
		]);
});

test('a corner legend shrinks to its corner, on a large key around its middle', () => {
	const corner = (value, extra = {}) => {
		const legends = [text('base', 'a'), text('option', value)];
		return draw({ legends, ...extra }, CLASSIC).legends[1].attrs;
	};
	// 0.4 of the key, less half a padding of 10: 31 pixels.
	assert.equal(corner('漢漢')['font-size'], '15.5');
	assert.equal(corner('漢漢').textLength, undefined);
	assert.equal(corner('漢漢漢')['font-size'], '15');
	assert.equal(corner('漢漢漢').textLength, '31');
	// 2 by 2 units: the corners are those of 1.4 by 0.9 units, centred on 1.9 by 1.9.
	const large = corner('b', { w: 2, h: 2 });
	assert.equal(large.x, String(round(25 + 0.8 * 140)));
	assert.equal(large.y, String(round(50 + 0.78 * KEY - 0.04 * 19)));
});

test('stacked marks are drawn at a character’s size, their ink centred in their slots', () => {
	assert.deepEqual(onInk('_', '¨', { _: [-0.41, 0.07], '¨': [0.4, 0.12] }), {
		top: { y: round(TOP - 0.41 * 40), size: 40, mark: true },
		bottom: { y: round(BOTTOM + 0.4 * 40), size: 40, mark: true }
	});
});

test('a mark is one symbol of small ink, high or low, never a letter, a digit or punctuation', () => {
	const other = [0, 0.1];
	const isMark = (value, ink = [0.4, 0.1]) =>
		onInk('x', value, { x: other, [value]: ink }).bottom.mark;
	const marks = {
		'a modifier symbol': '^',
		'a modifier letter': 'ʰ',
		'a connector': '_',
		'a symbol': '°',
		'a superscript': '²',
		'a mathematical sign': '+',
		'an opening bracket': '(',
		'a closing bracket': ')',
		'an opening quote': '“',
		'a closing quote': '”'
	};
	for (const [kind, value] of Object.entries(marks)) assert.equal(isMark(value), true, kind);
	const others = {
		'a letter': 'a',
		'a letter without case': 'ª',
		'a digit': '7',
		punctuation: '.',
		'a dash': '-',
		'a currency sign': '€',
		'two symbols': '^^'
	};
	for (const [kind, value] of Object.entries(others)) assert.equal(isMark(value), false, kind);
	assert.equal(isMark('^', [-0.4, 0.1]), true, 'low as well as high');
	assert.equal(isMark('^', [0.4, 0.5]), false, 'half an em of ink is a character');
	assert.equal(isMark('^', [0.4, 0.49]), true);
	assert.equal(isMark('^', [0.15, 0.1]), false, 'so is ink near the middle');
	assert.equal(isMark('^', [0.16, 0.1]), true);
});

test('a stacked text keeps its line box, unless its ink would leave the key', () => {
	const size = 28;
	assert.deepEqual(onInk(':', '.', { ':': [-0.07, 0.56], '.': [-0.23, 0.16] }), {
		top: { y: round(TOP), size, mark: false },
		bottom: { y: round(BOTTOM), size, mark: false }
	});
	// Ink 0.8 em high, its middle 0.7 em off the line's: it stops 4 pixels from the edge.
	const half = (0.8 * size) / 2;
	assert.deepEqual(onInk('A', 'B', { A: [0.7, 0.8], B: [-0.7, 0.8] }), {
		top: { y: round(EDGE + half + 0.7 * size), size, mark: false },
		bottom: { y: round(KEY - EDGE - half - 0.7 * size), size, mark: false }
	});
});

test('a mark too near a text shrinks alone, down to the size of a text', () => {
	// The text's ink starts 42.11 down; the mark's ends 4 pixels above it after
	// two steps of 0.92 from 40.
	const inks = { '^': [0.4, 0.49], a: [0.3, 0.5] };
	assert.deepEqual(onInk('^', 'a', inks), {
		top: { y: round(TOP + 0.4 * 40 * 0.92 ** 2), size: round(40 * 0.92 ** 2), mark: true },
		bottom: { y: round(BOTTOM), size: 28, mark: false }
	});
});

test('a pair still too near once its mark is a text’s size shrinks together', () => {
	// At a common size s the gap is 27.9 - 0.945 s: 4 pixels after two steps from 28.
	const size = 28 * 0.92 ** 2;
	assert.deepEqual(onInk('^', 'a', { '^': [0.4, 0.49], a: [0.45, 0.5] }), {
		top: { y: round(TOP + 0.4 * size), size: round(size), mark: true },
		bottom: { y: round(BOTTOM), size: round(size), mark: false }
	});
});

test('a pair lands the same whichever of its layers the page lists first', () => {
	const inks = { '^': [0.4, 0.49], a: [0.45, 0.5] };
	const shiftFirst = { legends: pair('^', 'a').reverse() };
	assert.deepEqual(onInk('^', 'a', inks, shiftFirst), onInk('^', 'a', inks));
});

test('two inks exactly at their smallest gap are left as they are', () => {
	// Without a gap between keys, a key of 84 by 90 gives four ideographs 64
	// pixels: 16 each. Inks of 40 and 38, held 4 from the edges, are 4 apart.
	const extra = { w: 0.84, h: 0.9 };
	const inks = { 漢字漢字: [1, 2.5], 字漢字漢: [-1, 2.375] };
	const { top, bottom } = onInk('漢字漢字', '字漢字漢', inks, extra, { ...CLASSIC, gap: 0 });
	assert.deepEqual([top.size, bottom.size], [16, 16]);
	assert.deepEqual([top.y, bottom.y], [EDGE + 20 + 16, KEY - EDGE - 19 - 16]);
});

test('no legend shrinks under the smallest size, even with ink taller than the key', () => {
	// Six em of ink at 15 is as high as the key: it starts at the upper margin.
	const y = (centre) => EDGE + KEY / 2 + centre * 15;
	assert.deepEqual(onInk('A', 'B', { A: [0.1, 6], B: [0.2, 6] }), {
		top: { y: y(0.1), size: 15, mark: false },
		bottom: { y: y(0.2), size: 15, mark: false }
	});
});

test('without a way to measure ink a pair sits on its slots, as in the contrast look', () => {
	const legends = pair('_', '¨');
	assert.deepEqual(
		places({ legends }, CLASSIC).map(({ x, y, size }) => [x, y, size]),
		[
			[45, round(BOTTOM), 28],
			[45, round(TOP), 28]
		]
	);
	const ink = () => assert.fail('the contrast look measures no ink');
	assert.equal(places({ legends }, { ...CONTRAST, ink }).length, 2);
	const alone = { legends: [text('base', '_')] };
	const noPair = { ...CLASSIC, ink: () => assert.fail('a character alone is not measured') };
	assert.equal(places(alone, noPair).length, 1);
});
