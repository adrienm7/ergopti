// packages/keyviz/src/render.js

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
 * 3. Styling is classes only (finger, hand, kind of legend, dead key), so the
 *    page's theme and keyviz.css decide colours and contrast.
 * ==============================================================================
 */

import { escapeXml } from './text.js';
import { lPath } from './geometry.js';
import { format } from './view_model.js';

/** Drawing constants, in key units unless named otherwise. */
export const DRAWING = Object.freeze({ unit: 60, gap: 0.1, radius: 0.12 });

// Where each slot's legend sits in a 1 u key, as fractions of the key.
const SLOT_POSITIONS = Object.freeze({
	base: { x: 0.3, y: 0.78, anchor: 'middle' },
	shift: { x: 0.3, y: 0.4, anchor: 'middle' },
	option: { x: 0.72, y: 0.78, anchor: 'middle' },
	shift_option: { x: 0.72, y: 0.4, anchor: 'middle' },
	hold: { x: 0.5, y: 0.38, anchor: 'middle' },
	tap: { x: 0.5, y: 0.8, anchor: 'middle' },
	single: { x: 0.5, y: 0.62, anchor: 'middle' }
});

const n = (value) => Number(value.toFixed(3));

/** The font size class of a legend: long texts get a smaller one. */
function sizeClass(text, slot, keyWidth) {
	const length = Array.from(text).length;
	if (slot === 'single') {
		if (length <= 2) return 'keyviz-size-l';
		if (length <= 3 * keyWidth) return 'keyviz-size-m';
		return 'keyviz-size-s';
	}
	return length <= 1 ? 'keyviz-size-m' : 'keyviz-size-s';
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
	const attributes = [
		`class="${escapeXml(classes.join(' '))}"`,
		`data-key-id="${escapeXml(key.id)}"`,
		key.source ? `data-code="${escapeXml(key.source)}"` : '',
		key.deadState ? `data-dead-state="${escapeXml(key.deadState)}"` : '',
		`transform="${transforms.join(' ')}"`
	].filter(Boolean);
	// The button holds the cap alone: its legends sit beside it, hidden from
	// assistive technology, so its name (every layer said in words) is not
	// compared with the bare glyphs it shows (WCAG 2.5.3).
	const button = [
		'class="keyviz-button"',
		'role="button"',
		`tabindex="${key.id === focusId ? 0 : -1}"`,
		`aria-label="${escapeXml(key.name)}"`,
		key.description ? `aria-description="${escapeXml(key.description)}"` : '',
		key.deadState ? `aria-pressed="${key.active ? 'true' : 'false'}"` : ''
	].filter(Boolean);
	const shape = key.bottom
		? `<path class="keyviz-cap" d="${lPath(key, { gap, radius }).d}" transform="scale(${unit})" vector-effect="non-scaling-stroke"/>`
		: `<rect class="keyviz-cap" width="${n(width)}" height="${n(height)}" rx="${n(radius * unit)}"/>`;
	// Legends of a wide or tall key keep their place relative to its first unit.
	const legendWidth = key.bottom ? key.bottom.w - gap : Math.min(key.w, 1.6) - gap;
	const legendHeight = Math.min(key.h, 1) - gap;
	const offsetX = key.bottom ? (key.bottom.x - key.x) * unit : 0;
	const centreX = key.w > 1.6 && !key.bottom ? (width - legendWidth * unit) / 2 : 0;
	const offsetY = key.h > 1 && !key.bottom ? ((key.h - 1) * unit) / 2 : 0;
	const texts = key.legends.map((entry) => {
		const position = SLOT_POSITIONS[entry.slot];
		const tx = offsetX + centreX + position.x * legendWidth * unit;
		const ty = offsetY + position.y * legendHeight * unit;
		const legendClasses = [
			'keyviz-legend',
			`keyviz-slot-${entry.slot}`,
			`keyviz-kind-${entry.kind}`,
			sizeClass(entry.text, entry.slot, key.w)
		];
		return `<text class="${legendClasses.join(' ')}" x="${n(tx)}" y="${n(ty)}" text-anchor="${position.anchor}">${escapeXml(entry.text)}</text>`;
	});
	return (
		`<g ${attributes.join(' ')}><g ${button.join(' ')}>${shape}</g>` +
		`<g class="keyviz-legends" aria-hidden="true">${texts.join('')}</g></g>`
	);
}

/**
 * The keyboard as one SVG element.
 * @param {object} view - From buildViewModel.
 * @param {{unit?: number, gap?: number, radius?: number, focusId?: string, id?: string}} [options]
 * @returns {string} The SVG markup.
 */
export function renderSvg(view, options = {}) {
	const drawing = { ...DRAWING, ...options };
	const { unit } = drawing;
	const width = n(view.geometry.width * unit);
	const height = n(view.geometry.height * unit);
	const focusId =
		options.focusId ?? view.keys.find((key) => !key.classes.includes('keyviz-blank'))?.id;
	const label = format(view.labels.keyboard, { name: view.name });
	const id = options.id ?? 'keyviz';
	const keys = view.keys.map((key) =>
		renderKey(
			{ ...key, active: key.deadState !== null && key.deadState === view.deadKey },
			drawing,
			view.geometry,
			focusId
		)
	);
	const classes = ['keyviz', `keyviz-geometry-${view.geometry.id}`];
	if (view.deadKey !== null) classes.push('keyviz-dead-mode');
	return (
		`<svg xmlns="http://www.w3.org/2000/svg" class="${classes.join(' ')}" viewBox="0 0 ${width} ${height}" ` +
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
