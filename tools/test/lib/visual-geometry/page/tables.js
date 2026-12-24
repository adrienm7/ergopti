// tools/test/lib/visual-geometry/page/tables.js

/**
 * ==============================================================================
 * MODULE: Table Rule
 * DESCRIPTION:
 * The numbers of one column of a table end on one line, and its title stands
 * on the same side as its cells (« table-column »).
 *
 * FEATURES & RATIONALE:
 * 1. Numbers are compared by their end, where their units and tenths are; a
 *    column of one repeated width lines up by itself either way.
 * 2. A column is a column of numbers when all its filled cells are figures.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model, limits } = geometry;

	/** The cells of a table by column, spanning cells left out. */
	function columnsOf(table) {
		const columns = new Map();
		for (const row of table.rows) {
			if (Array.from(row.cells).some((cell) => cell.colSpan > 1 || cell.rowSpan > 1)) continue;
			Array.from(row.cells).forEach((cell, index) => {
				if (!model.visible(cell)) return;
				if (!columns.has(index)) columns.set(index, { title: null, cells: [] });
				const column = columns.get(index);
				if (row.parentElement.tagName === 'THEAD') column.title = cell;
				else if (model.lines(cell).length === 1) column.cells.push(cell);
			});
		}
		return Array.from(columns.values());
	}

	const least = (cell) => Math.max(limits.EDGE_PX, model.em(cell) / 8);
	const spread = (sizes) => Math.max(...sizes) - Math.min(...sizes);

	/** Which side of its cell a text stands on, the cell's own padding left out. */
	function sideOf(cell) {
		const whole = model.rect(cell);
		const { paddingLeft, paddingRight } = model.style(cell);
		const box = {
			left: whole.left + parseFloat(paddingLeft),
			right: whole.right - parseFloat(paddingRight)
		};
		// With what it holds beside its text: an « i » at its end is its end.
		const text = model.content(cell);
		const [left, right] = [text.left - box.left, box.right - text.right];
		if (Math.abs(left - right) <= model.em(cell) / 2) return 'middle';
		return left < right ? 'left' : 'right';
	}

	function numbersOffLine({ cells }) {
		const texts = cells.map((cell) => model.union(model.lines(cell)));
		if (spread(texts.map((text) => text.right)) <= least(cells[0])) return [];
		if (spread(texts.map((text) => text.right - text.left)) <= least(cells[0])) return [];
		return [
			{
				element: cells[0],
				detail: `the numbers of its column end up to ${geometry.px(spread(texts.map((text) => text.right)))} apart`,
				boxes: texts
			}
		];
	}

	function titleOffCells({ title, cells }) {
		if (!title || !model.lines(title).length) return [];
		const [mine, theirs] = [sideOf(title), sideOf(cells[0])];
		if (mine === theirs || mine === 'middle' || theirs === 'middle') return [];
		return [
			{
				element: title,
				detail: `the title stands on the ${mine}, its numbers on the ${theirs}`,
				boxes: [model.rect(title), model.rect(cells[0])]
			}
		];
	}

	geometry.rules['table-column'] = () =>
		model
			.elements()
			.filter((element) => element.matches('table'))
			.flatMap(columnsOf)
			.filter(
				({ cells }) =>
					cells.length > 1 &&
					cells.every((cell) => geometry.selectors.FIGURE.test(model.textOf(cell)))
			)
			.flatMap((column) => [...numbersOffLine(column), ...titleOffCells(column)]);
})(window.__visualGeometry);
