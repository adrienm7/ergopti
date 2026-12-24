// tools/test/lib/visual-geometry/page/cards.js

/**
 * ==============================================================================
 * MODULE: Card Rules
 * DESCRIPTION:
 * Cards side by side are filled alike (« half-empty »), a grid does not leave
 * one card alone on its last row while another number of columns would not
 * (« orphan-card »), and the figures of a row of tiles stand on one line
 * (« figure-line »).
 *
 * FEATURES & RATIONALE:
 * 1. A grid's row takes the height of its tallest card: a card under
 *    HALF_FULL of it, by more than EMPTY_EM, shows a hole.
 * 2. Another number of columns « fits » when it leaves no single card and its
 *    columns are at least CARD_MIN_EM wide.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model, limits } = geometry;

	/** The drawn children of a grid or a wrapping row, by rows. */
	function cardRows(container) {
		if (!/grid|flex/.test(model.style(container).display)) return [];
		const cards = model
			.flow(container)
			.filter((element) => model.painted(element) && !model.isControl(element));
		if (cards.length < 2 || cards.length !== model.flow(container).length) return [];
		const wide = (card) =>
			model.rect(card).right - model.rect(card).left >= limits.CARD_EM * model.em(card);
		return cards.every(wide) ? model.rowsOf(cards) : [];
	}

	const grids = () =>
		model
			.elements()
			.filter((element) => !model.isDrawing(element) && !element.matches('table, tbody, tr'))
			.map((element) => ({ element, rows: cardRows(element) }))
			.filter(({ rows }) => rows.length);

	/** How far down a card is filled, and how much stays empty. */
	function fillOf(part) {
		const held = model.filled(part.element);
		if (!held) return null;
		const head = held.top - part.box.top;
		const tall = part.box.bottom - part.box.top;
		return {
			share: (held.bottom - part.box.top + head) / tall,
			empty: tall - (held.bottom - part.box.top) - head
		};
	}

	geometry.rules['half-empty'] = () =>
		grids().flatMap(({ rows }) =>
			rows
				.filter((row) => row.parts.length > 1)
				// A list or a disclosure opened in one card makes its row taller, not the others empty.
				.filter(
					(row) =>
						!row.parts.some(({ element }) =>
							element.querySelector('details[open], [aria-expanded="true"]')
						)
				)
				.flatMap((row) => row.parts)
				.flatMap((part) => {
					const fill = fillOf(part);
					const room = limits.EMPTY_EM * model.em(part.element);
					if (!fill || fill.share >= limits.HALF_FULL || fill.empty < room) return [];
					return [
						{
							element: part.element,
							detail: `is empty over ${geometry.px(fill.empty)} beside a full card`,
							boxes: [part.box, model.content(part.element)]
						}
					];
				})
		);

	/** Whether this number of columns leaves no card alone and gives each one room. */
	function fits(columns, count, width, least) {
		const last = count % columns;
		return last !== 1 && width / columns >= least;
	}

	geometry.rules['orphan-card'] = () =>
		grids().flatMap(({ element, rows }) => {
			const columns = rows[0].parts.length;
			const last = rows.at(-1);
			if (
				rows.length < 2 ||
				rows.length > limits.FEW_ROWS ||
				columns < 2 ||
				last.parts.length !== 1
			)
				return [];
			const [card] = last.parts;
			const width = model.rect(element).right - model.rect(element).left;
			if (card.box.right - card.box.left > width / columns + model.em(element)) return [];
			const count = rows.reduce((sum, row) => sum + row.parts.length, 0);
			const least = limits.CARD_MIN_EM * model.em(element);
			const better = [columns + 1, columns - 1, columns + 2]
				.filter((other) => other > 1)
				.find((other) => fits(other, count, width, least));
			if (!better) return [];
			return [
				{
					element: card.element,
					detail: `alone on the last row of ${count} cards in ${columns} columns; ${better} columns leave none alone`,
					boxes: [card.box]
				}
			];
		});

	/** A short text made of a number and its unit, sign or slash. */
	const isFigure = (element) => geometry.selectors.FIGURE.test(model.textOf(element));

	/** The first figure of a tile; a table's lines and a chart's axis have their own order. */
	function figureOf(tile) {
		const elsewhere = `td, th, ${geometry.selectors.DRAWINGS}`;
		return [tile, ...tile.querySelectorAll('*')].find(
			(element) =>
				!element.closest(elsewhere) &&
				model.visible(element) &&
				model.ownLines(element).length &&
				isFigure(element)
		);
	}

	/** Whether two figures play one part: a headline number is not a detail under another. */
	const alike = (a, b) =>
		model.signature(a) === model.signature(b) &&
		Math.abs(model.em(a) - model.em(b)) <= limits.LOOK_PX;

	geometry.rules['figure-line'] = () =>
		grids().flatMap(({ rows }) =>
			rows.flatMap((row) => {
				const figures = row.parts
					.map((part) => ({ part, figure: figureOf(part.element) }))
					.filter(({ figure }) => figure)
					.map(({ part, figure }) => ({ part, figure, line: model.lines(figure)[0] }));
				if (figures.length < 2 || figures.length !== row.parts.length) return [];
				const [first, ...others] = figures;
				return others
					.filter(({ figure }) => alike(figure, first.figure))
					.filter(({ line }) => Math.abs(line.bottom - first.line.bottom) > limits.EDGE_PX)
					.map(({ figure, line }) => ({
						element: figure,
						detail: `stands ${geometry.px(line.bottom - first.line.bottom)} off the line of the row's first figure`,
						boxes: [line, first.line]
					}));
			})
		);
})(window.__visualGeometry);
