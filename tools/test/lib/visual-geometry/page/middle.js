// tools/test/lib/visual-geometry/page/middle.js

/**
 * ==============================================================================
 * MODULE: Middle and Choice Rules
 * DESCRIPTION:
 * A drawn box of one line keeps the same room above and below what it says
 * (« off-middle »): a disclosure bar of the hotstring editor held its words
 * 4 px too low, pulled by a margin of its summary (2026-12-31). The choices of
 * one question stand together (« loose-choices »): the space goes between the
 * questions.
 *
 * FEATURES & RATIONALE:
 * 1. The room is read between the box and the line itself, so a margin, a
 *    padding, a gap and a line height count alike.
 * 2. A choice drawn as a card of its own is a card: its room is judged there.
 * 3. A choice keeps the height of its target, never more: past that, the room
 *    between two choices is one that belongs elsewhere.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model, limits } = geometry;

	/** Whether nothing a box holds is drawn above or below its line. */
	function holdsOnly(element, line) {
		const held = model.filled(element);
		return held.top >= line.top - limits.EDGE_PX && held.bottom <= line.bottom + limits.EDGE_PX;
	}

	/** Whether an element holds something to press: a toolbar, judged by its row. */
	const isToolbar = (element) =>
		Array.from(element.querySelectorAll('a[href], button, input, select')).some(model.visible);

	/** Whether a box sets its line at its head or its foot on purpose, as a key sets its name. */
	const isSetAside = (element) => /^(flex-)?(start|end)$/.test(model.style(element).alignItems);

	/** A drawn box that says one line: a button, a closed disclosure, a label. */
	function isBar(element) {
		const box = model.rect(element);
		return (
			(model.painted(element) || element.matches('details:not([open])')) &&
			!model.isDrawing(element) &&
			!isToolbar(element) &&
			!isSetAside(element) &&
			!element.matches(
				'input, select, textarea, fieldset, td, th, [contenteditable], [role="textbox"]'
			) &&
			box.bottom - box.top <= limits.BAR_EM * model.em(element) &&
			model.lines(element).length === 1 &&
			// Beside a drawing, the words are placed with it.
			holdsOnly(element, model.lines(element)[0])
		);
	}

	geometry.rules['off-middle'] = () =>
		model
			.elements()
			.filter(isBar)
			.flatMap((element) => {
				const [box, held] = [model.rect(element), model.lines(element)[0]];
				const [head, foot] = [held.top - box.top, box.bottom - held.bottom];
				if (Math.abs(head - foot) / 2 <= limits.LEVEL_EM * model.em(element)) return [];
				return [
					{
						element,
						detail: `keeps ${geometry.px(head)} above its line and ${geometry.px(foot)} below`,
						boxes: [box, held]
					}
				];
			});

	/** The block of a choice: the largest one around it that holds no other choice. */
	function choiceOf(toggle) {
		let block = toggle;
		while (
			block.parentElement &&
			block.parentElement.querySelectorAll('input[type="radio"]').length === 1
		)
			block = block.parentElement;
		return block;
	}

	/** The radio buttons of each question, in order. */
	function questions() {
		const byName = new Map();
		for (const toggle of model.elements())
			if (toggle.matches('input[type="radio"]')) {
				const key = `${toggle.name} ${toggle.form ? model.describe(toggle.form) : ''}`;
				byName.set(key, [...(byName.get(key) || []), toggle]);
			}
		return [...byName.values()];
	}

	geometry.rules['loose-choices'] = () =>
		questions().flatMap((toggles) => {
			const choices = toggles
				.map((toggle) => ({ element: choiceOf(toggle), lines: model.lines(choiceOf(toggle)) }))
				.filter(({ element, lines }) => lines.length && !model.painted(element));
			const zoom = toggles[0].currentCSSZoom || 1;
			const target = limits.TARGET_REM * model.em(document.documentElement) * zoom;
			return choices.slice(1).flatMap(({ element, lines }, index) => {
				const before = choices[index].lines.at(-1);
				const first = lines[0];
				const gap = first.top - before.bottom;
				const most = target - (first.bottom - first.top) + limits.EDGE_PX;
				if (gap <= most) return [];
				return [
					{
						element,
						detail: `is ${geometry.px(gap)} from the choice before it, ${geometry.px(most)} at most`,
						boxes: [model.rect(element), before]
					}
				];
			});
		});
})(window.__visualGeometry);
