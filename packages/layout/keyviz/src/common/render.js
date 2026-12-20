// packages/layout/keyviz/src/common/render.js

/**
 * ==============================================================================
 * MODULE: Renderers
 * DESCRIPTION:
 * Writes a view model as markup: renderSvg draws the keyboard, renderTable
 * gives the same data as a table. Both return strings, so they run in Node
 * (tests, server-side rendering) and in a browser alike.
 *
 * FEATURES & RATIONALE:
 * 1. SVG in key units scaled by `unit`: crisp at any size. Each key is a
 *    group holding a role="button" cap with an accessible name, and its
 *    legends; the board has one tab stop (roving tabindex, mount.js moves it).
 * 2. Legends sit where keycaps print them: base bottom left, Shift top left,
 *    AltGr bottom right, Shift+AltGr top right; a single legend is centred.
 *    Each key is a cap, a shadow and a top surface, and every legend has a
 *    size from one type scale in key units, shrunk to the room it has so it
 *    never overflows; legends of a rotated key stay upright.
 * 3. Styling is classes only (finger, hand, kind of legend, dead key), so the
 *    page's theme and keyviz.css decide colours and contrast.
 * 4. The classic look (LOOKS) draws keys as Ergopti's first site did: one
 *    large character centred on the key, a different Shift output stacked
 *    over it, the old type sizes and a deeper key edge; layers other than
 *    base and Shift go small in its corners.
 * ==============================================================================
 */

import { NARROW_NO_BREAK_MARK, NO_BREAK_MARK, escapeXml } from './text.js';
import { lPath } from './geometry.js';
import { format } from './view_model.js';
import { LOOKS, checkLook } from './legends.js';

/** Drawing constants, in key units unless named otherwise. */
export const DRAWING = Object.freeze({ unit: 60, gap: 0.1, radius: 0.12, margin: 0.08 });

/**
 * The type scale, in key units: the font size of each kind of legend before
 * it shrinks to fit. Characters alone on a key are the largest, the four
 * slots of a key share one size, words (modifiers, captions) are smaller.
 */
export const TYPE_SCALE = Object.freeze({
	single: 0.44,
	merged: 0.38,
	slot: 0.34,
	word: 0.22,
	tapHold: 0.2,
	minimum: 0.17
});

/**
 * The classic look's type scale, in key units: Ergopti's first site set a
 * key's character at 0.4 of a key, its words (Ctrl, Win, Alt) at 0.3 and the
 * space bar's caption and AltGr at 0.28, a stacked pair at 0.28; layers
 * other than base and Shift sit small in the corners.
 */
export const CLASSIC_TYPE_SCALE = Object.freeze({
	single: 0.4,
	merged: 0.4,
	slot: 0.34,
	word: 0.3,
	caption: 0.28,
	corner: 0.19,
	stacked: 0.28,
	tapHold: 0.2,
	minimum: 0.15,
	// Functional legends the first site set apart: Backspace and Delete at
	// 0.85 of a character, AltGr and Option at 0.7.
	legends: Object.freeze({ backspace: 0.34, delete: 0.34, alt_graph: 0.28, option: 0.28 })
});

// How far a key's shadow edge shows under it, in key units, per look: the
// classic look's deeper edge is the 6 % of a key its first site drew.
const DEPTH = Object.freeze({ contrast: 0.045, classic: 0.06 });
// The classic look's drop shadow, offset right and down as its first site's
// CSS box shadow (5 px and 3 px on a 52 px key); keyviz.css blurs it.
const DROP_SHADOW = Object.freeze({ x: 0.1, y: 0.06 });

// The keycap's top surface inside its cap, as on a sculpted key: a thin rim
// on the sides and top, a deeper one at the bottom.
const TOP_INSET = Object.freeze({ side: 0.055, top: 0.035, bottom: 0.1 });
// The classic look's keys are flat CSS boxes: no rim, their legends centred
// on the whole key, and corners a fifth of the board's padding (a fiftieth of
// the keyboard's sixteen keys), 0.064 of a key.
const FLAT = Object.freeze({ side: 0, top: 0, bottom: 0 });
const CLASSIC_DRAWING = Object.freeze({ radius: 0.064 });
const CLASSIC_LINE_SHIFT = 0.04;

// The banner and the rim, in key units: the band's height and inset from the
// key's foot, its words' largest size, the rim's inset.
const DEAD_BANNER = Object.freeze({ height: 0.15, foot: 0.04, side: 0.05, size: 0.11 });
const DEAD_RIM_INSET = 0.07;
// The gallery marks' sizes, in key units.
const DEAD_FOLD = 0.24;
const DEAD_TEXTURE = Object.freeze({ hatch: 0.1, dots: 0.11, dot: 0.03 });

/**
 * One dead-key mark's drawing: what it adds over the cap and over the
 * legends, from the key's top surface (`width`, `height`, `r`, in pixels).
 * @typedef {{mark: string, over?: string}} DeadDrawing
 */

// Circles laid on a grid, as one path.
function dotGrid(width, height, step, radius) {
	const parts = [];
	for (let y = step / 2; y < height; y += step)
		for (let x = step / 2; x < width; x += step)
			parts.push(
				`M ${n(x - radius)} ${n(y)} a ${n(radius)} ${n(radius)} 0 1 0 ${n(2 * radius)} 0 ` +
					`a ${n(radius)} ${n(radius)} 0 1 0 ${n(-2 * radius)} 0`
			);
	return parts.join(' ');
}

// Diagonal lines across the box, as one path.
function hatchLines(width, height, step) {
	const parts = [];
	for (let start = -height; start < width; start += step)
		parts.push(`M ${n(start)} ${n(height)} L ${n(start + height)} 0`);
	return parts.join(' ');
}

// An inset rounded rectangle of the given class.
function insetRect(className, width, height, r, inset, extra = '') {
	return (
		`<rect class="${className}" x="${n(inset)}" y="${n(inset)}" width="${n(width - 2 * inset)}" ` +
		`height="${n(height - 2 * inset)}" rx="${n(Math.max(r - inset, 0))}"${extra}/>`
	);
}

/**
 * How a dead key is marked, besides its accessible name (« dead key » in the
 * page's language, in the key's name): one drawing per mark, the first the
 * default. `corner`, a corner of the dead-key colour; `banner`, a band along
 * the key's foot with the words; `rim`, a dashed inner rim, the words in the
 * key's tooltip. The gallery of 2026-12-20, one of them to keep: `engraved`, a
 * hollow face with an inner bevel; `glow`, a soft inner glow in the key's hue;
 * `split`, the lower right half in the key's face; `lower`, the lower half in
 * it; `dotted`, a dotted circle, the typographic base of a combining accent;
 * `dogear`, a folded corner; `double`, a thin inner line in the hue's light
 * tone; `hatched` and `dots`, a texture in the hue; `chevron`, « › » in the
 * free corner, another key to come; `frosted`, a glass face; `pulse`, a dot in
 * the hue whose ring breathes on hover and focus (still under reduced motion).
 * @type {Readonly<Record<string, (key: {width: number, height: number, r: number, unit: number, clip: string, outline: string, words: string, label: string}) => DeadDrawing>>}
 */
const DEAD_DRAWINGS = Object.freeze({
	corner: ({ width, r, unit }) => ({
		mark: `<path class="keyviz-dead-mark" d="M ${n(width - 0.26 * unit)} 0 H ${n(width - r)} A ${r} ${r} 0 0 1 ${n(width)} ${r} V ${n(0.26 * unit)} Z"/>`
	}),
	banner: ({ width, height, unit, words, label }) => {
		const bandX = DEAD_BANNER.side * unit;
		const bandW = width - 2 * bandX;
		const bandH = DEAD_BANNER.height * unit;
		const bandY = height - (DEAD_BANNER.foot + DEAD_BANNER.height) * unit;
		const size = Math.min(DEAD_BANNER.size * unit, (bandW - 0.04 * unit) / textEms(label));
		return {
			mark: `<rect class="keyviz-dead-banner" x="${n(bandX)}" y="${n(bandY)}" width="${n(bandW)}" height="${n(bandH)}" rx="${n(0.03 * unit)}"/>`,
			over:
				`<text class="keyviz-dead-banner-text" x="${n(width / 2)}" y="${n(bandY + bandH / 2)}" font-size="${n(size)}" ` +
				`text-anchor="middle" dominant-baseline="central">${words}</text>`
		};
	},
	rim: ({ width, height, r, unit, words }) => ({
		mark:
			insetRect('keyviz-dead-rim', width, height, r, DEAD_RIM_INSET * unit) +
			`<title>${words}</title>`
	}),
	engraved: ({ width, height, r, unit, clip }) => ({
		mark:
			`<linearGradient id="${clip}-bevel" x1="0" y1="0" x2="1" y2="1">` +
			'<stop offset="0" stop-color="#000000" stop-opacity="0.6"/>' +
			'<stop offset="0.55" stop-color="#000000" stop-opacity="0.1"/>' +
			'<stop offset="1" stop-color="#ffffff" stop-opacity="0.45"/></linearGradient>' +
			insetRect(
				'keyviz-dead-bevel',
				width,
				height,
				r,
				0.035 * unit,
				` style="stroke: url(#${clip}-bevel)" stroke-width="${n(0.05 * unit)}"`
			)
	}),
	glow: ({ width, height, r, unit, clip, outline }) => ({
		mark:
			`<clipPath id="${clip}">${outline}</clipPath>` +
			`<filter id="${clip}-blur" x="-0.2" y="-0.2" width="1.4" height="1.4">` +
			`<feGaussianBlur stdDeviation="${n(0.045 * unit)}"/></filter>` +
			`<g clip-path="url(#${clip})"><rect class="keyviz-dead-glow" width="${n(width)}" height="${n(height)}" ` +
			`rx="${n(r)}" stroke-width="${n(0.14 * unit)}" filter="url(#${clip}-blur)"/></g>`
	}),
	split: ({ width, height, clip, outline }) => ({
		mark:
			`<clipPath id="${clip}">${outline}</clipPath>` +
			`<path class="keyviz-dead-half" clip-path="url(#${clip})" d="M ${n(width)} 0 V ${n(height)} H 0 Z"/>`
	}),
	lower: ({ width, height, clip, outline }) => ({
		mark:
			`<clipPath id="${clip}">${outline}</clipPath>` +
			`<rect class="keyviz-dead-half" clip-path="url(#${clip})" y="${n(height / 2)}" width="${n(width)}" height="${n(height / 2)}"/>` +
			`<path class="keyviz-dead-seam" d="M 0 ${n(height / 2)} H ${n(width)}"/>`
	}),
	dotted: ({ width, height, unit }) => ({
		mark:
			`<circle class="keyviz-dead-base" cx="${n(width / 2)}" cy="${n(height / 2)}" r="${n(0.27 * unit)}" ` +
			`stroke-width="${n(0.045 * unit)}" stroke-dasharray="0 ${n(0.085 * unit)}"/>`
	}),
	dogear: ({ width, unit, clip }) => {
		const s = DEAD_FOLD * unit;
		const corner = width - s;
		return {
			mark:
				`<linearGradient id="${clip}-fold" x1="0" y1="1" x2="1" y2="0">` +
				'<stop offset="0" stop-color="#ffffff" stop-opacity="0.05"/>' +
				'<stop offset="1" stop-color="#ffffff" stop-opacity="0.55"/></linearGradient>' +
				`<path class="keyviz-dead-fold-cut" d="M ${n(corner - 1)} -1 H ${n(width + 1)} V ${n(s + 1)} Z"/>` +
				`<path class="keyviz-dead-fold-shadow" d="M ${n(corner)} 0 V ${n(s)} H ${n(width)} Z" ` +
				`transform="translate(${n(-0.025 * unit)} ${n(0.03 * unit)})"/>` +
				`<path class="keyviz-dead-fold" d="M ${n(corner)} 0 V ${n(s)} H ${n(width)} Z"/>` +
				`<path d="M ${n(corner)} 0 V ${n(s)} H ${n(width)} Z" fill="url(#${clip}-fold)" pointer-events="none"/>`
		};
	},
	double: ({ width, height, r, unit }) => ({
		mark: insetRect(
			'keyviz-dead-line',
			width,
			height,
			r,
			0.055 * unit,
			` stroke-width="${n(0.024 * unit)}"`
		)
	}),
	hatched: ({ width, height, unit, clip, outline }) => ({
		mark:
			`<clipPath id="${clip}">${outline}</clipPath>` +
			`<path class="keyviz-dead-texture" clip-path="url(#${clip})" stroke-width="${n(0.03 * unit)}" ` +
			`d="${hatchLines(width, height, DEAD_TEXTURE.hatch * unit)}"/>`
	}),
	dots: ({ width, height, unit, clip, outline }) => ({
		mark:
			`<clipPath id="${clip}">${outline}</clipPath>` +
			`<path class="keyviz-dead-dots" clip-path="url(#${clip})" ` +
			`d="${dotGrid(width, height, DEAD_TEXTURE.dots * unit, DEAD_TEXTURE.dot * unit)}"/>`
	}),
	chevron: ({ width, unit }) => {
		const x = width - 0.17 * unit;
		const y = 0.15 * unit;
		const a = 0.05 * unit;
		return {
			mark:
				`<path class="keyviz-dead-chevron" stroke-width="${n(0.03 * unit)}" ` +
				`d="M ${n(x - a)} ${n(y - a)} L ${n(x)} ${n(y)} L ${n(x - a)} ${n(y + a)} ` +
				`M ${n(x - a + 0.065 * unit)} ${n(y - a)} L ${n(x + 0.065 * unit)} ${n(y)} L ${n(x - a + 0.065 * unit)} ${n(y + a)}"/>`
		};
	},
	frosted: ({ width, height, r, unit, clip, outline }) => ({
		mark:
			`<clipPath id="${clip}">${outline}</clipPath>` +
			`<linearGradient id="${clip}-glass" x1="0" y1="0" x2="0" y2="1">` +
			'<stop offset="0" stop-color="#ffffff" stop-opacity="0.2"/>' +
			'<stop offset="0.45" stop-color="#ffffff" stop-opacity="0.06"/>' +
			'<stop offset="1" stop-color="#ffffff" stop-opacity="0.1"/></linearGradient>' +
			`<rect clip-path="url(#${clip})" width="${n(width)}" height="${n(height)}" fill="url(#${clip}-glass)" pointer-events="none"/>` +
			`<path class="keyviz-dead-shine" stroke-width="${n(0.02 * unit)}" d="M ${n(r + 0.03 * unit)} ${n(0.03 * unit)} H ${n(width - r - 0.03 * unit)}"/>` +
			insetRect(
				'keyviz-dead-frost',
				width,
				height,
				r,
				0.02 * unit,
				` stroke-width="${n(0.012 * unit)}"`
			)
	}),
	pulse: ({ width, height, r, unit }) => ({
		mark:
			`<circle class="keyviz-dead-dot" cx="${n(width - 0.14 * unit)}" cy="${n(0.14 * unit)}" r="${n(0.045 * unit)}"/>` +
			insetRect(
				'keyviz-dead-pulse',
				width,
				height,
				r,
				0.04 * unit,
				` stroke-width="${n(0.03 * unit)}"`
			)
	})
});
export const DEAD_MARKS = Object.freeze(Object.keys(DEAD_DRAWINGS));
// Legends keep this padding from the edges of the top surface.
const PADDING = 0.1;

// Where each slot's legend is centred on the top surface, as fractions of it:
// base bottom left, Shift top left, AltGr bottom right, Shift AltGr top right.
const SLOT_POSITIONS = Object.freeze({
	base: { x: 0.28, y: 0.72 },
	shift: { x: 0.28, y: 0.3 },
	option: { x: 0.72, y: 0.72 },
	shift_option: { x: 0.72, y: 0.3 },
	hold: { x: 0.5, y: 0.3 },
	tap: { x: 0.5, y: 0.72 },
	single: { x: 0.5, y: 0.5 }
});
// A legend that fills its column (two slots typing the same) sits midway.
const SPAN_POSITIONS = Object.freeze({ left: { x: 0.28, y: 0.5 }, right: { x: 0.72, y: 0.5 } });
// The classic look's stacked pair, as fractions of the key's height: the
// first site's line boxes of 0.7 of a character, centred 0.329 and 0.639 down.
const STACK_POSITIONS = Object.freeze({ top: { x: 0.5, y: 0.329 }, bottom: { x: 0.5, y: 0.639 } });
// A stacked mark (a spacing diacritic such as « ¨ », a superscript, « _ »):
// its weight for the ink measure, the smallest gap between the pair's inks
// and between an ink and the key's edge, in key units, and the step its size
// shrinks by until the pair keeps that gap.
const STACK_MARK = Object.freeze({ weight: 500, gap: 0.04, edge: 0.04, shrink: 0.92 });
// Plain punctuation keeps the first site's stacked line boxes (« : » over
// « . »); letters and digits are never marks.
const NOT_MARK = /[\p{L}\p{Nd}\p{Po}]/u;
const MARK = /^[\p{Sk}\p{Lm}\p{Pc}\p{So}\p{Lo}\p{No}\p{Sm}\p{Ps}\p{Pe}\p{Pi}\p{Pf}]$/u;
// Ink smaller than this share of the em, and off its centre by more than
// this, makes a symbol a mark: it shows small, high or low, in its slot.
const MARK_INK = Object.freeze({ height: 0.5, offset: 0.15 });
// The classic look's corners: where the layers other than the centred one
// sit, as fractions of the key's first unit.
const CORNER_POSITIONS = Object.freeze({
	shift: { x: 0.2, y: 0.22 },
	shift_option: { x: 0.8, y: 0.22 },
	option: { x: 0.8, y: 0.78 },
	right: { x: 0.8, y: 0.5 }
});

const n = (value) => Number(value.toFixed(3));

/** The width of a text in ems, from the kind of each character. */
export function textEms(text) {
	let ems = 0;
	for (const char of Array.from(text)) {
		const code = char.codePointAt(0);
		if (code >= 0x300 && code <= 0x36f) continue;
		if (
			code >= 0x1100 &&
			/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/u.test(char)
		)
			ems += 1;
		else if (/[\p{Lu}MW@%]/u.test(char)) ems += 0.72;
		else if (/[\p{Ll}\p{N}]/u.test(char)) ems += 0.56;
		else ems += 0.7;
	}
	return Math.max(ems, 0.5);
}

/** The scale step of a legend. */
function scaleStep(entry, scale) {
	if (entry.slot === 'tap' || entry.slot === 'hold') return 'tapHold';
	if (entry.corner) return 'corner';
	if (entry.stack) return 'stacked';
	// A caption (the layout's name on the space bar) is a main legend, shrunk to fit.
	if (entry.kind === 'caption') return Object.hasOwn(scale, 'caption') ? 'caption' : 'single';
	if (entry.slot === 'single') return Array.from(entry.text).length <= 2 ? 'single' : 'word';
	if (entry.span) return 'merged';
	return 'slot';
}

/**
 * The font size of a legend, shrunk until it fits the room it has, and the
 * forced length when even the smallest size would overflow. The scale is
 * TYPE_SCALE, or CLASSIC_TYPE_SCALE for the classic look.
 * @returns {{size: number, length: number|null, step: string}} Sizes in pixels.
 */
export function fitLegend(entry, room, unit, scale = TYPE_SCALE) {
	const step = scaleStep(entry, scale);
	const wanted = (scale.legends?.[entry.legend] ?? scale[step]) * unit;
	const minimum = scale.minimum * unit;
	const ems = textEms(entry.text);
	const size = Math.max(minimum, Math.min(wanted, room / ems));
	return { size, length: ems * size > room ? room : null, step };
}

/** A legend's text, its space stand-ins in their own fainter spans. */
function legendContent(text) {
	const chars = Array.from(text);
	if (chars.length < 2) return escapeXml(text);
	return chars
		.map((char) =>
			char === NO_BREAK_MARK
				? `<tspan class="keyviz-mark">${escapeXml(char)}</tspan>`
				: escapeXml(char)
		)
		.join('');
}

/**
 * The legends of a key as the look places them. The classic look centres the
 * character of the key's first layer, as a keycap prints it; a Shift output
 * that is not simply its capital stacks above it, as the first site printed
 * its punctuation (« : » over « . »), the no-break space it may type unmarked;
 * a Shift output that is the same character once that space is left out
 * leaves the base alone. Other layers go to the corners, small. Any other
 * look keeps the slots.
 */
function arrange(legends, classic) {
	if (!classic) return legends;
	const primary = legends.find(
		(entry) => (entry.slot === 'base' && entry.span !== 'right') || entry.span === 'left'
	);
	if (!primary || legends.some((entry) => entry.slot === 'tap' || entry.slot === 'hold'))
		return legends;
	const shift = primary.span === 'left' ? null : legends.find((entry) => entry.slot === 'shift');
	const shiftText = shift ? unmarked(shift.text) : null;
	const stacked = shift !== null && shift !== undefined && shiftText !== primary.text;
	return legends.flatMap((entry) => {
		if (entry === primary)
			return stacked
				? [{ ...entry, slot: 'single', span: undefined, stack: 'bottom' }]
				: [{ ...entry, slot: 'single', span: undefined }];
		if (entry === shift)
			return stacked ? [{ ...entry, slot: 'single', text: shiftText, stack: 'top' }] : [];
		return [{ ...entry, corner: entry.span === 'right' ? 'right' : entry.slot }];
	});
}

/** A legend's text without its no-break space marks, unless it is nothing else. */
function unmarked(text) {
	const kept = text.split(NARROW_NO_BREAK_MARK).join('').split(NO_BREAK_MARK).join('');
	return kept === '' ? text : kept;
}

/** Whether a stacked text is a mark, from its ink measured in em. */
function isMark(text, ink) {
	const chars = Array.from(text);
	if (chars.length !== 1 || !MARK.test(text)) return false;
	if (NOT_MARK.test(text) && !/\p{Lm}/u.test(text)) return false;
	return ink.height < MARK_INK.height && Math.abs(ink.centre) > MARK_INK.offset;
}

/**
 * Where a stacked pair goes when the page can measure ink (drawing.ink): a mark
 * is drawn at a character's size with its ink centred in its slot, a text
 * keeps the first site's line box; marks, then both, shrink until the inks
 * keep their gap, and the pair stays inside the key.
 * @returns {Map<string, {ty: number, size: number, mark: boolean}>} By stack (top, bottom).
 */
function placeStack(entries, ink, box, unit, singleSize, minimum) {
	const placed = new Map();
	const parts = entries.map((entry) => {
		const metrics = ink(entry.text, STACK_MARK.weight);
		const mark = isMark(entry.text, metrics);
		const slot = box.y + STACK_POSITIONS[entry.stack].y * box.h;
		return { entry, metrics, mark, slot, size: mark ? singleSize(entry) : entry.size };
	});
	// The ink centre of a part, in the key's coordinates (y down), kept inside
	// the key with its edge margin.
	const edge = STACK_MARK.edge * unit;
	const centreOf = (part) => {
		const centre = part.mark ? part.slot : part.slot - part.metrics.centre * part.size;
		const half = (part.metrics.height * part.size) / 2;
		const low = box.y + edge + half;
		const high = box.y + box.h - edge - half;
		return Math.min(Math.max(centre, low), Math.max(low, high));
	};
	const inkOf = (part) => {
		const half = (part.metrics.height * part.size) / 2;
		return { top: centreOf(part) - half, bottom: centreOf(part) + half };
	};
	const top = parts.find((part) => part.entry.stack === 'top');
	const bottom = parts.find((part) => part.entry.stack === 'bottom');
	const gap = () => inkOf(bottom).top - inkOf(top).bottom;
	// Marks shrink back to a text's size first, then both, to the smallest
	// legend, until the inks keep their gap (two tall glyphs, « ฿ » over « ₿ »).
	const floor = (part) => (part.mark && part.size > part.entry.size ? part.entry.size : minimum);
	while (top && bottom && gap() < STACK_MARK.gap * unit) {
		const marks = parts.filter((part) => part.mark && part.size > part.entry.size);
		const shrinkable = marks.length ? marks : parts.filter((part) => part.size > minimum);
		if (shrinkable.length === 0) break;
		for (const part of shrinkable) part.size = Math.max(floor(part), part.size * STACK_MARK.shrink);
	}
	for (const part of parts)
		placed.set(part.entry.stack, {
			ty: centreOf(part) + part.metrics.centre * part.size,
			size: part.size,
			mark: part.mark
		});
	return placed;
}

/** One key's group. */
function renderKey(key, drawing, origin, focusId) {
	const { unit, gap, radius } = drawing;
	const inset = drawing.look === 'classic' ? FLAT : TOP_INSET;
	const x = (key.x - origin.minX) * unit;
	const y = (key.y - origin.minY) * unit;
	const transforms = [];
	if (key.r) {
		const rx = (key.rx - origin.minX) * unit;
		const ry = (key.ry - origin.minY) * unit;
		transforms.push(`rotate(${n(key.r)} ${n(rx)} ${n(ry)})`);
	}
	transforms.push(`translate(${n(x + (gap * unit) / 2)} ${n(y + (gap * unit) / 2)})`);
	const width = (key.w - gap) * unit;
	const height = (key.h - gap) * unit;
	const classes = ['keyviz-key', ...key.classes];
	if (key.finger) classes.push(`keyviz-finger-${key.finger}`);
	if (key.hand) classes.push(`keyviz-hand-${key.hand}`);
	if (key.deadState) classes.push('keyviz-dead');
	if (key.modifier) classes.push('keyviz-modifier');
	const attributes = [
		`class="${escapeXml(classes.join(' '))}"`,
		`data-key-id="${escapeXml(key.id)}"`,
		key.source ? `data-code="${escapeXml(key.source)}"` : '',
		key.deadState ? `data-dead-state="${escapeXml(key.deadState)}"` : '',
		key.modifier ? `data-modifier="${escapeXml(key.modifier)}"` : '',
		`transform="${transforms.join(' ')}"`
	].filter(Boolean);
	// The button holds the cap alone: its legends sit beside it, hidden from
	// assistive technology, so its name (every layer said in words) is not
	// compared with the bare glyphs it shows (WCAG 2.5.3).
	const pressed = key.deadState ? key.active : key.toggle ? key.active : null;
	const button = [
		'class="keyviz-button"',
		'role="button"',
		`tabindex="${key.id === focusId ? 0 : -1}"`,
		`aria-label="${escapeXml(key.name)}"`,
		key.description ? `aria-description="${escapeXml(key.description)}"` : '',
		pressed === null || pressed === undefined ? '' : `aria-pressed="${pressed ? 'true' : 'false'}"`
	].filter(Boolean);
	const r = n(radius * unit);
	const depth = n(DEPTH[drawing.look] * unit);
	let shape;
	let top = '';
	// One outline, drawn as the shadow, the cap and (classic) the mask that
	// keeps the shadows outside the cap.
	const outline = (className, extra = '') =>
		key.bottom
			? `<path class="${className}" d="${lPath(key, { gap, radius }).d}"${extra} vector-effect="non-scaling-stroke"/>`
			: `<rect class="${className}" width="${n(width)}" height="${n(height)}" rx="${r}"${extra}/>`;
	const scaled = (offsetX, offsetY) =>
		key.bottom
			? ` transform="translate(${offsetX} ${offsetY}) scale(${unit})"`
			: ` transform="translate(${offsetX} ${offsetY})"`;
	if (drawing.look === 'classic') {
		// The first site's keys were CSS boxes: their shadows (a drop shadow and
		// the key's coloured edge) never showed under a translucent key, so a
		// mask cut to the cap keeps them outside it.
		const maskId = `${drawing.id}-mask-${key.id}`;
		const reach = n(unit);
		const drop = DROP_SHADOW;
		shape =
			`<mask id="${escapeXml(maskId)}" maskUnits="userSpaceOnUse" x="${-reach}" y="${-reach}" ` +
			`width="${n(width + 2 * reach)}" height="${n((key.h - gap) * unit + 2 * reach)}">` +
			`<rect x="${-reach}" y="${-reach}" width="${n(width + 2 * reach)}" height="${n((key.h - gap) * unit + 2 * reach)}" fill="#ffffff"/>` +
			outline('keyviz-mask-cut', ` fill="#000000"${scaled(0, 0)}`) +
			'</mask>' +
			`<g mask="url(#${escapeXml(maskId)})">` +
			outline('keyviz-drop', scaled(n(drop.x * unit), n(drop.y * unit))) +
			outline('keyviz-shadow', scaled(0, depth)) +
			'</g>' +
			outline('keyviz-cap', scaled(0, 0));
	} else if (key.bottom) {
		shape = outline('keyviz-shadow', scaled(0, depth)) + outline('keyviz-cap', scaled(0, 0));
	} else {
		shape = outline('keyviz-shadow', ` y="${depth}"`) + outline('keyviz-cap');
		top =
			`<rect class="keyviz-top" x="${n(inset.side * unit)}" y="${n(inset.top * unit)}" ` +
			`width="${n(width - 2 * inset.side * unit)}" height="${n(height - (inset.top + inset.bottom) * unit)}" ` +
			`rx="${n(Math.max(radius - inset.side, 0.04) * unit)}"/>`;
	}
	const { mark, over: banner = '' } = key.deadState
		? DEAD_DRAWINGS[drawing.deadMark]({
				width,
				height,
				r: Number(r),
				unit,
				clip: escapeXml(`${drawing.id}-dead-${key.id}`),
				outline: outline('keyviz-dead-clip', scaled(0, 0)),
				words: escapeXml(drawing.deadLabel),
				label: drawing.deadLabel
			})
		: { mark: '' };
	// The surface the legends sit on: the top of the key (the upper row of an
	// ISO Enter), less the rim.
	const surfaceX = inset.side * unit;
	const surfaceY = inset.top * unit;
	const surfaceW = width - 2 * inset.side * unit;
	const surfaceH = (key.bottom ? 1 - gap : key.h - gap) * unit - (inset.top + inset.bottom) * unit;
	// Slot legends keep a keycap's first unit, centred on a wide key.
	const slotW = Math.min(surfaceW, (1.5 - gap) * unit - 2 * inset.side * unit);
	const slotH = Math.min(surfaceH, (1 - gap) * unit - (inset.top + inset.bottom) * unit);
	const slotX = surfaceX + (surfaceW - slotW) / 2;
	const slotY = surfaceY + (surfaceH - slotH) / 2;
	const pad = PADDING * unit;
	const classic = drawing.look === 'classic';
	const scale = classic ? CLASSIC_TYPE_SCALE : TYPE_SCALE;
	const arranged = arrange(key.legends, classic);
	// A stacked pair measured on its ink, when the page gives a way to measure it.
	let stackPlaces = null;
	const stacked = arranged.filter((entry) => entry.stack);
	if (classic && drawing.ink && stacked.length) {
		const room = surfaceW - 2 * pad;
		stackPlaces = placeStack(
			stacked.map((entry) => ({ ...entry, size: fitLegend(entry, room, unit, scale).size })),
			drawing.ink,
			{ y: surfaceY, h: surfaceH },
			unit,
			(entry) => fitLegend({ ...entry, stack: undefined }, room, unit, scale).size,
			scale.minimum * unit
		);
	}
	const texts = arranged.map((entry) => {
		const whole = entry.slot === 'single';
		const position = entry.stack
			? STACK_POSITIONS[entry.stack]
			: entry.corner
				? CORNER_POSITIONS[entry.corner]
				: entry.span
					? SPAN_POSITIONS[entry.span]
					: SLOT_POSITIONS[entry.slot];
		const boxX = whole ? surfaceX : slotX;
		const boxY = whole ? surfaceY : slotY;
		const boxW = whole ? surfaceW : slotW;
		const boxH = whole ? surfaceH : slotH;
		const tx = boxX + position.x * boxW;
		let ty = boxY + position.y * boxH;
		const half = entry.slot === 'single' || entry.slot === 'tap' || entry.slot === 'hold';
		const room = entry.corner ? boxW * 0.4 - pad / 2 : half ? boxW - 2 * pad : boxW / 2 - pad;
		const fit = fitLegend(entry, room, unit, scale);
		const place = entry.stack ? stackPlaces?.get(entry.stack) : undefined;
		if (place) {
			ty = place.ty;
			fit.size = place.size;
		}
		// The first site centred each legend's line box, which sits 0.04 of
		// its size above the em box an SVG central baseline centres.
		// A stacked pair's positions are the first site's glyph centres already.
		if (classic && !entry.stack) ty -= CLASSIC_LINE_SHIFT * fit.size;
		const legendClasses = [
			'keyviz-legend',
			`keyviz-slot-${entry.slot}`,
			`keyviz-kind-${entry.kind}`,
			`keyviz-size-${fit.step}`
		];
		if (entry.span) legendClasses.push(`keyviz-span-${entry.span}`);
		if (entry.corner) legendClasses.push('keyviz-corner');
		if (entry.stack) legendClasses.push('keyviz-stacked', `keyviz-stack-${entry.stack}`);
		if (place?.mark) legendClasses.push('keyviz-stack-mark');
		if (entry.legend) legendClasses.push(`keyviz-fn-${entry.legend}`);
		const upright = key.r ? ` transform="rotate(${n(-key.r)} ${n(tx)} ${n(ty)})"` : '';
		const length = fit.length
			? ` textLength="${n(fit.length)}" lengthAdjust="spacingAndGlyphs"`
			: '';
		return (
			`<text class="${legendClasses.join(' ')}" x="${n(tx)}" y="${n(ty)}" font-size="${n(fit.size)}" ` +
			`text-anchor="middle" dominant-baseline="central"${length}${upright}>${legendContent(entry.text)}</text>`
		);
	});
	return (
		`<g ${attributes.join(' ')}><g ${button.join(' ')}>${shape}${top}${mark}</g>` +
		`<g class="keyviz-legends" aria-hidden="true">${texts.join('')}${banner}</g></g>`
	);
}

/**
 * The keyboard as one SVG element.
 * @param {object} view - From buildViewModel.
 * @param {{unit?: number, gap?: number, radius?: number, margin?: number, focusId?: string, id?: string, look?: string, deadMark?: string, ink?: Function}} [options] -
 *   Drawing sizes, the focused key, the id prefix, the look (LOOKS, `contrast` by default),
 *   the dead-key mark (DEAD_MARKS, `corner` by default) and, in a browser, `ink(text,
 *   weight)` → {centre, height}: a glyph's ink in em of the legend font, centre above the
 *   em box's middle, which places the classic look's stacked marks on their ink.
 * @returns {string} The SVG markup.
 */
export function renderSvg(view, options = {}) {
	const drawing = {
		...DRAWING,
		...(options.look === 'classic' ? CLASSIC_DRAWING : {}),
		...options,
		id: options.id ?? 'keyviz',
		look: checkLook(options.look ?? LOOKS[0]),
		deadMark: options.deadMark ?? DEAD_MARKS[0],
		deadLabel: view.labels.deadKey
	};
	if (!DEAD_MARKS.includes(drawing.deadMark))
		throw new Error(`keyviz: unknown dead-key mark « ${drawing.deadMark} »`);
	const { unit } = drawing;
	const margin = drawing.margin * unit;
	const width = n(view.geometry.width * unit + 2 * margin);
	const height = n(view.geometry.height * unit + 2 * margin);
	const focusId =
		options.focusId ?? view.keys.find((key) => !key.classes.includes('keyviz-blank'))?.id;
	const label = format(view.labels.keyboard, { name: view.name });
	const { id } = drawing;
	const keys = view.keys.map((key) =>
		renderKey(
			{ ...key, active: key.deadState ? key.deadState === view.deadKey : key.active },
			drawing,
			view.geometry,
			focusId
		)
	);
	const classes = [
		'keyviz',
		`keyviz-geometry-${view.geometry.id}`,
		`keyviz-look-${drawing.look}`,
		`keyviz-mark-${drawing.deadMark}`
	];
	if (view.deadKey !== null) classes.push('keyviz-dead-mode');
	return (
		`<svg xmlns="http://www.w3.org/2000/svg" class="${classes.join(' ')}" viewBox="${n(-margin)} ${n(-margin)} ${width} ${height}" ` +
		`style="--keyviz-units: ${n(view.geometry.width)}" role="group" aria-label="${escapeXml(label)}" ` +
		`aria-describedby="${escapeXml(id)}-instructions">` +
		`<desc id="${escapeXml(id)}-instructions">${escapeXml(view.labels.instructions)}</desc>` +
		keys.join('') +
		'</svg>'
	);
}

/**
 * The same data as a table: one row per key that shows something.
 * @param {object} view - From buildViewModel.
 * @returns {string} The table markup.
 */
export function renderTable(view) {
	const { labels } = view;
	const caption =
		view.deadKey === null
			? format(labels.tableCaption, { name: view.name })
			: format(labels.tableDeadCaption, { name: view.name, key: view.deadKeyLegend });
	const columns = view.slots.map(({ slot, layer }) => ({
		slot,
		label: labels.layers[layer] ?? layer
	}));
	const head = columns.map((column) => `<th scope="col">${escapeXml(column.label)}</th>`).join('');
	const rows = [];
	for (const key of view.keys) {
		const characters = key.legends.filter(
			(entry) => entry.kind === 'text' || entry.kind === 'dead'
		);
		if (characters.length === 0) continue;
		// The first column names the row: what the key types on its first layer.
		const cells = columns.map((column, index) => {
			const entry = characters.find((candidate) => candidate.slot === column.slot);
			const tag = index === 0 ? 'th scope="row"' : 'td';
			const close = index === 0 ? 'th' : 'td';
			if (!entry) return `<${tag}>${index === 0 ? escapeXml(labels.empty) : ''}</${close}>`;
			const text = entry.kind === 'dead' ? `${entry.text} (${labels.deadKey})` : entry.text;
			return `<${tag}>${escapeXml(text)}</${close}>`;
		});
		rows.push(`<tr data-row-key="${escapeXml(key.id)}">${cells.join('')}</tr>`);
	}
	return (
		`<table class="keyviz-table"><caption>${escapeXml(caption)}</caption>` +
		`<thead><tr>${head}</tr></thead><tbody>${rows.join('')}</tbody></table>`
	);
}
