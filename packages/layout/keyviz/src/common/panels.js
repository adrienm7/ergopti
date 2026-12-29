// packages/layout/keyviz/src/common/panels.js

/**
 * ==============================================================================
 * MODULE: Panels
 * DESCRIPTION:
 * The HTML around the board, as strings: the magnifier that shows one key's
 * characters large with their code points and names, the legend that
 * explains where each layer's character sits and what the colours mean, and
 * the caption of an open dead key.
 *
 * FEATURES & RATIONALE:
 * 1. Strings, like the renderers, so Node tests check them and a page may
 *    render them server-side.
 * 2. Character names come from the caller (a Unicode names table it already
 *    has): this package carries no character table. The code point is
 *    computed, so a key always says which characters it types.
 * 3. Every colour swatch is a small cap drawn with the board's own classes,
 *    so the legend follows whatever colours the page gives the keys.
 * ==============================================================================
 */

import { NO_BREAK_MARK, escapeXml } from './text.js';
import { format, SLOTS } from './view_model.js';

/** Where each slot sits in the magnifier's two by two grid. */
const GRID = Object.freeze({
	shift: 'top-left',
	shift_option: 'top-right',
	base: 'bottom-left',
	option: 'bottom-right'
});

/**
 * The code points of a text, as U+ notation.
 * @param {string} text
 * @returns {string} Such as « U+202F U+20AC ».
 */
export function codePoints(text) {
	return Array.from(text)
		.map((char) => `U+${char.codePointAt(0).toString(16).toUpperCase().padStart(4, '0')}`)
		.join(' ');
}

/** The cell of one legend in the magnifier. */
function magnifierCell(entry, view, names) {
	const { labels } = view;
	const layer =
		entry.slot === 'tap' || entry.slot === 'hold'
			? labels[entry.slot]
			: ['function', 'overlay', 'caption', 'action'].includes(entry.kind)
				? ''
				: (labels.layers[entry.layer] ?? entry.layer ?? '');
	const merged = entry.mergedLayer
		? `${layer ? `${layer}, ` : ''}${labels.layers[entry.mergedLayer] ?? entry.mergedLayer}`
		: layer;
	let detail = '';
	if (entry.value !== undefined) {
		const name = names(entry.value);
		detail = `${name ? `${name} · ` : ''}${codePoints(entry.value)}`;
		if (entry.kind === 'dead') detail = `${labels.deadKey} · ${detail}`;
	} else if (entry.name && entry.name !== entry.text) detail = entry.name;
	const place = GRID[entry.slot] ?? (entry.span ? `span-${entry.span}` : 'wide');
	return (
		`<div class="keyviz-mag-cell keyviz-mag-${place} keyviz-kind-${entry.kind}">` +
		`<span class="keyviz-mag-char">${escapeXml(entry.text)}</span>` +
		(merged ? `<span class="keyviz-mag-layer">${escapeXml(merged)}</span>` : '') +
		(detail ? `<span class="keyviz-mag-name">${escapeXml(detail)}</span>` : '') +
		'</div>'
	);
}

/**
 * The magnifier of one key.
 * @param {object} view - From buildViewModel.
 * @param {object} key - One of view.keys.
 * @param {(text: string) => string|null} names - The name of a text, or null.
 * @returns {string} The magnifier's inner markup.
 */
export function renderMagnifier(view, key, names) {
	const cells = key.legends.map((entry) => magnifierCell(entry, view, names));
	const empty =
		cells.length === 0
			? `<div class="keyviz-mag-cell keyviz-mag-wide"><span class="keyviz-mag-name">${escapeXml(view.labels.legendEmpty)}</span></div>`
			: '';
	const grid = key.legends.some(
		(entry) => Object.prototype.hasOwnProperty.call(GRID, entry.slot) || entry.span
	);
	return (
		`<div class="keyviz-mag-cap${grid ? ' keyviz-mag-grid' : ''}">${cells.join('')}${empty}</div>` +
		(key.description ? `<p class="keyviz-mag-finger">${escapeXml(key.description)}</p>` : '')
	);
}

/** A small cap drawn with the board's classes, for a legend. */
function swatch(classes, inner = '') {
	return (
		`<span class="keyviz-swatch ${escapeXml(classes.join(' '))}" aria-hidden="true">` +
		'<svg viewBox="0 0 24 24" focusable="false"><rect class="keyviz-cap" x="1" y="1" width="22" height="22" rx="4"/>' +
		`${inner}</svg></span>`
	);
}

/**
 * The legend under the board: where each shown layer's character sits on a
 * key, the dead and empty keys, the space marks, and the colours.
 * @param {object} view - From buildViewModel.
 * @param {{colors?: 'fingers'|{title: string, items: Array<{classes: string[], label: string}>}|null,
 *   open?: boolean}} [options] - The colours explained, and whether the legend shows unfolded.
 * @returns {string} The legend markup.
 */
export function renderKeyLegend(view, options = {}) {
	const { labels } = view;
	const parts = [];
	const slots = view.slots.filter(({ slot }) => SLOTS.includes(slot));
	if (slots.length > 1) {
		// Reading order of the cap: top left, top right, bottom left, bottom right.
		const cells = ['shift', 'shift_option', 'base', 'option'].map((slot) => {
			const shown = slots.find((entry) => entry.slot === slot);
			const text = shown ? (labels.layers[shown.layer] ?? shown.layer) : '';
			return `<span class="keyviz-legend-slot keyviz-mag-${GRID[slot]}">${escapeXml(text)}</span>`;
		});
		parts.push(
			`<div class="keyviz-legend-item"><span class="keyviz-legend-cap">${cells.join('')}</span>` +
				`<span>${escapeXml(labels.legendSlots)}</span></div>`
		);
	}
	if (view.keys.some((key) => key.deadState))
		parts.push(
			`<div class="keyviz-legend-item">${swatch(
				['keyviz-dead', 'keyviz-dead-hatched'],
				'<path class="keyviz-dead-hatch" stroke-width="3.5" d="M 3 11 L 11 3 M 3 21 L 21 3 M 13 21 L 21 13"/>'
			)}<span>${escapeXml(labels.legendDead)}</span></div>`
		);
	if (view.keys.some((key) => key.classes.includes('keyviz-blank')))
		parts.push(
			`<div class="keyviz-legend-item">${swatch(['keyviz-blank'])}<span>${escapeXml(labels.legendEmpty)}</span></div>`
		);
	const marks = new Set();
	for (const key of view.keys)
		for (const entry of key.legends)
			if (entry.kind === 'text' && Array.from(entry.text).length > 1)
				for (const char of entry.text) if (char === '⍽' || char === '␣') marks.add(char);
	for (const mark of marks)
		parts.push(
			`<div class="keyviz-legend-item"><span class="keyviz-legend-mark" aria-hidden="true">${mark}</span>` +
				`<span>${escapeXml(labels.legendSpace)}</span></div>`
		);
	let colors = '';
	if (options.colors === 'fingers') {
		const items = Object.keys(labels.fingers).map(
			(finger) =>
				`<li class="keyviz-legend-item">${swatch(['keyviz-hand-left', `keyviz-finger-${finger}`])}` +
				`${swatch(['keyviz-hand-right', `keyviz-finger-${finger}`])}<span>${escapeXml(labels.fingers[finger])}</span></li>`
		);
		colors = colorBlock(labels.fingersTitle, items);
	} else if (options.colors && typeof options.colors === 'object') {
		const items = options.colors.items.map(
			(item) =>
				`<li class="keyviz-legend-item${item.label ? '' : ' keyviz-legend-step'}">${swatch(item.classes)}` +
				(item.label ? `<span>${escapeXml(item.label)}</span>` : '') +
				'</li>'
		);
		colors = colorBlock(options.colors.title, items);
	}
	if (parts.length === 0 && !colors) return '';
	// Collapsed by default behind a disclosure: the board comes first.
	return (
		`<details class="keyviz-key-legend"${options.open ? ' open' : ''}>` +
		`<summary>${escapeXml(labels.legendToggle)}</summary>` +
		`<p class="keyviz-legend-title">${escapeXml(labels.legendTitle)}</p>` +
		`<div class="keyviz-legend-items">${parts.join('')}</div>${colors}</details>`
	);
}

/** A titled list of colour swatches. */
function colorBlock(title, items) {
	return (
		`<p class="keyviz-legend-title">${escapeXml(title)}</p>` +
		`<ul class="keyviz-legend-colors">${items.join('')}</ul>`
	);
}

/**
 * The caption of an open dead key: what the board now shows, and the way back.
 * @param {object} view - From buildViewModel.
 * @returns {string} The caption text, empty when no dead key is open.
 */
export function deadPanelText(view) {
	if (view.deadKey === null) return '';
	return format(view.labels.deadPanel, { key: view.deadKeyLegend });
}
