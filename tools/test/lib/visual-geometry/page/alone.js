// tools/test/lib/visual-geometry/page/alone.js

/**
 * ==============================================================================
 * MODULE: Lone Part Rules
 * DESCRIPTION:
 * What stands alone in a wide row stands in its middle or fills it
 * (« lone-group »), and what has nothing to say is not shown
 * (« idle-control »): the Optimiser's main action stood at the left under a
 * full-width card, beside a greyed « Stop » and an empty progress bar, and its
 * keyboard at the left of a card whose right half was empty (2026-12-24).
 *
 * FEATURES & RATIONALE:
 * 1. A drawing is judged in any wide row. Of the buttons, only a main action
 *    beside a card is: a tool follows the text or the list it acts on. A main
 *    action is known by its fill, which stands out from what it lies on.
 * 2. A greyed button is told when it is the companion of a main action that
 *    can be used. A greyed main action (the « Import » of a dialog) shows what
 *    the dialog is for, and a greyed tool keeps its place in its bar.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model, limits } = geometry;

	const widthOf = (box) => box.right - box.left;
	const heightOf = (box) => box.bottom - box.top;

	/** The parts of a block that draw something. */
	const drawnParts = (element) => model.flow(element).filter((part) => model.ink(part));

	/** The drawing a part comes down to, its frame and wrappers left out, or null. */
	function drawingOf(element) {
		if (model.isDrawing(element)) return element;
		const inside = drawnParts(element);
		return inside.length === 1 && !model.ownLines(element).length ? drawingOf(inside[0]) : null;
	}

	const isButton = (element) => element.matches('button, [role="button"]');

	const pen = new OffscreenCanvas(1, 1).getContext('2d', { willReadFrequently: true });

	/** The relative luminance (WCAG) of a colour in any CSS notation, laid over another. */
	function luminance(colour, under) {
		for (const each of [under, colour]) {
			pen.fillStyle = each;
			pen.fillRect(0, 0, 1, 1);
		}
		const [red, green, blue] = Array.from(pen.getImageData(0, 0, 1, 1).data, (value) => {
			const share = value / 255;
			return share <= 0.04045 ? share / 12.92 : ((share + 0.055) / 1.055) ** 2.4;
		});
		return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
	}

	/** Whether a button is a main action: its fill stands out from what it lies on. */
	function isMainAction(element) {
		if (!isButton(element) || element.matches(':disabled')) return false;
		const ground = model.ground(element);
		const pair = [
			luminance(model.style(element).backgroundColor, ground),
			luminance(ground, '#fff')
		];
		return (Math.max(...pair) + 0.05) / (Math.min(...pair) + 0.05) >= limits.MAIN_CONTRAST;
	}

	/** Whether a control says something: its state, or why it is greyed. */
	function speaks(element) {
		const described = (element.getAttribute('aria-describedby') || '').split(/\s+/).filter(Boolean);
		return (
			Boolean(element.title || element.dataset.tip) ||
			described.some((id) => {
				const reason = document.getElementById(id);
				return reason !== null && model.textOf(reason) !== '';
			})
		);
	}

	/** Whether a progress bar shows no progress and names none. */
	function isEmptyProgress(element) {
		const value = Number(element.getAttribute('value') ?? element.getAttribute('aria-valuenow'));
		const known = element.hasAttribute('value') || element.hasAttribute('aria-valuenow');
		const names = (element.getAttribute('aria-labelledby') || '').split(/\s+/).filter(Boolean);
		const said = names.some((id) => {
			const name = document.getElementById(id);
			return name !== null && model.textOf(name) !== '';
		});
		return known && value === 0 && !said && !element.getAttribute('aria-label');
	}

	/** Whether a greyed button is the lone companion of a main action. */
	function isIdleCompanion(element) {
		if (!element.matches('button:disabled, button[aria-disabled="true"]') || speaks(element))
			return false;
		const beside = model.flow(element.parentElement).filter(isButton);
		return beside.length === 2 && beside.some(isMainAction);
	}

	/** Whether an element is a control shown for nothing. */
	const isIdle = (element) =>
		element.matches('progress, [role="progressbar"]')
			? isEmptyProgress(element)
			: isIdleCompanion(element);

	/** Whether a row stands at the start of a wide place and leaves much of it empty. */
	function leansIn(row, place, em) {
		const empty = place.right - row.box.right;
		return (
			widthOf(place) >= limits.WIDE_EM * em &&
			Math.abs(row.box.left - place.left) <= em &&
			empty >= limits.LONE_SHARE * widthOf(place)
		);
	}

	/** Whether a row is a drawing with nothing beside it; a wrapper wider than it is a place of its own. */
	function isLoneDrawing({ parts, box }, em) {
		return (
			parts.length === 1 &&
			widthOf(model.rect(parts[0].element)) <= widthOf(box) + 2 * em &&
			heightOf(box) >= limits.DRAWING_EM * em &&
			drawingOf(parts[0].element) !== null
		);
	}

	/**
	 * The card a row of actions stands above or below, or null: the row's own
	 * place, as a page's column is often held by its cards' margins alone.
	 */
	function cardBeside(rows, index) {
		const { parts } = rows[index];
		const buttons = parts.filter(({ element }) => isButton(element));
		const others = parts.filter((part) => !buttons.includes(part));
		if (!buttons.some(({ element }) => isMainAction(element))) return null;
		if (others.some(({ element }) => model.lines(element).length)) return null;
		const near = [rows[index - 1], rows[index + 1]].find(
			(row) =>
				row?.parts.length === 1 &&
				model.painted(row.parts[0].element) &&
				!model.isControl(row.parts[0].element)
		);
		return near ? near.box : null;
	}

	/** Whether a block that draws nothing holds buttons, alone or beside idle controls. */
	function holdsButtonsOnly(element) {
		if (model.painted(element) || model.ownLines(element).length) return false;
		const parts = drawnParts(element).filter((part) => !isIdle(part));
		return parts.length > 0 && parts.every((part) => isButton(part) || holdsButtonsOnly(part));
	}

	/** A part, or what it holds when it only groups buttons. */
	const ungrouped = (element) =>
		holdsButtonsOnly(element) ? drawnParts(element).flatMap(ungrouped) : [element];

	/** The rows of a container, idle controls left out: they say nothing and fill nothing. */
	const rowsIn = (container) =>
		model.rowsOf(
			model
				.flow(container)
				.flatMap(ungrouped)
				.filter((part) => !isIdle(part))
		);

	geometry.rules['lone-group'] = () =>
		model
			.elements()
			.filter(
				(element) =>
					!model.isDrawing(element) &&
					!element.matches('table, thead, tbody, tfoot, tr, header, nav, footer') &&
					!model.ownLines(element).length
			)
			.flatMap((container) => {
				const em = model.em(container);
				const rows = rowsIn(container);
				return rows.flatMap((row, index) => {
					const place = isLoneDrawing(row, em) ? model.room(container) : cardBeside(rows, index);
					if (!place || !leansIn(row, place, em)) return [];
					return [
						{
							element: row.parts[0].element,
							detail: `alone at the start of its row, ${geometry.px(place.right - row.box.right)} empty after it`,
							boxes: [row.box, place]
						}
					];
				});
			});

	geometry.rules['idle-control'] = () =>
		model
			.elements()
			.filter(isIdle)
			.map((element) => ({
				element,
				detail: 'is shown with nothing to say or to do',
				boxes: [model.rect(element)]
			}));
})(window.__visualGeometry);
