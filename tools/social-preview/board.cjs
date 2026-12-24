// tools/social-preview/board.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Board
 * DESCRIPTION:
 * The tilted keyboard behind the social preview's cards, and the light that
 * leaves it on its four sides.
 *
 * FEATURES & RATIONALE:
 * 1. The letters are the layout's own, read from its registry file.
 * 2. The light follows the keys as they are seen: each beam starts at the
 *    projected place of its column or row. The projection is computed here with
 *    the numbers given to the style, so the page needs no script.
 * 3. Lengths are the picture's pixels, written in em of 16 pixels.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');

const paths = require('#paths');
const products = require('#products');
const content = require('./content.cjs');
const { escape, rem } = require('./markup.cjs');

const LAYOUT_ID = products.name('layout', 'slug');
const LAYOUT = paths.abs('layouts.registry', LAYOUT_ID, `${LAYOUT_ID}.keylayout`);

/** The picture the board is drawn for, in pixels. */
const PICTURE = { width: 1280, height: 640 };
/** A key's pitch, the gap between two keys and the radius of their corners. */
const KEY = { width: 67, height: 82, gap: 4, radius: 8 };
/** The board's size and place, its tilt in degrees, and the eye that sees it. */
const BOARD = { left: 137.5, top: 161.8, width: 15 * KEY.width, height: 4 * KEY.height };
const TILT = 38;
const EYE = { distance: 1500, x: 0.5, y: -0.4 };
/** The Enter key: its first row, and how far its lower part is set in. */
const ENTER = { row: 1, at: 13.5, width: 1.5, inset: 0.25 };
/** How far the light reaches past the picture's sides, and starts under the keys. */
const LIGHT = { past: 20, under: 40, foot: 20, side: 30, spread: 3 };

const em = (pixels) => rem(pixels).replace('rem', 'em');
const columnColor = (column, colors = content.FINGERS) => colors[content.COLUMNS[column]];

/** The label of a physical key: what the layout types there, as a keycap shows it. */
async function keyLabels() {
	const { parseKeylayout, deadKeyText } = await import('@ergopti/keyviz');
	const { keys } = parseKeylayout(fs.readFileSync(LAYOUT, 'utf8'));
	return (code) => {
		const base = keys[code] && keys[code].base;
		if (!base) throw new Error(`social preview: ${LAYOUT} types nothing on ${code}`);
		return base.kind === 'dead' ? deadKeyText(base.terminator) : base.text.toUpperCase();
	};
}

/** The cards cover the board: only the ends of the first row can be read, and a cut letter is left out. */
const READABLE = { row: 0, before: 3, after: 11 };
const isReadable = ({ row }, index) =>
	row === READABLE.row && (index < READABLE.before || index > READABLE.after);

/** Every key with its row, its place and width in keys, and its color; one list per row. */
function keyRows(label) {
	const letterRows = content.ROWS.map(({ first, codes, last }, row) => {
		const side = (key, at) => ({
			label: key.code ? label(key.code) : key.label,
			at,
			row,
			width: key.width,
			color: content.FINGERS[key.finger] || content.OTHER_KEYS
		});
		const letters = codes.map((code, column) => ({
			label: label(code),
			at: first.width + column,
			row,
			width: 1,
			color: columnColor(column)
		}));
		return [side(first, 0), ...letters, ...(last ? [side(last, first.width + codes.length)] : [])];
	});
	let at = 0;
	const bottom = content.BOTTOM_ROW.map((width) => {
		const key = { label: '', at, row: letterRows.length, width, color: content.OTHER_KEYS };
		at += width;
		return key;
	});
	return [...letterRows, bottom];
}

/** The place of a key on the flat board, its gap taken off. */
function placeOf({ at, row, width, rows = 1 }) {
	return {
		left: at * KEY.width + KEY.gap / 2,
		top: row * KEY.height + KEY.gap / 2,
		width: width * KEY.width - KEY.gap,
		height: rows * KEY.height - KEY.gap
	};
}

const boxStyle = ({ left, top, width, height }) =>
	`left:${em(left)};top:${em(top)};width:${em(width)};height:${em(height)}`;

const keyMarkup = (key, index) =>
	`<div class="key" style="--finger:${key.color};${boxStyle(placeOf(key))}">${isReadable(key, index) ? `<b>${escape(key.label)}</b>` : ''}</div>`;

/** The ISO Enter: one key over two rows, narrower at the bottom. */
function enterMarkup() {
	const place = placeOf({ ...ENTER, rows: 2 });
	const { width, height } = place;
	const { radius } = KEY;
	const inner = ENTER.inset * KEY.width;
	const shoulder = KEY.height - KEY.gap;
	const corner = (x, y, sweep = 1) => `a${radius} ${radius} 0 0 ${sweep} ${x} ${y}`;
	const outline = [
		`M${radius} 0H${width - radius}${corner(radius, radius)}`,
		`V${height - radius}${corner(-radius, radius)}`,
		`H${inner + radius}${corner(-radius, -radius)}`,
		`V${shoulder + radius}${corner(-radius, -radius, 0)}`,
		`H${radius}${corner(-radius, -radius)}V${radius}${corner(radius, -radius)}Z`
	].join('');
	return `<div class="enter" style="--finger:${content.OTHER_KEYS};${boxStyle(place)}"><svg viewBox="0 0 ${width} ${height}"><path d="${outline}"/></svg></div>`;
}

/** The box a key is seen in, on the picture, once the board is tilted. */
function seen({ left, top, width, height }) {
	const tilt = (TILT * Math.PI) / 180;
	const eye = { x: EYE.x * BOARD.width, y: EYE.y * BOARD.height };
	const project = (x, y) => {
		const scale = EYE.distance / (EYE.distance - y * Math.sin(tilt));
		return {
			x: BOARD.left + eye.x + (x - eye.x) * scale,
			y: BOARD.top + eye.y + (y * Math.cos(tilt) - eye.y) * scale
		};
	};
	const corners = [left, left + width].flatMap((x) =>
		[top, top + height].map((y) => project(x, y))
	);
	const [xs, ys] = [corners.map(({ x }) => x), corners.map(({ y }) => y)];
	return {
		left: Math.min(...xs),
		right: Math.max(...xs),
		top: Math.min(...ys),
		bottom: Math.max(...ys)
	};
}

/** The beams above the digits, and above both ends of their row. */
function upwardBeams(digits) {
	const foot = digits[0].top + LIGHT.under;
	const right = digits.at(-1).right;
	const beam = (left, width, color, side) => ({
		...{ to: 'top', left, top: 0, width, height: foot },
		...{ color, side }
	});
	return [
		...digits.map((key, column) =>
			beam(
				key.left - LIGHT.spread,
				key.right - key.left + 2 * LIGHT.spread,
				columnColor(Math.max(0, column - 1))
			)
		),
		beam(right + 6, PICTURE.width + LIGHT.past - right, content.OTHER_LIGHT, true),
		beam(-26, digits[0].left + LIGHT.past, columnColor(0), true)
	];
}

/** The beams at the left and at the right of each row. */
function sideBeams(rows) {
	return rows.flatMap(([first, last], row) => {
		const top = first.top - 2;
		const height = first.bottom - first.top + 4;
		const right = last.right - LIGHT.side;
		return [
			{
				...{ to: 'left', left: -LIGHT.past, top, width: first.left + 50, height },
				color: row ? content.OTHER_LIGHT : columnColor(0)
			},
			{
				...{ to: 'right', left: right, top, width: PICTURE.width + 50 - last.right, height },
				color: content.OTHER_LIGHT
			}
		];
	});
}

/** The beams under the board: the colors of the columns, spread over its front. */
function downwardBeams(columns, [first, last]) {
	const top = first.bottom - LIGHT.foot;
	const step = (last.right - first.left) / (BOARD.width / KEY.width);
	return Array.from({ length: columns }, (_, column) => ({
		to: 'bottom',
		left: first.left + column * step - LIGHT.spread,
		top,
		width: step + 2 * LIGHT.spread,
		height: PICTURE.height - top,
		color: columnColor(Math.max(0, column - 1))
	}));
}

/** The light around the board, the first beam drawn over the next ones. */
function lightMarkup(rows) {
	const boxes = rows.map((keys) => keys.map((key) => seen(placeOf(key))));
	const enter = seen(placeOf({ ...ENTER, rows: 2 }));
	const ends = boxes.map((keys, row) => [
		keys[0],
		content.ROWS[row]?.last || !content.ROWS[row] ? keys.at(-1) : enter
	]);
	const digits = boxes[0].slice(0, -1);
	return [...upwardBeams(digits), ...sideBeams(ends), ...downwardBeams(digits.length, ends.at(-1))]
		.reverse()
		.map(
			({ to, side, color, ...box }) =>
				`<div class="beam ${side ? 'side' : to}" style="--finger:${color};--to:${to};${boxStyle(box)}"></div>`
		)
		.join('');
}

/**
 * The board and its light.
 * @param {function(string): string} label - The label of a physical key.
 * @returns {string}
 */
function boardMarkup(label) {
	const rows = keyRows(label);
	const style = [
		`left:${em(BOARD.left)};top:${em(BOARD.top)}`,
		`perspective:${em(EYE.distance)};perspective-origin:${EYE.x * 100}% ${EYE.y * 100}%`
	].join(';');
	const size = `width:${em(BOARD.width)};height:${em(BOARD.height)};transform:rotateX(${TILT}deg)`;
	return `${lightMarkup(rows)}<div class="floor" style="${style}"><div class="board" style="${size}">${rows.map((keys) => keys.map(keyMarkup).join('')).join('')}${enterMarkup()}</div></div>`;
}

module.exports = { PICTURE, boardMarkup, columnColor, keyLabels };
