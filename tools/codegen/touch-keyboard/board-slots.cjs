// tools/codegen/touch-keyboard/board-slots.cjs

/**
 * ==============================================================================
 * MODULE: Slots Of A Board
 * DESCRIPTION:
 * Where each touch and each slide of a board begins on a screen, for the model of the
 * thumb (thumb-model.cjs), and how large its keys are.
 * ==============================================================================
 */

'use strict';

const model = require('./thumb-model.cjs');

/** The middle of a key and its smaller side, in columns and rows of these sizes. */
function middle(key, column, row) {
	if (key.shape !== 'sector')
		return {
			x: (key.x + key.w / 2) * column,
			y: (key.y + key.h / 2) * row,
			width: Math.min(key.w * column, key.h * row)
		};
	const outer = Math.min(key.w * column, key.h * row) / 2;
	const inner = key.inner * Math.min(column, row);
	const far = (outer + inner) / 2;
	const angle = key.turn * 2 * Math.PI;
	return {
		x: (key.x + key.w / 2) * column + Math.sin(angle) * far,
		y: (key.y + key.h / 2) * row - Math.cos(angle) * far,
		width: Math.min(outer - inner, far * key.share * 2 * Math.PI)
	};
}

/** The width of a column on a screen, in mm. */
const columnOf = (design, screen) =>
	Math.min(design.most, screen / design.columns) * model.MM_PER_DP;

/** The slots of a design on a screen, those of its letters and those of its space bars. */
function slotsOf(design, screen) {
	const column = columnOf(design, screen);
	const row = design.row * model.MM_PER_DP;
	const gap = screen * model.MM_PER_DP - design.columns * column;
	const across = design.split ?? design.columns;
	const slot = (key, index, direction) => {
		const at = middle(key, column, row);
		const right = design.split !== undefined && key.x >= design.split;
		const left = design.split !== undefined && !right;
		const own = at.x / column - (right ? design.split : 0);
		return {
			key: index,
			...at,
			x: at.x + (right ? gap : 0),
			direction,
			left,
			reach: model.reach(left ? 1 - own / across : own / across, at.y / row / design.rows)
		};
	};
	const slides = (design.slides ?? model.DIRECTIONS).map((name) => model.DIRECTIONS.indexOf(name));
	const letters = design.keys.flatMap((key, i) =>
		key.does ? [] : [null, ...slides].map((direction) => slot(key, i, direction))
	);
	const spaces = design.keys.flatMap((key, i) =>
		key.does === 'space' ? [slot(key, i, null)] : []
	);
	return { slots: byThumb(design, letters), spaces: thumbSpaces(design, spaces) };
}

/** Two thumbs over one block: each takes its half. */
const together = (design) => design.thumbs === 2 && design.split === undefined;
function byThumb(design, slots) {
	if (!together(design)) return slots;
	const half = (Math.min(...slots.map(({ x }) => x)) + Math.max(...slots.map(({ x }) => x))) / 2;
	return slots.map((slot) => ({ ...slot, left: slot.x < half, reach: 1 }));
}
const thumbSpaces = (design, spaces) =>
	together(design)
		? [true, false].map((left) => ({ ...spaces[0], left, reach: 1 }))
		: [...spaces].sort((a, b) => Number(b.left) - Number(a.left));

const tenth = (value) => Math.round(value * 10) / 10;

/** The size of a key of letters, in mm. */
function size(design, screen) {
	const [column, row] = [columnOf(design, screen), design.row * model.MM_PER_DP];
	const key = design.keys.find(({ does, shape }) => !does && shape !== 'disc');
	if (key.shape !== 'sector') return [tenth(key.w * column), tenth(key.h * row)];
	const width = tenth(middle(key, column, row).width);
	return [width, width];
}

module.exports = { size, slotsOf };
