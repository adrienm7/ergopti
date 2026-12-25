// apps/site/src/web/lib/server/learn-keyboards.server.js

/**
 * ==============================================================================
 * MODULE: Learn Keyboards
 * DESCRIPTION:
 * Any layout of the analyzer's library as a picture for a Learn page, with the
 * marks the page puts on its keys.
 *
 * FEATURES & RATIONALE:
 * 1. The characters come from the library the measures are made on, so a
 *    picture and the figures beside it speak of the same layout.
 * 2. The analyzer names each movement of a word: the pictures hold no rule.
 * ==============================================================================
 */

import { buildViewModel, getGeometry, LAYOUT_CODES, renderSvg } from '@ergopti/keyviz';
import { pictureOf } from './layout-keys.server.js';
import { analyzer } from './analyzer.server.js';

export const { engine } = analyzer;
const LIBRARY = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
/** The board of the usual layouts that are not sold on an ISO one. */
const USUAL_GEOMETRY = Object.freeze({ qwerty: 'ansi' });
const DEFAULT_GEOMETRY = 'iso';
/** How much of the accent a marked key takes: more, and its letter would lose its contrast. */
export const DEEPEST_TINT = 40;
const WHOLE = 100;
/** What stands between two entries of a caption, and in one that must not break. */
export const BETWEEN = '\u00a0· ';
export const ARROW = '\u00a0→\u00a0';

/**
 * Text made safe between two tags or in an attribute.
 * @param {string} text The text.
 * @returns {string} HTML.
 */
export const escape = (text) => text.replace(/[&<>"]/g, (sign) => `&#${sign.codePointAt(0)};`);

/**
 * A layout of the library.
 * @param {string} id Its id.
 * @returns {object} The layout.
 * @throws {Error} When the library has no such layout.
 */
export function layoutOf(id) {
	const layout = LIBRARY.get(id);
	if (!layout) throw new Error(`learn: the layout library has no ${id}`);
	return layout;
}

/**
 * A key's face with a share of the accent, and its edge the whole of it for the deepest
 * tint: on a dark page the face alone is too close to an unmarked key.
 * @param {number} tint The share, in percent.
 * @returns {Record<string, string>} The custom properties keyviz passes on.
 */
export const tinted = (tint) => ({
	'--face': `color-mix(in oklab, var(--accent) ${tint}%, var(--raised))`,
	'--glow': `color-mix(in oklab, var(--accent) ${(tint / DEEPEST_TINT) * WHOLE}%, var(--edge))`
});

/** The character of a cell: a dead key shows the sign it adds. */
function cellText(layout, cell) {
	return cell && typeof cell === 'object' ? layout.dead[cell.dead]?.[' '] : (cell ?? undefined);
}

/**
 * What a keycap prints: the capital of a letter, else what the key types alone.
 * @param {string} id The layout.
 * @param {string} code The key.
 * @returns {string|undefined} The legend, none for a key the layout leaves empty.
 */
export function keycap(id, code) {
	const layout = layoutOf(id);
	const [base, shift] = (layout.rows[code] ?? []).map((cell) => cellText(layout, cell));
	return base !== undefined && base.toUpperCase() === shift ? shift : base;
}

/**
 * A drawing of a layout.
 * @param {object} drawing What to draw.
 * @param {string} drawing.id The picture's own name on its page.
 * @param {string} drawing.layout The layout.
 * @param {string} [drawing.geometry] The board, the layout's usual one when omitted.
 * @param {Record<string, object>} [drawing.keys] keyviz's customization by key code.
 * @param {(code: string) => string|undefined} [drawing.legend] What each key shows.
 * @returns {string} SVG.
 */
export function drawKeyboard({
	id,
	layout,
	geometry = USUAL_GEOMETRY[layout] ?? DEFAULT_GEOMETRY,
	keys = {},
	legend = (code) => keycap(layout, code)
}) {
	const board = getGeometry(geometry);
	const model = {
		name: layout,
		convention: DEFAULT_GEOMETRY,
		layers: ['base'],
		combinations: [],
		deadKeys: {},
		unmappedCodes: [],
		keys: Object.fromEntries(
			LAYOUT_CODES.map((code) => [code, legend(code)])
				.filter(([, text]) => text !== undefined)
				.map(([code, text]) => [code, { base: { kind: 'text', text } }])
		)
	};
	const drawn = board.keys.filter(({ code }) => keys[code]).map(({ code }) => [code, keys[code]]);
	const options = { single: 'base', keys: Object.fromEntries(drawn) };
	return pictureOf(renderSvg(buildViewModel(model, board, options), { keyRole: 'img', id }));
}

/**
 * A drawing with its name and its caption.
 * @param {string} svg The drawing.
 * @param {string} label What it shows, for assistive technology.
 * @param {string} caption What it shows, for everyone.
 * @returns {string} HTML.
 */
export function figure(svg, label, caption) {
	return `<figure class="board"><div class="keyviz-root" role="img" aria-label="${escape(label)}">${svg}</div><figcaption>${escape(caption)}</figcaption></figure>\n`;
}

/** The classes of a measure's cell and of its column's name: none for a text. */
function measureClass(cell) {
	if (typeof cell === 'string') return '';
	return ` class="measure${cell.share === undefined ? '' : ' gauged'}"`;
}

/** A cell: a text, or a measure with the share of the greatest one its bar is drawn at. */
function cellHtml(cell) {
	if (typeof cell === 'string') return `<td>${escape(cell)}</td>`;
	const bar =
		cell.share === undefined
			? ''
			: `<span class="gauge" aria-hidden="true" style="--share:${(cell.share * WHOLE).toFixed(1)}%"></span>`;
	return `<td${measureClass(cell)}><span>${escape(cell.text)}</span>${bar}</td>`;
}

/**
 * Measures ready for a table.
 * @param {number[]} values What was measured.
 * @param {(value: number) => string} print How it is written.
 * @param {boolean} [bars] Whether each one has a bar.
 * @returns {{text: string, share?: number}[]} The cells.
 */
export function measureCells(values, print, bars = true) {
	const greatest = Math.max(...values.map(Math.abs));
	return values.map((value) => ({
		text: print(value),
		share: bars && greatest > 0 ? Math.abs(value) / greatest : undefined
	}));
}

/**
 * A table with its caption.
 * @param {string} caption What it lists.
 * @param {string[]} heads The columns' names.
 * @param {(string | {text: string, share?: number})[][]} rows The cells, the first one
 *   naming its row.
 * @returns {string} HTML.
 */
export function table(caption, heads, rows) {
	const head = heads
		.map((text, i) => `<th scope="col"${measureClass(rows[0][i])}>${escape(text)}</th>`)
		.join('');
	const body = rows
		.map(
			([name, ...cells]) =>
				`<tr><th scope="row">${escape(name)}</th>${cells.map(cellHtml).join('')}</tr>`
		)
		.join('');
	return `<div class="scroll" role="region" tabindex="0" aria-label="${escape(caption)}"><table><caption>${escape(caption)}</caption><thead><tr>${head}</tr></thead><tbody>${body}</tbody></table></div>\n`;
}
