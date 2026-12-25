// tools/test/lib/visual-geometry/page/rows.js

/**
 * ==============================================================================
 * MODULE: Row Rules
 * DESCRIPTION:
 * What stands on one line stands on one level (« row-middle »), and a small
 * control that belongs to a label stays beside it while there is room
 * (« lone-control »): the Optimiser's radio buttons were placed higher than
 * their labels and its « i » buttons alone on lines of their own (2026-12-23).
 *
 * FEATURES & RATIONALE:
 * 1. Two parts are level when their middles, their tops, their bottoms or
 *    their text baselines meet; only a pair that misses all of them by a
 *    little is a mistake. A pair far apart is a composition.
 * 2. A radio button or a check box stands level with the middle of its label or
 *    of the label's first line: its top or its bottom meeting the label's is
 *    no alignment a reader sees.
 * 3. A close button, a toolbar or a row of actions stands alone on purpose:
 *    only a single small control right after a text is judged.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model, limits } = geometry;

	const middle = (box) => (box.top + box.bottom) / 2;
	const height = (box) => box.bottom - box.top;

	/** The parts of a line box: child elements and the container's own text, left to right. */
	function partsOf(container) {
		const parts = model
			.flow(container)
			.map((element) => ({ element, box: model.ink(element), lines: model.lines(element) }))
			.filter((part) => part.box);
		const own = model.ownLines(container);
		if (own.length)
			parts.push({ element: container, box: model.union(own), lines: own, own: true });
		return parts.sort((a, b) => a.box.left - b.box.left);
	}

	/** Whether a part is drawn as one small object: a control, an icon, a mark. */
	function isObject(part) {
		if (part.own) return false;
		if (model.isControl(part.element)) return true;
		const tall = height(part.box) > limits.ICON_EM * model.em(part.element);
		return part.element.matches('svg, img') && !tall;
	}

	/** How far two parts of a row are from being level, by their nearest reading. */
	function offLevel(object, other) {
		// A mark in a paragraph stands on one of its lines, not always the first.
		const [line] = [...other.lines].sort(
			(a, b) => Math.abs(middle(a) - middle(object.box)) - Math.abs(middle(b) - middle(object.box))
		);
		const own = object.lines[0];
		const levels = [other.box, ...other.lines.slice(0, 1)].map(middle);
		if (model.isToggle(object.element))
			return levels
				.map((level) => middle(object.box) - level)
				.sort((a, b) => Math.abs(a) - Math.abs(b))[0];
		const pairs = [
			[middle(object.box), middle(other.box)],
			[object.box.top, other.box.top],
			[object.box.bottom, other.box.bottom]
		];
		if (line) pairs.push([middle(object.box), middle(line)]);
		if (line && own) pairs.push([own.bottom, line.bottom], [middle(own), middle(line)]);
		return pairs
			.map(([mine, theirs]) => mine - theirs)
			.sort((a, b) => Math.abs(a) - Math.abs(b))[0];
	}

	/** Whether two parts stand side by side; a label counts with the room it keeps for the pointer. */
	function sharesLine(object, part) {
		const box = part.own ? part.box : model.union([part.box, model.rect(part.element)]);
		const shared = Math.min(box.bottom, object.box.bottom) - Math.max(box.top, object.box.top);
		return shared > height(object.box) / 4;
	}

	/** The nearest part on the same line that carries text or is an object too. */
	function besideOf(parts, index) {
		const object = parts[index];
		const near = parts
			.filter((part) => part !== object)
			.filter((part) => sharesLine(object, part))
			.filter((part) => part.lines.length || isObject(part))
			.map((part) => ({
				part,
				gap: Math.max(part.box.left - object.box.right, object.box.left - part.box.right)
			}))
			.filter(({ gap }) => gap >= -1 && gap < limits.NEIGHBOUR_EM * model.em(object.element))
			.sort((a, b) => a.gap - b.gap);
		return near.length ? near[0].part : null;
	}

	/** The objects of one container that are nearly level with their neighbour. */
	function unlevel(container) {
		const parts = partsOf(container);
		if (parts.length < 2) return [];
		return parts.flatMap((object, index) => {
			if (!isObject(object)) return [];
			const other = besideOf(parts, index);
			if (!other || (isObject(other) && index > parts.indexOf(other))) return [];
			const off = offLevel(object, other);
			const em = model.em(other.element);
			// A box to tick has one label: far from its line it is still its own.
			const most = model.isToggle(object.element) ? limits.NEIGHBOUR_EM * em : em;
			const least = Math.max(limits.EDGE_PX, limits.LEVEL_EM * em);
			if (Math.abs(off) <= least || Math.abs(off) > most) return [];
			return [
				{
					element: object.element,
					detail: `stands ${geometry.px(Math.abs(off))} ${off < 0 ? 'above' : 'below'} the level of « ${model.describe(other.element)} »`,
					boxes: [object.box, other.lines[0] || other.box]
				}
			];
		});
	}

	geometry.rules['row-middle'] = () =>
		model
			.elements()
			.filter((element) => !model.isDrawing(element))
			.flatMap(unlevel);

	/** A control as small as a mark: « i », « ? », an icon. */
	function isMark(element) {
		const box = model.ink(element);
		if (!box || !element.matches('button, [role="button"]')) return false;
		return (
			box.right - box.left <= limits.MARK_EM * model.em(element) &&
			model.textOf(element).length <= 1 &&
			model.inFlow(element)
		);
	}

	/** The block that holds nothing but this control, and the block before it. */
	function placeOf(element) {
		let block = element;
		while (
			block.parentElement &&
			block.parentElement !== document.body &&
			model.flow(block.parentElement).length === 1 &&
			!model.ownLines(block.parentElement).length &&
			!model.painted(block.parentElement)
		)
			block = block.parentElement;
		const siblings = block.parentElement ? model.flow(block.parentElement) : [];
		return { block, previous: siblings[siblings.indexOf(block) - 1] || null, siblings };
	}

	geometry.rules['lone-control'] = () =>
		model
			.elements()
			.filter(isMark)
			.flatMap((element) => {
				const { block, previous, siblings } = placeOf(element);
				if (!previous) return [];
				const box = model.ink(element);
				const shares = siblings.some((other) => {
					const theirs = other === block ? null : model.ink(other);
					return theirs && theirs.top < box.bottom - 1 && theirs.bottom > box.top + 1;
				});
				const last = model.lines(previous).at(-1);
				if (shares || !last || model.painted(previous)) return [];
				const room = model.rect(block.parentElement).right - last.right;
				const needed = box.right - box.left + model.em(element) / 2;
				if (room < needed || box.top < last.bottom - 1) return [];
				return [
					{
						element,
						detail: `alone on its line though « ${model.describe(previous)} » leaves ${geometry.px(room)} beside it`,
						boxes: [box, last]
					}
				];
			});
})(window.__visualGeometry);
