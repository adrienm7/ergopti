// _shared/ui/keyboard_map/marks.js

/**
 * ==============================================================================
 * MODULE: Keyboard Map Marks
 * DESCRIPTION:
 * What « My keyboard » draws over keyviz's keys: one small mark per kind of
 * behaviour, a warning on a key with a conflict, and the numbered links between
 * the keys of a combination.
 *
 * FEATURES & RATIONALE:
 * 1. A kind has a shape of its own, the same on the keys, the filters and the
 *    list: a colour alone never carries a meaning.
 * 2. A link runs between the keys (routes.js), and its number is the one the
 *    list gives.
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
	const WARNING = Object.freeze({ right: 0.2, top: 0.08, half: 0.15, height: 0.27, text: 0.2 });
	const LINK = Object.freeze({ head: 0.17, badge: 0.17, text: 0.22 });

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

	const linkGroup = (faint, parts) => svg('g', faint ? { class: 'km-faint' } : {}, parts);

	/** One link's line, and its arrow when the order matters. */
	function line({ points, ordered, faint }, unit) {
		const way = `M${points.map(({ x, y }) => `${x} ${y}`).join('L')}`;
		const [before, end] = points.slice(-2);
		const angle = Math.atan2(end.y - before.y, end.x - before.x);
		const wing = (turn) =>
			`L${end.x - LINK.head * unit * Math.cos(angle + turn)} ${end.y - LINK.head * unit * Math.sin(angle + turn)}`;
		return linkGroup(faint, [
			svg('path', { class: 'km-halo', d: way }),
			svg('path', { class: 'km-line', d: way }),
			ordered
				? svg('path', { class: 'km-head', d: `M${end.x} ${end.y}${wing(-0.5)}${wing(0.5)}z` })
				: svg('path', { class: 'km-gap', d: way })
		]);
	}

	/** One link's number. */
	function badge({ at, number, faint }, unit) {
		const text = svg('text', {
			x: at.x,
			y: at.y,
			'font-size': LINK.text * unit,
			'text-anchor': 'middle',
			'dominant-baseline': 'central'
		});
		text.textContent = String(number);
		return linkGroup(faint, [svg('circle', { cx: at.x, cy: at.y, r: LINK.badge * unit }), text]);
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
	 * Draws over a board just drawn; an earlier drawing of this module is replaced.
	 * @param {Element} board - Holds keyviz's SVG.
	 * @param {object} geometry - The one it was drawn with.
	 * @param {{marks: Map<string, string[]>, warned: Set<string>, links: object[]}} what
	 */
	function draw(board, geometry, { marks, warned, links }) {
		const root = board.querySelector('svg.keyviz');
		for (const old of root.querySelectorAll('.km-over')) old.remove();
		const { gap, unit } = KEYVIZ.DRAWING;
		const add = (id, drawing) => {
			const { w } = geometry.keys.find((key) => key.id === id);
			root.querySelector(`[data-key-id="${id}"]`).append(drawing(((w || 1) - gap) * unit, unit));
		};
		for (const [id, kinds] of marks)
			if (kinds.length) add(id, (width) => keyMarks(kinds, width, unit));
		for (const id of warned) add(id, warning);
		const place = placer(root, geometry, unit);
		const drawn = links.flatMap(({ codes, ...look }, index) => {
			const way = KeyboardMapRoutes.route(geometry, codes, index);
			return way ? [{ ...look, points: way.points.map(place), at: place(way.number) }] : [];
		});
		// The numbers lie over every line, so none is hidden by another link.
		const parts = [line, badge].flatMap((part) => drawn.map((link) => part(link, unit)));
		if (parts.length) root.append(over('km-links', parts));
	}

	return { draw, mark };
})();
