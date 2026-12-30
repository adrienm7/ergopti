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
 * ==============================================================================
 */

import { NO_BREAK_MARK, escapeXml } from './text.js';
import { lPath } from './geometry.js';
import { format } from './view_model.js';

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

// A page's badge on a key (keys[id].badge), in key units: its centre's
// distance from the key's top left corner, its radius and its type size.
const BADGE = Object.freeze({ inset: 0.08, radius: 0.17, size: 0.2 });

// How far a key's shadow edge shows under it, in key units.
const DEPTH = 0.045;

// The keycap's top surface inside its cap, as on a sculpted key: a thin rim
// on the sides and top, a deeper one at the bottom.
const TOP_INSET = Object.freeze({ side: 0.055, top: 0.035, bottom: 0.1 });

// A dead key's stripes, as a striped progress bar's (maintainer, 2026-12-29): bands at
// 45 degrees as wide as the gaps between them. In key units: how far one band starts
// from the next along the key's edge, and the half height of the soft change where a
// half-striped key turns to its plain face. A band is measured across, at 45 degrees.
const DEAD_STRIPES = Object.freeze({ step: 0.3, fade: 0.06 });
const STRIPE_WIDTH = DEAD_STRIPES.step / 2 / Math.SQRT2;
// Where a half-striped key splits, as a fraction of its height.
const DEAD_SPLIT = 0.5;
// The slots drawn on the upper half of a key; the others sit on its lower half.
const UPPER_SLOTS = new Set(['shift', 'shift_option', 'hold']);
// The size of the legend of a key less than a unit high, as a share of its surface.
const SHORT_KEY_LEGEND = 0.85;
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

const n = (value) => Number(value.toFixed(3));

/**
 * The width of a text in ems, from the kind of each character.
 * @param {string} text
 * @returns {number}
 */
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
		// Per thousand and per ten thousand, the widest signs a layout types.
		else if (code === 0x2030) ems += 1.35;
		else if (code === 0x2031) ems += 1.75;
		else if (/[\p{Lu}MW@%]/u.test(char)) ems += 0.72;
		else if (/[\p{Ll}\p{N}]/u.test(char)) ems += 0.56;
		else ems += 0.7;
	}
	return Math.max(ems, 0.5);
}

// A functional legend spelled in letters, such as Fn or F1, and not by a sign.
const FUNCTION_NAME = /^\p{L}[\p{L}\p{N}]+$/u;
const functionText = (entry) => (entry.kind === 'function' ? entry.text : '');

/** The scale step of a legend. */
function scaleStep(entry) {
	if (entry.slot === 'tap' || entry.slot === 'hold') return 'tapHold';
	// A caption (the layout's name on the space bar) is a main legend, shrunk to fit.
	if (entry.captionSize) return entry.captionSize;
	if (entry.kind === 'caption') return 'single';
	// A function's name in letters (Fn, F1) is a word beside Ctrl and F10, however short.
	if (entry.slot === 'single')
		return Array.from(entry.text).length <= 2 && !FUNCTION_NAME.test(functionText(entry))
			? 'single'
			: 'word';
	if (entry.span) return 'merged';
	return 'slot';
}

/**
 * The font size of a legend, shrunk until it fits the room it has, and the
 * forced length when even the smallest size would overflow. The scale is
 * TYPE_SCALE; `width` measures the legend.
 * @param {object} entry - The legend, from the view model.
 * @param {number} room - Pixels it may take across.
 * @param {number} unit - Pixels of one key unit.
 * @param {(entry: object) => (number|undefined)} [width] - Its width in ems, when measured.
 * @returns {{size: number, length: number|null, step: string}} Sizes in pixels.
 */
export function fitLegend(entry, room, unit, width) {
	const step = scaleStep(entry);
	const wanted = TYPE_SCALE[step] * unit;
	const minimum = TYPE_SCALE.minimum * unit;
	const ems = width?.(entry) ?? textEms(entry.text);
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
 * Which part of a key its dead outputs hatch: the half of each dead output it
 * shows (the upper half for Shift, the lower for the base, as the legends sit),
 * the whole face when a dead output fills the key or both halves are dead.
 * @param {object[]} legends - The key's legends.
 * @returns {'whole'|'upper'|'lower'|null} Null when the key shows no dead output.
 */
function deadPart(legends) {
	let upper = false;
	let lower = false;
	for (const entry of legends) {
		if (entry.kind !== 'dead') continue;
		if (entry.slot === 'single' || entry.span) return 'whole';
		else if (UPPER_SLOTS.has(entry.slot)) upper = true;
		else lower = true;
	}
	if (upper && lower) return 'whole';
	return upper ? 'upper' : lower ? 'lower' : null;
}

/** The middle of each diagonal band across a box, as one path. */
function stripeLines(width, height, step) {
	const parts = [];
	for (let start = -height; start < width + step; start += step)
		parts.push(`M ${n(start)} ${n(height)} L ${n(start + height)} 0`);
	return parts.join(' ');
}

/** A key's custom properties as a style declaration list (view_model checked them). */
function styleText(style) {
	return Object.entries(style)
		.map(([name, value]) => `${name}: ${value}`)
		.join('; ');
}

/** One key's group. */
function renderKey(key, drawing, origin, focusId) {
	const { unit, gap, radius } = drawing;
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
	const hatched = deadPart(key.legends);
	if (hatched) classes.push('keyviz-dead-hatched', `keyviz-dead-${hatched}`);
	if (key.modifier) classes.push('keyviz-modifier');
	const attributes = [
		`class="${escapeXml(classes.join(' '))}"`,
		`data-key-id="${escapeXml(key.id)}"`,
		key.source ? `data-code="${escapeXml(key.source)}"` : '',
		key.deadState ? `data-dead-state="${escapeXml(key.deadState)}"` : '',
		key.modifier ? `data-modifier="${escapeXml(key.modifier)}"` : '',
		key.style ? `style="${escapeXml(styleText(key.style))}"` : '',
		`transform="${transforms.join(' ')}"`
	].filter(Boolean);
	// The button holds the cap alone: its legends sit beside it, hidden from
	// assistive technology, so its name (every layer said in words) is not
	// compared with the bare glyphs it shows (WCAG 2.5.3).
	// A board that only shows (keyRole 'img') has no toggle to press, nor has a key drawn as a figure.
	const keyRole = key.figure ? 'img' : drawing.keyRole;
	const pressed =
		keyRole !== 'button' ? null : key.deadState ? key.active : key.toggle ? key.active : null;
	const button = [
		'class="keyviz-button"',
		`role="${keyRole}"`,
		key.figure ? '' : `tabindex="${key.id === focusId ? 0 : -1}"`,
		`aria-label="${escapeXml(key.name)}"`,
		key.description ? `aria-description="${escapeXml(key.description)}"` : '',
		pressed === null || pressed === undefined ? '' : `aria-pressed="${pressed ? 'true' : 'false'}"`
	].filter(Boolean);
	const r = n(radius * unit);
	const depth = n(DEPTH * unit);
	let shape;
	let top = '';
	// One outline, drawn as the shadow and as the cap.
	const outline = (className, extra = '') =>
		key.bottom
			? `<path class="${className}" d="${lPath(key, { gap, radius }).d}"${extra} vector-effect="non-scaling-stroke"/>`
			: `<rect class="${className}" width="${n(width)}" height="${n(height)}" rx="${r}"${extra}/>`;
	const scaled = (offsetX, offsetY) =>
		key.bottom
			? ` transform="translate(${offsetX} ${offsetY}) scale(${unit})"`
			: ` transform="translate(${offsetX} ${offsetY})"`;
	if (key.bottom) {
		shape = outline('keyviz-shadow', scaled(0, depth)) + outline('keyviz-cap', scaled(0, 0));
	} else {
		shape = outline('keyviz-shadow', ` y="${depth}"`) + outline('keyviz-cap');
		top =
			`<rect class="keyviz-top" x="${n(TOP_INSET.side * unit)}" y="${n(TOP_INSET.top * unit)}" ` +
			`width="${n(width - 2 * TOP_INSET.side * unit)}" height="${n(height - (TOP_INSET.top + TOP_INSET.bottom) * unit)}" ` +
			`rx="${n(Math.max(radius - TOP_INSET.side, 0.04) * unit)}"/>`;
	}
	// The dead outputs it shows stripe their part of the key, over its own face.
	let mark = '';
	if (hatched) {
		const clip = escapeXml(`${drawing.id}-dead-${key.id}`);
		const lines =
			`<path class="keyviz-dead-hatch" stroke-width="${n(STRIPE_WIDTH * unit)}" ` +
			`d="${stripeLines(width, height, DEAD_STRIPES.step * unit)}"/>`;
		mark = `<clipPath id="${clip}">${outline('keyviz-dead-clip', scaled(0, 0))}</clipPath>`;
		if (hatched === 'whole') mark += `<g clip-path="url(#${clip})">${lines}</g>`;
		else {
			const split = DEAD_SPLIT * height;
			const fade = DEAD_STRIPES.fade * unit;
			const band = (id, from) =>
				`<linearGradient id="${id}" gradientUnits="userSpaceOnUse" x1="0" y1="${n(split - fade)}" x2="0" y2="${n(split + fade)}">` +
				`<stop offset="0" stop-color="${from}"/><stop offset="1" stop-color="${from === '#ffffff' ? '#000000' : '#ffffff'}"/>` +
				'</linearGradient>' +
				`<mask id="${id}-mask" maskUnits="userSpaceOnUse" x="0" y="0" width="${n(width)}" height="${n(height)}">` +
				`<rect width="${n(width)}" height="${n(height)}" fill="url(#${id})"/></mask>`;
			const upper = hatched === 'upper';
			mark +=
				band(`${clip}-hatch`, upper ? '#ffffff' : '#000000') +
				`<g clip-path="url(#${clip})"><g mask="url(#${clip}-hatch-mask)">${lines}</g></g>`;
		}
	}
	// The surface the legends sit on: the top of the key (the upper row of an
	// ISO Enter), less the rim.
	const surfaceX = TOP_INSET.side * unit;
	const surfaceY = TOP_INSET.top * unit;
	const surfaceW = width - 2 * TOP_INSET.side * unit;
	const surfaceH =
		(key.bottom ? 1 - gap : key.h - gap) * unit - (TOP_INSET.top + TOP_INSET.bottom) * unit;
	// Slot legends keep a keycap's first unit, centred on a wide key.
	const slotW = Math.min(surfaceW, (1.5 - gap) * unit - 2 * TOP_INSET.side * unit);
	const slotH = Math.min(surfaceH, (1 - gap) * unit - (TOP_INSET.top + TOP_INSET.bottom) * unit);
	const slotX = surfaceX + (surfaceW - slotW) / 2;
	const slotY = surfaceY + (surfaceH - slotH) / 2;
	const pad = PADDING * unit;
	const texts = key.legends.map((entry) => {
		if (entry.kind === 'action') {
			if (!drawing.actionLegend)
				throw new Error('keyviz: drawing a key that runs an action needs the actionLegend option');
			return drawing.actionLegend(
				entry.action,
				{ w: key.w - gap, h: (key.bottom ? 1 : key.h) - gap, r: key.r },
				unit,
				textEms
			);
		}
		const whole = entry.slot === 'single';
		const position = entry.span ? SPAN_POSITIONS[entry.span] : SLOT_POSITIONS[entry.slot];
		const boxX = whole ? surfaceX : slotX;
		const boxY = whole ? surfaceY : slotY;
		const boxW = whole ? surfaceW : slotW;
		const boxH = whole ? surfaceH : slotH;
		const tx = boxX + position.x * boxW;
		const ty = boxY + position.y * boxH;
		const half = entry.slot === 'single' || entry.slot === 'tap' || entry.slot === 'hold';
		const room = half ? boxW - 2 * pad : boxW / 2 - pad;
		const fit = fitLegend(entry, room, unit, drawing.width);
		// A key less than a unit high (the arrows of a laptop) keeps its sign inside.
		if (whole && key.h < 1) fit.size = Math.min(fit.size, boxH * SHORT_KEY_LEGEND);
		const legendClasses = [
			'keyviz-legend',
			`keyviz-slot-${entry.slot}`,
			`keyviz-kind-${entry.kind}`,
			`keyviz-size-${fit.step}`
		];
		if (entry.span) legendClasses.push(`keyviz-span-${entry.span}`);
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
	// A page's badge sits in the top left corner, over the cap's edge.
	const badge = key.badge
		? `<g class="keyviz-badge" aria-hidden="true">` +
			`<circle cx="${n(BADGE.inset * unit)}" cy="${n(BADGE.inset * unit)}" r="${n(BADGE.radius * unit)}"/>` +
			`<text x="${n(BADGE.inset * unit)}" y="${n(BADGE.inset * unit)}" font-size="${n(BADGE.size * unit)}" ` +
			`text-anchor="middle" dominant-baseline="central">${escapeXml(key.badge)}</text></g>`
		: '';
	// The hover tooltip (keys[id].tooltip) is the button's SVG title, beside its
	// name; a figure has none, as no focus reaches it.
	const tooltip = key.tooltip && !key.figure ? `<title>${escapeXml(key.tooltip)}</title>` : '';
	return (
		`<g ${attributes.join(' ')}><g ${button.join(' ')}>${tooltip}${shape}${top}${mark}</g>` +
		`<g class="keyviz-legends" aria-hidden="true">${texts.join('')}</g>${badge}</g>`
	);
}

// The roles a key can take: a button a reader presses (a board the page or
// mountKeyviz acts on), or an image a reader only reads (a heat map that shows
// what was typed, its keys focused to read their descriptions).
const KEY_ROLES = Object.freeze(['button', 'img']);

/**
 * The keyboard's SVG in parts, for a page that draws again only the keys that
 * changed: what opens it (the element and its description), one element per
 * key, in the view's order, and what closes it.
 * @param {object} view - From buildViewModel.
 * @param {object} [options] - As renderSvg.
 * @returns {{open: string, keys: string[], close: string}} Markup.
 */
export function renderSvgParts(view, options = {}) {
	const drawing = {
		...DRAWING,
		...options,
		id: options.id ?? 'keyviz',
		keyRole: options.keyRole ?? KEY_ROLES[0]
	};
	if (!KEY_ROLES.includes(drawing.keyRole))
		throw new Error(`keyviz: a key is a ${KEY_ROLES.join(' or ')}, not « ${drawing.keyRole} »`);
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
	const classes = ['keyviz', `keyviz-geometry-${view.geometry.id}`];
	if (view.deadKey !== null) classes.push('keyviz-dead-mode');
	return {
		open:
			`<svg xmlns="http://www.w3.org/2000/svg" class="${classes.join(' ')}" viewBox="${n(-margin)} ${n(-margin)} ${width} ${height}" ` +
			`style="--keyviz-units: ${n(view.geometry.width)}" role="group" aria-label="${escapeXml(label)}" ` +
			`aria-describedby="${escapeXml(id)}-instructions">` +
			`<desc id="${escapeXml(id)}-instructions">${escapeXml(view.labels.instructions)}</desc>`,
		keys,
		close: '</svg>'
	};
}

/**
 * The keyboard as one SVG element.
 * @param {object} view - From buildViewModel.
 * @param {{unit?: number, gap?: number, radius?: number, margin?: number, focusId?: string, id?: string, keyRole?: string, width?: Function, actionLegend?: Function}} [options] -
 *   Drawing sizes, the focused key, the id prefix, the role of the keys (`button` by
 *   default, `img` for a board that only shows), and, in a browser,
 *   `width(legend)`, a legend's width in em, null to estimate it; and
 *   `actionLegend`, renderActionLegend, for a view whose keys run actions.
 * @returns {string} The SVG markup.
 */
export function renderSvg(view, options = {}) {
	const { open, keys, close } = renderSvgParts(view, options);
	return open + keys.join('') + close;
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
