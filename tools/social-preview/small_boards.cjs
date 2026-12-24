// tools/social-preview/small_boards.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Small Boards
 * DESCRIPTION:
 * The two small keyboards of the social preview's cards: the layout on a grid
 * of three rows, and the heat map of a layout, each key as bright as its letter
 * is frequent in English.
 * ==============================================================================
 */

'use strict';

const content = require('./content.cjs');
const { columnColor } = require('./board.cjs');
const { escape } = require('./markup.cjs');

const HOME_ROW = content.HOME.row;
/** The rows of letters: the ones above, on and under the home row. */
const LETTER_ROWS = [HOME_ROW - 1, HOME_ROW, HOME_ROW + 1];
/** The left hand types the first five columns. */
const LEFT_COLUMNS = 5;
/** The columns of the small keyboard, and of a heat map. */
const COLUMNS = { keyboard: 11, heatMap: 10 };

/** A square of the heat map, the distance between two, the gap between the hands. */
const CELL = { size: 12.7, pitch: 14.6, hands: 5.11, radius: 3.05 };
/** How bright a key is: a floor, and what a letter's share in percent adds to it. */
const HEAT = { floor: 0.16, gain: 0.16, power: 0.8 };

const rowsOf = (label, columns) =>
	LETTER_ROWS.map((row) => content.ROWS[row].codes.slice(0, columns).map(label));

/** The layout's own keyboard, its home keys lit and its two marks. */
function keyboardMarkup(label) {
	const keys = rowsOf(label, COLUMNS.keyboard).flatMap((letters, row) =>
		letters.map((letter, column) => {
			const home = LETTER_ROWS[row] === HOME_ROW && content.HOME.columns.includes(column);
			const names = [
				'small-key',
				...(home ? ['home'] : []),
				...(home && content.HOME.marks.includes(column) ? ['mark'] : []),
				...(column === LEFT_COLUMNS ? ['right-hand'] : [])
			];
			const color = columnColor(column, content.BRIGHT_FINGERS);
			return `<b class="${names.join(' ')}" style="--finger:${color}">${escape(letter)}</b>`;
		})
	);
	return `<div class="demo keyboard">${keys.join('')}</div>`;
}

/**
 * A layout as squares, brighter where the letter is more frequent.
 * @param {string[][]} rows - The letters of its three rows.
 * @param {boolean} own - Whether it wears the fingers' colors, or gray.
 */
function heatMapMarkup(rows, own) {
	const { size, pitch, hands, radius } = CELL;
	const place = (column) => column * pitch + (column < LEFT_COLUMNS ? 0 : hands);
	const squares = rows.flatMap((letters, row) =>
		letters.map((letter, column) => {
			const heat = Math.min(
				1,
				HEAT.floor + HEAT.gain * (content.LETTER_SHARES[letter.toUpperCase()] ?? 0) ** HEAT.power
			);
			const color = own
				? columnColor(column, content.BRIGHT_FINGERS)
				: content.COLORS['other-heat'];
			return `<rect x="${place(column).toFixed(2)}" y="${(row * pitch).toFixed(2)}" width="${size}" height="${size}" rx="${radius}" fill="${color}" fill-opacity="${heat.toFixed(2)}"/>`;
		})
	);
	const width = place(COLUMNS.heatMap - 1) + size;
	const height = (rows.length - 1) * pitch + size;
	return `<svg class="heat-map" viewBox="0 0 ${width.toFixed(2)} ${height.toFixed(2)}">${squares.join('')}</svg>`;
}

/** The layouts compared: a heat map, a name and a bar without a figure. */
function comparisonMarkup({ layouts }, label) {
	const lines = layouts.map(({ words, share, own = false, rows }) => {
		const letters = rows ? rows.map((row) => [...row]) : rowsOf(label, COLUMNS.heatMap);
		return `<div class="layout-line${own ? ' own' : ''}">${heatMapMarkup(letters, own)}<div class="score"><span>${escape(words)}</span><i style="--share:${share}"></i></div></div>`;
	});
	return `<div class="demo comparison">${lines.join('')}</div>`;
}

module.exports = { comparisonMarkup, keyboardMarkup };
