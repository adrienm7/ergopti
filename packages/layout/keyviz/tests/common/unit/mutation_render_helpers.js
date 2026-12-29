// packages/layout/keyviz/tests/common/unit/mutation_render_helpers.js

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

import assert from 'node:assert/strict';
import { mergeLabels } from '../../../src/common/view_model.js';
import { renderSvgParts } from '../../../src/common/render.js';

export const UNIT = 100;

export const KEY = 90;

export const CONTRAST = { unit: UNIT };

export const CLASSIC = { unit: UNIT, look: 'classic' };

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"' };

const unescape = (value) => value.replace(/&(amp|lt|gt|quot);/g, (_, name) => ENTITIES[name]);

export const round = (value) => Number(value.toFixed(3));

/**
 * Reads markup as elements, strictly: one space between two attributes, every
 * element closed, no stray text lost.
 */
export function parse(markup) {
	const root = { children: [] };
	const open = [root];
	let at = 0;
	while (at < markup.length) {
		const rest = markup.slice(at);
		const parent = open.at(-1);
		const closing = /^<\/([\w]+)>/.exec(rest);
		const opening = /^<([\w]+)((?: [\w:-]+="[^"<>]*")*)(\/?)>/.exec(rest);
		if (closing) {
			assert.equal(closing[1], parent.tag, `${closing[0]} closes the open element`);
			open.pop();
			at += closing[0].length;
		} else if (opening) {
			const [all, tag, attributes, empty] = opening;
			const pairs = [...attributes.matchAll(/ ([\w:-]+)="([^"]*)"/g)];
			const attrs = Object.fromEntries(pairs.map(([, name, value]) => [name, unescape(value)]));
			assert.equal(Object.keys(attrs).length, pairs.length, `an attribute twice in ${all}`);
			const element = { tag, attrs, children: [] };
			parent.children.push(element);
			if (!empty) open.push(element);
			at += all.length;
		} else {
			const text = /^[^<]+/.exec(rest);
			assert.ok(text, `not markup: ${rest.slice(0, 80)}`);
			parent.children.push(unescape(text[0]));
			at += text[0].length;
		}
	}
	assert.equal(open.length, 1, 'every element is closed');
	return root.children;
}

/** An element as parse() gives it, its attributes as texts. */
export const el = (tag, attrs = {}, ...children) => ({
	tag,
	attrs: Object.fromEntries(Object.entries(attrs).map(([name, value]) => [name, String(value)])),
	children
});

export const keyOf = (extra = {}) => ({
	id: 'K',
	x: 0,
	y: 0,
	w: 1,
	h: 1,
	legends: [],
	classes: [],
	deadState: null,
	style: null,
	badge: null,
	tooltip: null,
	name: 'a key',
	description: '',
	...extra
});

export const viewOf = (keys, extra = {}) => ({
	name: 'Probe',
	labels: mergeLabels(),
	geometry: { id: 'probe', name: 'Probe', minX: 0, minY: 0, width: 4, height: 2 },
	slots: [{ slot: 'base', layer: 'base' }],
	deadKey: null,
	deadKeyLegend: null,
	keys,
	...extra
});

export const text = (slot, value, extra = {}) => ({ slot, kind: 'text', text: value, ...extra });

export const dead = (slot, value, extra = {}) => ({ slot, kind: 'dead', text: value, ...extra });

/** A Shift output and the base output under it, stacked in the classic look. */
export const pair = (shift, base) => [text('base', base), text('shift', shift)];

/** One key drawn: its group, its button, its legends and what follows them. */
export function draw(extra = {}, options = CONTRAST, view = {}) {
	const parts = renderSvgParts(viewOf([keyOf(extra)], view), options);
	const nodes = parse(parts.keys[0]);
	assert.equal(nodes.length, 1, 'one group per key');
	const [group] = nodes;
	const [button, legends, ...after] = group.children;
	assert.equal(legends.attrs.class, 'keyviz-legends');
	return { group, button, legends: legends.children, after };
}

/** The place and size of each legend of a key. */
export const places = (extra, options) =>
	draw(extra, options).legends.map(({ attrs, children }) => ({
		text: children.join(''),
		x: Number(attrs.x),
		y: Number(attrs.y),
		size: Number(attrs['font-size'])
	}));

// ==================================
// ==================================
// ======= 1/ The keycap drawn =======
// ==================================
// ==================================

// An ISO Enter: 1.5 by 2 units, its lower row 1.25 wide from 0.25.
export const ENTER = { w: 1.5, h: 2, bottom: { x: 0.25, w: 1.25 } };

/** The outline of ENTER in key units, its corners of a given radius. */
export const enterPath = (r) => {
	const arc = (sweep, x, y) => `A ${r} ${r} 0 0 ${sweep} ${round(x)} ${round(y)}`;
	return [
		`M ${r} 0 H ${round(1.4 - r)} ${arc(1, 1.4, r)} V ${round(1.9 - r)} ${arc(1, 1.4 - r, 1.9)}`,
		`H ${round(0.25 + r)} ${arc(1, 0.25, 1.9 - r)} V ${round(0.9 + r)} ${arc(0, 0.25 - r, 0.9)}`,
		`H ${r} ${arc(1, 0, 0.9 - r)} V ${r} ${arc(1, r, 0)} Z`
	].join(' ');
};

export const crisp = { 'vector-effect': 'non-scaling-stroke' };

// ================================
// ================================
// ======= 2/ The dead keys =======
// ================================
// ================================

/** The part of a key hatched, from its classes. */
export const hatchedPart = (legends, options) => {
	const names = draw({ legends }, options).group.attrs.class.split(' ');
	const part = names.find((name) => /^keyviz-dead-(?!hatched)/.test(name));
	assert.equal(names.includes('keyviz-dead-hatched'), part !== undefined);
	return part?.replace('keyviz-dead-', '') ?? null;
};

/**
 * Bands 30 pixels apart along the key's edge, from the lower left to the upper right.
 * At 45 degrees that is 21.213 pixels across: 10.607 of band, 10.607 of the key's face.
 */
export const hatch = (width, height) => {
	const lines = [];
	for (let start = -height; start < width + 30; start += 30)
		lines.push(`M ${start} ${height} L ${start + height} 0`);
	return el('path', { class: 'keyviz-dead-hatch', 'stroke-width': 10.607, d: lines.join(' ') });
};

/** A soft change from one shade to the other, 6 pixels each side of a height. */
export const band = (id, split, [from, to]) => [
	el(
		'linearGradient',
		{
			id,
			gradientUnits: 'userSpaceOnUse',
			x1: 0,
			y1: round(split - 6),
			x2: 0,
			y2: round(split + 6)
		},
		el('stop', { offset: 0, 'stop-color': from }),
		el('stop', { offset: 1, 'stop-color': to })
	),
	el(
		'mask',
		{ id: `${id}-mask`, maskUnits: 'userSpaceOnUse', x: 0, y: 0, width: KEY, height: KEY },
		el('rect', { width: KEY, height: KEY, fill: `url(#${id})` })
	)
];

export const SHOWN = '#ffffff';

export const HIDDEN = '#000000';

// =================================
// =================================
// ======= 3/ Classic legends =======
// =================================
// =================================

/** The classes a classic legend has besides its place and its kind. */
export const classicLegends = (legends, options = CLASSIC) =>
	draw({ legends }, options).legends.map(({ attrs, children }) => [
		children.join(''),
		attrs.class.replace('keyviz-legend ', '').replaceAll('keyviz-', '')
	]);

// ==================================
// ==================================
// ======= 4/ Pairs on their ink ======
// ==================================
// ==================================

// The slots of a stacked pair on a key 90 pixels high, and what a pair keeps
// between its inks and between an ink and the edge.
export const TOP = 0.329 * KEY;

export const BOTTOM = 0.639 * KEY;

const GAP = 4;

export const EDGE = 4;

/** A pair drawn with the ink of its texts: {text: [centre, height]}, in em. */
export function onInk(shift, base, inks, extra = {}, options = CLASSIC) {
	const weights = [];
	const ink = (value, weight) => {
		weights.push(weight);
		return { centre: inks[value][0], height: inks[value][1] };
	};
	const { legends } = draw({ legends: pair(shift, base), ...extra }, { ...options, ink });
	assert.ok(weights.length > 0 && weights.every((weight) => weight === 500), 'medium type');
	return Object.fromEntries(
		legends.map(({ attrs }) => [
			attrs.class.includes('stack-top') ? 'top' : 'bottom',
			{
				y: Number(attrs.y),
				size: Number(attrs['font-size']),
				mark: attrs.class.endsWith(' keyviz-stack-mark')
			}
		])
	);
}
