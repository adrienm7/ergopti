// tools/test/lib/visual-geometry/page/spacing.js

/**
 * ==============================================================================
 * MODULE: Spacing Rules
 * DESCRIPTION:
 * Items of one list or grid are evenly spaced (« uneven-gap »), a card keeps
 * the same room as its sister cards and on its two sides (« uneven-padding »),
 * and nothing keeps room for what it does not show (« empty-room »): a closed
 * disclosure of the Optimiser left a blank strip under its title (2026-12-23).
 *
 * FEATURES & RATIONALE:
 * 1. Gaps are read between drawn boxes and compared only between items of one
 *    kind (same tag and classes) that follow each other directly.
 * 2. A card stretched to its row's height has room under its text on purpose:
 *    only the tallest card of a row is judged for the room it keeps.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model, limits } = geometry;

	/** Runs of at least three direct siblings of one kind, each with a box. */
	function runsOf(container) {
		const runs = [];
		let run = [];
		for (const element of model.flow(container)) {
			const kind = model.signature(element);
			if (run.length && model.signature(run[0]) !== kind) {
				runs.push(run);
				run = [];
			}
			run.push(element);
		}
		runs.push(run);
		return runs.filter((each) => each.length >= limits.RUN_LENGTH);
	}

	/** Items one under the other, in one column. */
	const stacked = (a, b) => b.top >= a.bottom - 1 && Math.abs(b.left - a.left) <= 1;
	const beside = (a, b) => b.left >= a.right - 1 && b.top < a.bottom && b.bottom > a.top;

	/** The gaps of a run along one axis, each with the item it precedes. */
	function gapsOf(run, follows, distance) {
		const gaps = [];
		for (let index = 1; index < run.length; index++) {
			const [before, after] = [model.rect(run[index - 1]), model.rect(run[index])];
			if (follows(before, after)) gaps.push({ element: run[index], size: distance(before, after) });
		}
		return gaps;
	}

	/** The gap that most items share, when most of them share one. */
	function commonOf(sizes) {
		const near = (size) => sizes.filter((other) => Math.abs(other - size) <= limits.EDGE_PX).length;
		const best = [...sizes].sort((a, b) => near(b) - near(a))[0];
		return near(best) > sizes.length / 2 ? best : null;
	}

	function unevenGaps(run) {
		const axes = [
			gapsOf(run, stacked, (a, b) => b.top - a.bottom),
			gapsOf(run, beside, (a, b) => b.left - a.right)
		];
		return axes.flatMap((gaps) => {
			if (gaps.length < 2) return [];
			const sizes = gaps.map((gap) => gap.size);
			const common = commonOf(sizes) ?? Math.min(...sizes);
			return gaps
				.filter(({ size }) => Math.abs(size - common) > limits.EDGE_PX)
				.map(({ element, size }) => ({
					element,
					detail: `is ${geometry.px(size)} from the item before it, the others ${geometry.px(common)}`,
					boxes: [model.rect(element), model.rect(element.previousElementSibling || element)]
				}));
		});
	}

	const containers = () =>
		model.elements().filter((element) => !model.isDrawing(element) && element.children.length);

	geometry.rules['uneven-gap'] = () =>
		containers()
			.filter((element) => !element.matches('tr, tbody, table, thead'))
			// The marks of a sentence are spaced by its words.
			.filter((element) => !model.ownLines(element).length)
			.flatMap(runsOf)
			.flatMap(unevenGaps);

	/** A drawn box that holds blocks: a card or a panel, not a control. */
	function isCard(element) {
		return (
			model.painted(element) &&
			!model.isDrawing(element) &&
			!model.isControl(element) &&
			!element.matches(
				'td, th, tr, summary, code, kbd, pre, body, [role="option"], [role="treeitem"]'
			) &&
			!model.spansWindow(model.rect(element)) &&
			model.flow(element).length > 0 &&
			model.rect(element).right - model.rect(element).left > limits.CARD_EM * model.em(element)
		);
	}

	/** The room a card keeps on each side of what it holds, in the window's pixels. */
	function roomOf(card) {
		const [box, inside] = [model.rect(card), model.room(card)];
		return {
			left: inside.left - box.left,
			right: box.right - inside.right,
			top: inside.top - box.top
		};
	}

	/** Cards of one kind under one parent, side by side or stacked. */
	function sistersOf(card) {
		return model
			.flow(card.parentElement)
			.filter((other) => other !== card && model.signature(other) === model.signature(card));
	}

	geometry.rules['uneven-padding'] = () =>
		containers()
			.filter(isCard)
			.flatMap((card) => {
				const room = roomOf(card);
				const boxes = [model.rect(card)];
				const parts = model.flow(card);
				// A field that holds its own button, a tab with its cross.
				const held = [parts[0], parts.at(-1)].some(model.isControl);
				// A line on one side alone (an accent, a separator) takes its own width.
				const [start, end] = ['Left', 'Right'].map((side) =>
					parseFloat(model.style(card)[`border${side}Width`])
				);
				const marked = held || start !== end;
				if (!marked && Math.abs(room.left - room.right) > limits.EDGE_PX)
					return [
						{
							element: card,
							detail: `keeps ${geometry.px(room.left)} on its left and ${geometry.px(room.right)} on its right`,
							boxes
						}
					];
				const first = sistersOf(card)[0];
				if (!first) return [];
				const theirs = roomOf(first);
				const side = ['left', 'top'].find(
					(name) => Math.abs(room[name] - theirs[name]) > limits.EDGE_PX
				);
				if (!side || first.compareDocumentPosition(card) & Node.DOCUMENT_POSITION_PRECEDING)
					return [];
				return [
					{
						element: card,
						detail: `keeps ${geometry.px(room[side])} on its ${side}, its sister ${geometry.px(theirs[side])}`,
						boxes: [...boxes, model.rect(first)]
					}
				];
			});

	/** Whether a box shares its row with a taller one, which gives it its height. */
	function stretched(element) {
		const box = model.rect(element);
		// The item of a grid is often a wrapper around the card it stretches.
		if (model.flow(element.parentElement).length === 1 && element.parentElement !== document.body)
			return stretched(element.parentElement);
		return model
			.children(element.parentElement)
			.some(
				(other) =>
					other !== element &&
					model.rect(other).top < box.bottom - 1 &&
					model.rect(other).bottom > box.top + 1
			);
	}

	/** Room kept at the foot of a box beyond the room at its head. */
	function emptyRoom(element) {
		const box = model.rect(element);
		const held = model.filled(element);
		if (!held || stretched(element)) return [];
		// A legend stands on the frame: the room at the head is then the declared one.
		const inside = model.room(element);
		const head = Math.max(
			held.top - box.top,
			element.matches('fieldset') ? inside.top - box.top : 0
		);
		const foot = box.bottom - held.bottom;
		const closed = element.matches('details:not([open])');
		const most =
			Math.max(head, 0) + (closed ? limits.CLOSED_FOOT_EM : limits.FOOT_EM) * model.em(element);
		if (foot <= Math.max(most, head + limits.EDGE_PX)) return [];
		return [
			{
				element,
				detail: `keeps ${geometry.px(foot)} empty at its foot, ${geometry.px(head)} at its head`,
				boxes: [box, held]
			}
		];
	}

	geometry.rules['empty-room'] = () =>
		containers()
			.filter((element) => element.matches('details:not([open])') || isCard(element))
			// A list that scrolls keeps the height of its window, filled or not.
			.filter((element) => !/auto|scroll/.test(model.style(element).overflowY))
			.flatMap(emptyRoom);
})(window.__visualGeometry);
