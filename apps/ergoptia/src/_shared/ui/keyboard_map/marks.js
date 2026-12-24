// _shared/ui/keyboard_map/marks.js

/**
 * ==============================================================================
 * MODULE: Keyboard Map Marks
 * DESCRIPTION:
 * What « My keyboard » draws over keyviz's keys: one small mark per kind of
 * behaviour, a warning on a key with a conflict, the numbers of the combinations
 * it is in, and the links between the keys of a combination.
 *
 * FEATURES & RATIONALE:
 * 1. A kind has a shape of its own, the same on the keys, the filters and the
 *    list: a colour alone never carries a meaning.
 * 2. A link runs between the keys (routes.js); the numbers on the keys are the
 *    ones the list gives, so a combination is found without its link.
 * 3. Everything here is hidden from assistive technology: the key's name and
 *    the list say it in words.
 * ==============================================================================
 */

const KeyboardMapMarks = (function () {
	'use strict';

	const NS = 'http://www.w3.org/2000/svg';
	// Each mark on a 12 by 12 grid.
	const GRID = 12;
	const SHAPES = Object.freeze({
		layer: 'M2 9V3h6M4 11V5h7v6z',
		remap: 'M1 6h9M7 2.5 10.5 6 7 9.5',
		press: 'M3 3.5a3 2.5 0 1 0 6 0a3 2.5 0 1 0-6 0M1 10.5h10',
		repeat:
			'M1 6a1.8 1.8 0 1 0 3.6 0A1.8 1.8 0 1 0 1 6M7.4 6a1.8 1.8 0 1 0 3.6 0a1.8 1.8 0 1 0-3.6 0',
		combination:
			'M1 6a2.8 2.8 0 1 0 5.6 0A2.8 2.8 0 1 0 1 6M5.4 6a2.8 2.8 0 1 0 5.6 0a2.8 2.8 0 1 0-5.6 0',
		shortcut: 'M6 1.5v9M1.5 6h9'
	});
	// Sizes and places, in key units.
	const MARK = Object.freeze({ size: 0.2, step: 0.25, y: 0.6 });
	// The warning ends above the key's label, which may reach under it.
	const WARNING = Object.freeze({ right: 0.18, top: 0.02, half: 0.15, height: 0.27, text: 0.2 });
	const NUMBER = Object.freeze({ size: 0.14, step: 0.3, y: 0.68, text: 0.19 });
	const LINK = Object.freeze({ head: 0.17 });

	/** An SVG element. */
	function svg(tag, attributes, children) {
		const node = document.createElementNS(NS, tag);
		for (const [name, value] of Object.entries(attributes)) node.setAttribute(name, value);
		node.append(...(children || []));
		return node;
	}

	/** A kind's mark, for a filter or a line of the list. */
	const mark = (kind) =>
		svg(
			'svg',
			{ viewBox: `0 0 ${GRID} ${GRID}`, class: `km-mark km-${kind}`, 'aria-hidden': 'true' },
			[svg('path', { d: SHAPES[kind] })]
		);

	/** The group of what is drawn over a key or the board. */
	const over = (name, children) =>
		svg('g', { class: `km-over ${name}`, 'aria-hidden': 'true' }, children);

	/** The marks of a key, side by side under its label. */
	function keyMarks(kinds, width, unit) {
		const start = width / 2 - (MARK.step * unit * (kinds.length - 1)) / 2 - (MARK.size * unit) / 2;
		return over(
			'km-marks',
			kinds.map((kind, index) =>
				svg('path', {
					class: `km-${kind}`,
					d: SHAPES[kind],
					transform: `translate(${start + index * MARK.step * unit} ${MARK.y * unit}) scale(${(MARK.size * unit) / GRID})`
				})
			)
		);
	}

	/** The warning of a key with a conflict, in its top right corner. */
	function warning(width, unit) {
		const [x, top] = [width - WARNING.right * unit, WARNING.top * unit];
		const text = svg('text', {
			x,
			y: top + WARNING.height * unit * 0.88,
			'font-size': WARNING.text * unit,
			'text-anchor': 'middle'
		});
		text.textContent = '!';
		const half = WARNING.half * unit;
		return over('km-warning', [
			svg('path', { d: `M${x} ${top}l${half} ${WARNING.height * unit}h${-2 * half}z` }),
			text
		]);
	}

	/** One link's line, and its arrow when the order matters. */
	function line({ points, ordered }, unit) {
		const way = `M${points.map(({ x, y }) => `${x} ${y}`).join('L')}`;
		const [before, end] = points.slice(-2);
		const angle = Math.atan2(end.y - before.y, end.x - before.x);
		const wing = (turn) =>
			`L${end.x - LINK.head * unit * Math.cos(angle + turn)} ${end.y - LINK.head * unit * Math.sin(angle + turn)}`;
		return svg('g', {}, [
			svg('path', { class: 'km-halo', d: way }),
			svg('path', { class: 'km-line', d: way }),
			ordered
				? svg('path', { class: 'km-head', d: `M${end.x} ${end.y}${wing(-0.5)}${wing(0.5)}z` })
				: svg('path', { class: 'km-gap', d: way })
		]);
	}

	/** The numbers of a key's combinations, under its label; the last says when more follow. */
	function keyNumbers(numbers, width, unit) {
		const most = Math.max(1, Math.floor(width / (NUMBER.step * unit)));
		const shown = numbers.length > most ? [...numbers.slice(0, most - 1), '…'] : numbers;
		const start = width / 2 - (NUMBER.step * unit * (shown.length - 1)) / 2;
		return over(
			'km-numbers',
			shown.flatMap((number, index) => {
				const at = { x: start + index * NUMBER.step * unit, y: NUMBER.y * unit };
				const text = svg('text', {
					...at,
					'font-size': NUMBER.text * unit,
					'text-anchor': 'middle',
					'dominant-baseline': 'central'
				});
				text.textContent = String(number);
				return [svg('circle', { cx: at.x, cy: at.y, r: NUMBER.size * unit }), text];
			})
		);
	}

	/** Where key units start in the board's own space, read from a key it draws. */
	function placer(root, geometry, unit) {
		const key = geometry.keys.find((each) => !each.r);
		const { e, f } = root
			.querySelector(`[data-key-id="${key.id}"]`)
			.transform.baseVal.consolidate().matrix;
		// A key's drawing leaves half the gap on each side of its place.
		const half = (unit * KEYVIZ.DRAWING.gap) / 2;
		const [x, y] = [e - half - key.x * unit, f - half - key.y * unit];
		return (point) => ({ x: x + point.x * unit, y: y + point.y * unit });
	}

	/**
	 * Draws on the keys of a board just drawn.
	 * @param {Element} board - Holds keyviz's SVG.
	 * @param {object} geometry - The one it was drawn with.
	 * @param {{marks: Map<string, string[]>, numbers: Map<string, number[]>, warned: Set<string>}} what
	 */
	function draw(board, geometry, { marks, numbers, warned }) {
		const root = board.querySelector('svg.keyviz');
		const { gap, unit } = KEYVIZ.DRAWING;
		const put = (id, drawing, place) => {
			const key = geometry.keys.find((each) => each.id === id);
			if (key)
				place(
					root.querySelector(`[data-key-id="${id}"]`),
					drawing(((key.w || 1) - gap) * unit, unit)
				);
		};
		const add = (id, drawing) => put(id, drawing, (key, drawn) => key.append(drawn));
		for (const [id, kinds] of marks)
			if (kinds.length) add(id, (width) => keyMarks(kinds, width, unit));
		// The numbers lie over the whole board, so that no link hides one.
		for (const [id, list] of numbers)
			put(
				id,
				(width) => keyNumbers(list, width, unit),
				(key, drawn) => {
					drawn.setAttribute('transform', key.getAttribute('transform'));
					root.append(drawn);
				}
			);
		for (const id of warned) add(id, warning);
	}

	/**
	 * Draws the links over the keys, in place of the ones before.
	 * @param {Element} board
	 * @param {object} geometry
	 * @param {{codes: string[], ordered: boolean}[]} links
	 */
	function link(board, geometry, links) {
		const root = board.querySelector('svg.keyviz');
		for (const old of root.querySelectorAll('.km-links')) old.remove();
		const { unit } = KEYVIZ.DRAWING;
		const place = placer(root, geometry, unit);
		const drawn = links.flatMap(({ codes, ordered }, index) => {
			const points = KeyboardMapRoutes.route(geometry, codes, index);
			return points ? [line({ points: points.map(place), ordered }, unit)] : [];
		});
		if (drawn.length) root.insertBefore(over('km-links', drawn), root.querySelector('.km-numbers'));
	}

	return { draw, link, mark };
})();
