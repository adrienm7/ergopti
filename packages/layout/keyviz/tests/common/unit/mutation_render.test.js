// packages/layout/keyviz/tests/common/unit/mutation_render.test.js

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
import { mergeLabels } from '../../../src/common/view_model.js';
import { renderSvg, renderSvgParts } from '../../../src/common/render.js';
import {
	UNIT,
	KEY,
	CONTRAST,
	CLASSIC,
	round,
	parse,
	el,
	keyOf,
	viewOf,
	text,
	dead,
	draw,
	places,
	ENTER,
	enterPath,
	crisp,
	hatchedPart,
	hatch,
	band,
	SHOWN,
	HIDDEN
} from './mutation_render_helpers.js';

// ==============================
// ==============================
// ======= 1/ The board =========
// ==============================
// ==============================

test('the board frames its geometry with a margin, and names and describes itself', () => {
	const view = viewOf([], { name: 'A & <B>', labels: mergeLabels({ instructions: 'Use <Tab>' }) });
	const board = (options, extra = {}) => parse(renderSvg({ ...view, ...extra }, options))[0];
	// A margin of 0.08 of a key around 4 by 2 units.
	assert.deepEqual(
		board({ unit: UNIT, id: 'my"id' }),
		el(
			'svg',
			{
				xmlns: 'http://www.w3.org/2000/svg',
				class: 'keyviz keyviz-geometry-probe keyviz-look-contrast',
				viewBox: '-8 -8 416 216',
				style: '--keyviz-units: 4',
				role: 'group',
				'aria-label': 'Keyboard A & <B>',
				'aria-describedby': 'my"id-instructions'
			},
			el('desc', { id: 'my"id-instructions' }, 'Use <Tab>')
		)
	);
	const plain = board(undefined);
	assert.equal(plain.attrs.viewBox, '-4.8 -4.8 249.6 129.6', '60 pixels to the unit by default');
	assert.equal(plain.attrs['aria-describedby'], 'keyviz-instructions');
	assert.equal(
		board({ look: 'classic' }, { deadKey: 'circumflex' }).attrs.class,
		'keyviz keyviz-geometry-probe keyviz-look-classic keyviz-dead-mode'
	);
});

test('the parts of a board, joined, are the board', () => {
	const view = viewOf([keyOf(), keyOf({ id: 'L', x: 1 })]);
	const { open, keys, close } = renderSvgParts(view);
	assert.equal(keys.length, 2);
	assert.equal(close, '</svg>');
	assert.equal(open + keys[0] + keys[1] + close, renderSvg(view));
	assert.equal(parse(renderSvg(view))[0].children.length, 3, 'its description, then its keys');
});

test('the one tab stop is the first key that shows something, or the key the page names', () => {
	const view = viewOf([
		keyOf({ id: 'Empty', classes: ['keyviz-blank'] }),
		keyOf({ id: 'First' }),
		keyOf({ id: 'Second' })
	]);
	const stops = (options, of = view) =>
		renderSvgParts(of, options).keys.map((key) => parse(key)[0].children[0].attrs.tabindex);
	assert.deepEqual(stops(), ['-1', '0', '-1']);
	assert.deepEqual(stops({ focusId: 'Second' }), ['-1', '-1', '0']);
	assert.deepEqual(stops({}, viewOf([view.keys[0]])), ['-1'], 'a board of empty keys has none');
});

test('a key is a button or an image, nothing else', () => {
	assert.throws(() => renderSvg(viewOf([]), { keyRole: 'link' }), {
		message: 'keyviz: a key is a button or img, not « link »'
	});
	assert.equal(draw().button.attrs.role, 'button');
	assert.equal(draw({}, { keyRole: 'img' }).button.attrs.role, 'img');
});

// ================================
// ================================
// ======= 2/ A key’s group =======
// ================================
// ================================

test('a key’s group carries its identity, its classes and its place', () => {
	const bare = draw({ x: 3, y: 2 }, CONTRAST, {
		geometry: { id: 'probe', minX: 1, minY: 0.5, width: 4, height: 2 }
	});
	// 2 and 1.5 units from the board's corner, and half the gap.
	assert.deepEqual(bare.group.attrs, {
		class: 'keyviz-key',
		'data-key-id': 'K',
		transform: 'translate(205 155)'
	});
	assert.deepEqual(bare.after, []);
	const full = draw({
		id: 'K"1',
		source: 'Key<A',
		classes: ['mine', 'a&b'],
		finger: 'index',
		hand: 'left',
		deadState: 'x"y',
		modifier: 'shi<ft',
		style: { '--heat': 0.5, '--tone': 'a"b' }
	});
	assert.deepEqual(full.group.attrs, {
		class: 'keyviz-key mine a&b keyviz-finger-index keyviz-hand-left keyviz-dead keyviz-modifier',
		'data-key-id': 'K"1',
		'data-code': 'Key<A',
		'data-dead-state': 'x"y',
		'data-modifier': 'shi<ft',
		style: '--heat: 0.5; --tone: a"b',
		transform: 'translate(5 5)'
	});
});

test('a rotated key turns about its centre while its legends stay upright', () => {
	const { group, legends } = draw(
		{ r: 15, rx: 3, ry: 2, legends: [text('single', 'a')] },
		CONTRAST,
		{
			geometry: { id: 'probe', minX: 1, minY: 0.5, width: 4, height: 2 }
		}
	);
	assert.equal(group.attrs.transform, 'rotate(15 200 150) translate(-95 -45)');
	// The legend turns back about its own place, the middle of the surface.
	assert.equal(legends[0].attrs.transform, 'rotate(-15 45 41.75)');
	assert.equal(draw({ legends: [text('single', 'a')] }).legends[0].attrs.transform, undefined);
});

test('the button holds the name, the description and the title of the key', () => {
	assert.deepEqual(draw({ id: 'Other' }, { ...CONTRAST, focusId: 'K' }).button.attrs, {
		class: 'keyviz-button',
		role: 'button',
		tabindex: '-1',
		'aria-label': 'a key'
	});
	const said = { name: 'a & b', description: 'Finger: "ring"', tooltip: '4 % <SFB>' };
	const { button } = draw(said);
	assert.deepEqual(button.attrs, {
		class: 'keyviz-button',
		role: 'button',
		tabindex: '0',
		'aria-label': 'a & b',
		'aria-description': 'Finger: "ring"'
	});
	assert.deepEqual(button.children[0], el('title', {}, '4 % <SFB>'));
	const figure = draw({ ...said, figure: true, deadState: 's', toggle: true, active: true }).button;
	assert.deepEqual(figure.attrs, {
		class: 'keyviz-button',
		role: 'img',
		'aria-label': 'a & b',
		'aria-description': 'Finger: "ring"'
	});
	assert.ok(figure.children.every((child) => child.tag !== 'title'));
});

test('only a key that toggles says whether it is pressed', () => {
	const pressed = (extra, options, view) => draw(extra, options, view).button.attrs['aria-pressed'];
	assert.equal(pressed({}), undefined);
	assert.equal(pressed({ active: true }), undefined, 'active, but no toggle');
	assert.equal(pressed({ toggle: true }), undefined, 'a toggle whose state is unknown');
	assert.equal(pressed({ toggle: true, active: true }), 'true');
	assert.equal(pressed({ toggle: true, active: false }), 'false');
	// A dead key is pressed while the board shows what follows it.
	const open = { deadKey: 'circumflex' };
	assert.equal(pressed({ deadState: 'circumflex' }, CONTRAST, open), 'true');
	assert.equal(pressed({ deadState: 'diaeresis' }, CONTRAST, open), 'false');
	assert.equal(pressed({ deadState: 'circumflex' }), 'false');
	assert.equal(pressed({ toggle: true, active: true }, { keyRole: 'img' }), undefined);
});

test('a badge is a disc over the key’s corner, hidden from assistive technology', () => {
	const { after } = draw({ badge: '<1' });
	assert.deepEqual(after, [
		el(
			'g',
			{ class: 'keyviz-badge', 'aria-hidden': 'true' },
			el('circle', { cx: 8, cy: 8, r: 17 }),
			el(
				'text',
				{ x: 8, y: 8, 'font-size': 20, 'text-anchor': 'middle', 'dominant-baseline': 'central' },
				'<1'
			)
		)
	]);
	const [, legends] = draw({ badge: '1' }).group.children;
	assert.equal(legends.attrs['aria-hidden'], 'true');
});

test('a contrast key is a shadow, a cap and a top surface inside its rim', () => {
	assert.deepEqual(draw({ w: 2 }).button.children, [
		el('rect', { class: 'keyviz-shadow', width: 190, height: KEY, rx: 12, y: 4.5 }),
		el('rect', { class: 'keyviz-cap', width: 190, height: KEY, rx: 12 }),
		el('rect', { class: 'keyviz-top', x: 5.5, y: 3.5, width: 179, height: 76.5, rx: 6.5 })
	]);
	const sharp = draw({}, { ...CONTRAST, radius: 0.05 }).button.children;
	assert.equal(sharp[1].attrs.rx, '5', 'the page chooses the corners');
	assert.equal(sharp[2].attrs.rx, '4', 'the surface keeps a corner of 0.04 of a key');
});

test('a contrast L key is its outline, drawn as the shadow and the cap', () => {
	const d = enterPath(0.12);
	assert.deepEqual(draw(ENTER).button.children, [
		el('path', { class: 'keyviz-shadow', d, transform: 'translate(0 4.5) scale(100)', ...crisp }),
		el('path', { class: 'keyviz-cap', d, transform: 'translate(0 0) scale(100)', ...crisp })
	]);
});

test('a classic key is a flat cap, its shadows masked out of it', () => {
	const cap = { width: 190, height: KEY, rx: 6.4 };
	// The mask reaches a key around the cap: 100 pixels on each side.
	const around = { x: -100, y: -100, width: 390, height: 290 };
	const id = 'my"id-mask-K';
	assert.deepEqual(draw({ w: 2 }, { ...CLASSIC, id: 'my"id' }).button.children, [
		el(
			'mask',
			{ id, maskUnits: 'userSpaceOnUse', ...around },
			el('rect', { ...around, fill: '#ffffff' }),
			el('rect', {
				class: 'keyviz-mask-cut',
				...cap,
				fill: '#000000',
				transform: 'translate(0 0)'
			})
		),
		el(
			'g',
			{ mask: `url(#${id})` },
			el('rect', { class: 'keyviz-drop', ...cap, transform: 'translate(10 6)' }),
			el('rect', { class: 'keyviz-shadow', ...cap, transform: 'translate(0 6)' })
		),
		el('rect', { class: 'keyviz-cap', ...cap, transform: 'translate(0 0)' })
	]);
	const round12 = draw({}, { ...CLASSIC, radius: 0.12 }).button.children;
	assert.equal(round12[2].attrs.rx, '12', 'the page’s corners win over the look’s');
});

test('a classic L key masks and draws its own outline', () => {
	const d = enterPath(0.064);
	const at = (x, y) => ({ transform: `translate(${x} ${y}) scale(100)`, ...crisp });
	const [mask, shadows, cap] = draw(ENTER, CLASSIC).button.children;
	assert.deepEqual(mask.attrs, {
		id: 'keyviz-mask-K',
		maskUnits: 'userSpaceOnUse',
		x: '-100',
		y: '-100',
		width: '340',
		height: '390'
	});
	assert.deepEqual(
		mask.children[1],
		el('path', { class: 'keyviz-mask-cut', d, fill: '#000000', ...at(0, 0) })
	);
	assert.deepEqual(shadows.children, [
		el('path', { class: 'keyviz-drop', d, ...at(10, 6) }),
		el('path', { class: 'keyviz-shadow', d, ...at(0, 6) })
	]);
	assert.deepEqual(cap, el('path', { class: 'keyviz-cap', d, ...at(0, 0) }));
});

test('a contrast key is hatched where its dead outputs sit', () => {
	const part = (...legends) => hatchedPart(legends, CONTRAST);
	assert.equal(part(text('base', 'a'), text('shift', 'b')), null);
	assert.equal(part(dead('single', '^')), 'whole');
	assert.equal(part(dead('base', '^', { span: 'left' })), 'whole');
	for (const slot of ['shift', 'shift_option', 'hold'])
		assert.equal(part(dead(slot, '^')), 'upper');
	for (const slot of ['base', 'option', 'tap']) assert.equal(part(dead(slot, '^')), 'lower');
	assert.equal(part(text('base', 'a'), dead('shift', '^')), 'upper');
	assert.equal(part(dead('base', '^'), dead('shift_option', '¨')), 'whole');
});

test('a classic key is hatched where its stacked pair and its corners put them', () => {
	const part = (...legends) => hatchedPart(legends, CLASSIC);
	const [a, b] = [text('base', 'a'), text('shift', 'b')];
	assert.equal(part(a, b, text('option', 'c')), null);
	assert.equal(part(dead('base', '^')), 'whole', 'alone, it is centred on the key');
	assert.equal(part(dead('base', '^'), b), 'lower');
	assert.equal(part(a, dead('shift', '^')), 'upper');
	assert.equal(part(dead('base', '^'), dead('shift', '¨')), 'whole');
	assert.equal(part(a, dead('option', '^')), 'lower');
	assert.equal(part(a, dead('shift_option', '^')), 'upper');
	assert.equal(part(a, dead('option', '^'), dead('shift_option', '¨')), 'whole');
	assert.equal(part(a, dead('option', '^', { span: 'right' })), 'whole', 'it fills the right side');
	assert.equal(
		part(a, dead('option', '^', { span: 'left' })),
		'lower',
		'the hatching follows the corner a legend is drawn in, whatever column it had'
	);
});

test('a key dead all over is hatched across its face, inside its outline', () => {
	const clip = 'my"id-dead-K';
	const drawn = draw({ w: 2, legends: [dead('single', '^')] }, { ...CONTRAST, id: 'my"id' });
	assert.deepEqual(drawn.button.children.slice(3), [
		el(
			'clipPath',
			{ id: clip },
			el('rect', {
				class: 'keyviz-dead-clip',
				width: 190,
				height: KEY,
				rx: 12,
				transform: 'translate(0 0)'
			})
		),
		el('g', { 'clip-path': `url(#${clip})` }, hatch(190, KEY))
	]);
	assert.equal(draw().button.children.length, 3, 'and a key that is not dead has none of it');
});

test('a half dead contrast key fades from its hatching to its face at its middle', () => {
	const clip = 'keyviz-dead-K';
	const drawn = (slot) => draw({ legends: [dead(slot, '^')] }).button.children.slice(4);
	const hatching = el(
		'g',
		{ 'clip-path': `url(#${clip})` },
		el('g', { mask: `url(#${clip}-hatch-mask)` }, hatch(KEY, KEY))
	);
	assert.deepEqual(drawn('shift'), [...band(`${clip}-hatch`, 45, [SHOWN, HIDDEN]), hatching]);
	assert.deepEqual(drawn('base'), [...band(`${clip}-hatch`, 45, [HIDDEN, SHOWN]), hatching]);
});

test('a half dead classic key splits between its pair, its stripes over its own face', () => {
	const clip = 'keyviz-dead-K';
	// The pair's characters are 0.329 and 0.639 down the key: 0.484 is between them.
	const split = 0.484 * KEY;
	const drawn = (legends) => draw({ legends }, CLASSIC).button.children.slice(4);
	const stripes = el(
		'g',
		{ 'clip-path': `url(#${clip})` },
		el('g', { mask: `url(#${clip}-hatch-mask)` }, hatch(KEY, KEY))
	);
	assert.deepEqual(drawn([text('base', 'a'), dead('shift', '^')]), [
		...band(`${clip}-hatch`, split, [SHOWN, HIDDEN]),
		stripes
	]);
	assert.deepEqual(drawn([dead('base', '^'), text('shift', 'b')]), [
		...band(`${clip}-hatch`, split, [HIDDEN, SHOWN]),
		stripes
	]);
});

test('the stripes reach both corners a diagonal leaves last', () => {
	const drawn = draw({ w: 2, legends: [dead('single', '^')] }, CONTRAST);
	const [, group] = drawn.button.children.slice(3);
	const starts = [...group.children[0].attrs.d.matchAll(/M (-?[\d.]+) /g)].map(([, x]) =>
		Number(x)
	);
	assert.equal(starts[0], -KEY, 'the upper left corner');
	assert.ok(starts.at(-1) >= 190, 'the lower right corner, on a key as wide as two');
});

// =================================
// =================================
// ======= 3/ Contrast legends ======
// =================================
// =================================

test('a legend is one text, centred on its place, with a class for all it is', () => {
	const { legends } = draw({
		legends: [text('base', '<', { span: 'left' }), dead('option', '^', { legend: 'shift' })]
	});
	const centred = { 'text-anchor': 'middle', 'dominant-baseline': 'central' };
	assert.deepEqual(legends, [
		el(
			'text',
			{
				class:
					'keyviz-legend keyviz-slot-base keyviz-kind-text keyviz-size-merged keyviz-span-left',
				x: 27.62,
				y: 41.75,
				'font-size': 38,
				...centred
			},
			'<'
		),
		el(
			'text',
			{
				class: 'keyviz-legend keyviz-slot-option keyviz-kind-dead keyviz-size-slot keyviz-fn-shift',
				x: 62.38,
				y: 58.58,
				'font-size': 34,
				...centred
			},
			'^'
		)
	]);
});

test('each slot has its place on the surface, as keycaps print them', () => {
	const place = (entry) => {
		const [{ x, y }] = places({ legends: [entry] });
		return [x, y];
	};
	// 0.28 and 0.72 across, 0.3 and 0.72 down a surface of 79 by 76.5 from (5.5, 3.5).
	assert.deepEqual(place(text('base', 'a')), [27.62, 58.58], 'bottom left');
	assert.deepEqual(place(text('shift', 'a')), [27.62, 26.45], 'top left');
	assert.deepEqual(place(text('option', 'a')), [62.38, 58.58], 'bottom right');
	assert.deepEqual(place(text('shift_option', 'a')), [62.38, 26.45], 'top right');
	assert.deepEqual(place(text('hold', 'a')), [45, 26.45], 'above');
	assert.deepEqual(place(text('tap', 'a')), [45, 58.58], 'below');
	assert.deepEqual(place(text('single', 'a')), [45, 41.75], 'centred');
	assert.deepEqual(place(text('base', 'a', { span: 'left' })), [27.62, 41.75]);
	assert.deepEqual(place(text('option', 'a', { span: 'right' })), [62.38, 41.75]);
});

test('on a large key the slots keep to a keycap’s first unit, in its middle', () => {
	// 2 by 2 units: a surface of 179 by 176.5; the slots take 129 by 76.5 of it.
	const large = { w: 2, h: 2, legends: [text('base', 'a'), text('single', 'b')] };
	const [base, single] = places(large);
	assert.deepEqual([base.x, base.y], [round(30.5 + 0.28 * 129), round(53.5 + 0.72 * 76.5)]);
	assert.deepEqual([single.x, single.y], [95, 91.75]);
	// The legends of an ISO Enter sit on its upper row, one unit high.
	const [enter] = places({ ...ENTER, legends: [text('single', '↩')] });
	assert.deepEqual([enter.x, enter.y], [70, 41.75]);
	const [slot] = places({ ...ENTER, legends: [text('base', 'a')] });
	assert.deepEqual([slot.x, slot.y], [round(5.5 + 0.28 * 129), 58.58]);
});

test('a legend shrinks to its column, or to the key when it is alone across it', () => {
	const long = '漢漢漢漢漢';
	const drawn = (slot, value) => {
		const { attrs } = draw({ legends: [text(slot, value)] }).legends[0];
		return [Number(attrs['font-size']), attrs.textLength, attrs.lengthAdjust];
	};
	const squeeze = 'spacingAndGlyphs';
	// A surface of 79 less a padding of 10 on each side: 59; a column has 29.5.
	assert.deepEqual(drawn('single', '漢漢'), [29.5, undefined, undefined]);
	assert.deepEqual(drawn('tap', '漢漢漢'), [round(59 / 3), undefined, undefined]);
	assert.deepEqual(drawn('hold', '漢漢漢'), [round(59 / 3), undefined, undefined]);
	assert.deepEqual(drawn('base', '漢'), [29.5, undefined, undefined]);
	assert.deepEqual(drawn('single', long), [17, '59', squeeze]);
	assert.deepEqual(drawn('tap', long), [17, '59', squeeze]);
	assert.deepEqual(drawn('base', long), [17, '29.5', squeeze]);
});

test('the page may measure the legends itself', () => {
	const [measured] = places({ legends: [text('single', 'a')] }, { ...CONTRAST, width: () => 2 });
	assert.equal(measured.size, 29.5);
});
