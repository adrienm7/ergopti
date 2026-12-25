// tools/test/lib/visual-geometry/page/shared-edge.js

/**
 * ==============================================================================
 * MODULE: Shared Edge Rule
 * DESCRIPTION:
 * Blocks stacked in one column start on one line. A block that starts a
 * little beside its neighbours was meant to share their edge and missed it:
 * the Optimiser's panel shown 30 px to the right of the panels above and
 * below it (2026-12-23).
 *
 * FEATURES & RATIONALE:
 * 1. Two drawn boxes (panels, cards, fields) of one column never explain a
 *    shift, whatever its size up to MAX_BOX_SHIFT_EM: the eye follows their
 *    borders. Past it, the box is placed elsewhere on purpose.
 * 2. A text beside a box may line up with the box or with the text the box
 *    holds; a text beside a text, with it. Between them, a shift smaller
 *    than MAX_TEXT_SHIFT_EM is no indent a reader can recognize.
 * 3. A description under a box to tick follows the box or its label; between
 *    the two, it follows nothing.
 * 4. A table is read by the texts of its cells: pulled out by the padding of
 *    its cells, it puts them under its title.
 * 5. A centred block and an indented structure (list, quote, definition)
 *    explain their own edge. So does a drawing that hangs out of its column by
 *    as much on each side: a keyboard takes a phone's margins to be larger.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model, limits } = geometry;
	const INDENTED = 'ul, ol, dl, dd, li, blockquote, figure, details > *, hr';

	/** Whether an element stacks blocks: not a table's parts, nor a text with marks in it. */
	const isColumn = (element) =>
		!model.isDrawing(element) &&
		!element.matches('table, thead, tbody, tfoot, tr') &&
		!model.ownLines(element).length;

	/** A block in the middle of its container, narrower than it or hanging out of both sides alike. */
	function centred(box, around) {
		if (!around) return false;
		const shift = (box.left + box.right) / 2 - (around.left + around.right) / 2;
		return Math.abs(shift) <= limits.EDGE_PX && Math.abs(box.left - around.left) > limits.EDGE_PX;
	}

	/** The element that draws a block's left edge: a card, inside the wrapper that holds it. */
	function drawer(element) {
		if (model.painted(element)) return element;
		const box = model.ink(element);
		if (model.ownLines(element).some((line) => line.left - box.left <= 1)) return element;
		const next = model
			.flow(element)
			.find((child) => model.ink(child) && model.ink(child).left - box.left <= 1);
		return next ? drawer(next) : element;
	}

	/** Whether a part is led by a box to tick. */
	const ticks = (part) => model.isToggle(drawer(part.element));

	/** Where the label of a box to tick starts: a text under it may follow it. */
	function labelEdges(part) {
		if (!ticks(part)) return [];
		const beside = model.lines(part.element).filter((line) => line.left > part.box.left);
		return beside.length ? [beside[0].left] : [];
	}

	const isTablePart = (element) => element.matches('table, thead, tbody, tr, th, td');

	/** The left edges a reader can line a block up with: its box and what it holds. */
	function edgesOf(part) {
		const source = drawer(part.element);
		const inner = model.painted(source) ? model.content(source) : null;
		const texts = isTablePart(source) ? model.lines(part.element).map(({ left }) => left) : [];
		return [
			part.box.left,
			...(inner ? [inner.left] : []),
			...(texts.length ? [Math.min(...texts)] : [])
		];
	}

	/** The distance of a part's edge to the nearest edge its neighbour offers. */
	function shiftBetween(part, other) {
		let nearest = Infinity;
		for (const mine of edgesOf(part))
			for (const theirs of [...edgesOf(other), ...(ticks(part) ? [] : labelEdges(other))])
				if (Math.abs(mine - theirs) < Math.abs(nearest)) nearest = mine - theirs;
		return nearest;
	}

	/** A box to tick is a mark of its line, indented with it. */
	const drawn = (part) => {
		const source = drawer(part.element);
		return model.painted(source) && !model.isToggle(source) && !isTablePart(source);
	};
	const fills = (part, container) =>
		part.box.right - part.box.left > (container.right - container.left) / 2;

	/** The shift of a part from its neighbour when the eye reads it as a mistake, else 0. */
	function misses(part, other, asBoxes) {
		const shift = asBoxes ? part.box.left - other.box.left : shiftBetween(part, other);
		const most =
			(asBoxes ? limits.MAX_BOX_SHIFT_EM : limits.MAX_TEXT_SHIFT_EM) * model.em(part.element);
		return Math.abs(shift) > limits.EDGE_PX && Math.abs(shift) <= most ? shift : 0;
	}

	/** The two parts nearest to one of them: those around it, or the two beside an end. */
	function nearest(parts, part) {
		const index = parts.indexOf(part);
		const others = parts.filter((other) => other !== part);
		return others.slice(Math.max(0, Math.min(index - 1, others.length - 2)), index + 2).slice(0, 2);
	}

	/** The rows of a column that start where a mistake would put them, with their shift. */
	function shiftedRows(container) {
		const rows = model.rowsOf(model.flow(container));
		if (rows.length < 2) return [];
		const firsts = rows.map((row) => row.parts[0]);
		const around = model.content(container);
		const inside = model.room(container);
		const plain = (part) =>
			!part.element.matches(INDENTED) &&
			!model.spansWindow(part.box) &&
			!/center|right|end/.test(model.style(drawer(part.element)).textAlign) &&
			!centred(part.box, around) &&
			!centred(part.box, inside);
		return firsts.flatMap((part, index) => {
			if (!plain(part)) return [];
			const near = nearest(firsts.filter(plain), part);
			// A drawn box as wide as its column follows its neighbours' edge, even that of a text.
			const agree =
				near.length === 2 && Math.abs(near[0].box.left - near[1].box.left) <= limits.EDGE_PX;
			const asBoxes = (other) =>
				drawn(part) && (drawn(other) || (agree && near.some(drawn) && fills(part, around)));
			// A first line further out than the lines under it is their title.
			const heads = index === 0 && near.length === 2 && part.box.left < near[0].box.left;
			const shifts = near.map((other) => misses(part, other, !heads && asBoxes(other)));
			// The odd one out of three, or the second of two.
			const odd = near.length === 2 ? shifts.every(Boolean) : index > 0 && Boolean(shifts[0]);
			return odd ? [{ part, other: near[0], shift: shifts[0] }] : [];
		});
	}

	geometry.rules['shared-edge'] = () =>
		model
			.elements()
			.filter((element) => element.children.length > 1 && isColumn(element))
			.flatMap(shiftedRows)
			// Two blocks that miss each other are one mistake, told once.
			.filter(({ other }, index, all) => all[index - 1]?.part !== other)
			.map(({ part, other, shift }) => ({
				element: part.element,
				detail: `starts ${geometry.px(shift)} beside « ${model.describe(other.element)} »`,
				boxes: [part.box, other.box]
			}));
})(window.__visualGeometry);
