// packages/layout/keyviz/tests/common/unit/mutation_render_2.test.js

/**
 * The drawing of one key at a time, read as elements: where its box, its
 * surface, its legends and its marks sit, and what assistive
 * technology gets.
 *
 * Boards are drawn 100 pixels to the key unit, so a key 1 unit wide, less the
 * gap of 0.1, is 90 pixels wide. Its top surface leaves a
 * rim of 5.5 on the sides, 3.5 at the top and 10 at the bottom: 79 by 76.5
 * pixels from (5.5, 3.5).
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	UNIT,
	KEY,
	CONTRAST,
	round,
	el,
	text,
	pair,
	draw,
	places,
	ENTER
} from './mutation_render_helpers.js';

test('a key less than a unit high keeps its sign inside its surface', () => {
	const size = (h, options) => places({ h, legends: [text('single', '↑')] }, options)[0].size;
	// Half a unit: a surface of 26.5.
	assert.equal(size(0.5), round(0.85 * 26.5));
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
