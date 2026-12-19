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

// The keycap's top surface inside its cap, as on a sculpted key: a thin rim
// on the sides and top, a deeper one at the bottom.
const TOP_INSET = Object.freeze({ side: 0.055, top: 0.035, bottom: 0.1 });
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
function scaleStep(entry) {
	if (entry.slot === 'tap' || entry.slot === 'hold') return 'tapHold';
	// A caption (the layout's name on the space bar) is a main legend, shrunk to fit.
	if (entry.kind === 'caption') return 'single';
	if (entry.slot === 'single') return Array.from(entry.text).length <= 2 ? 'single' : 'word';
	if (entry.span) return 'merged';
	return 'slot';
}

/**
 * The font size of a legend, shrunk until it fits the room it has, and the
 * forced length when even the smallest size would overflow.
 * @returns {{size: number, length: number|null, step: string}} Sizes in pixels.
 */
export function fitLegend(entry, room, unit) {
	const step = scaleStep(entry);
	const wanted = TYPE_SCALE[step] * unit;
	const minimum = TYPE_SCALE.minimum * unit;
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
	const depth = n(0.045 * unit);
	let shape;
	let top = '';
	if (key.bottom) {
		const d = lPath(key, { gap, radius }).d;
		shape =
			`<path class="keyviz-shadow" d="${d}" transform="translate(0 ${depth}) scale(${unit})" vector-effect="non-scaling-stroke"/>` +
			`<path class="keyviz-cap" d="${d}" transform="scale(${unit})" vector-effect="non-scaling-stroke"/>`;
	} else {
		shape =
			`<rect class="keyviz-shadow" y="${depth}" width="${n(width)}" height="${n(height)}" rx="${r}"/>` +
			`<rect class="keyviz-cap" width="${n(width)}" height="${n(height)}" rx="${r}"/>`;
		top =
			`<rect class="keyviz-top" x="${n(TOP_INSET.side * unit)}" y="${n(TOP_INSET.top * unit)}" ` +
			`width="${n(width - 2 * TOP_INSET.side * unit)}" height="${n(height - (TOP_INSET.top + TOP_INSET.bottom) * unit)}" ` +
			`rx="${n(Math.max(radius - TOP_INSET.side, 0.04) * unit)}"/>`;
	}
	const mark = key.deadState
		? `<path class="keyviz-dead-mark" d="M ${n(width - 0.26 * unit)} 0 H ${n(width - r)} A ${r} ${r} 0 0 1 ${n(width)} ${r} V ${n(0.26 * unit)} Z"/>`
		: '';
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
		const fit = fitLegend(entry, room, unit);
		const legendClasses = [
			'keyviz-legend',
			`keyviz-slot-${entry.slot}`,
			`keyviz-kind-${entry.kind}`,
			`keyviz-size-${fit.step}`
		];
		if (entry.span) legendClasses.push(`keyviz-span-${entry.span}`);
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
		`<g class="keyviz-legends" aria-hidden="true">${texts.join('')}</g></g>`
	);
}

/**
 * The keyboard as one SVG element.
 * @param {object} view - From buildViewModel.
 * @param {{unit?: number, gap?: number, radius?: number, margin?: number, focusId?: string, id?: string}} [options]
 * @returns {string} The SVG markup.
 */
export function renderSvg(view, options = {}) {
	const drawing = { ...DRAWING, ...options };
	const { unit } = drawing;
	const margin = drawing.margin * unit;
	const width = n(view.geometry.width * unit + 2 * margin);
	const height = n(view.geometry.height * unit + 2 * margin);
	const focusId =
		options.focusId ?? view.keys.find((key) => !key.classes.includes('keyviz-blank'))?.id;
	const label = format(view.labels.keyboard, { name: view.name });
	const id = options.id ?? 'keyviz';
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
