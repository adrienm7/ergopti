// common/ui/widget_painter.js

/**
 * ==============================================================================
 * MODULE: Widget Painter
 * DESCRIPTION:
 * Paints the shapes of a desktop widget (metrics/engine/widgets/widget_drawing.lua)
 * as an SVG, so the gallery shows the very drawing the desktop gets.
 * ==============================================================================
 */
'use strict';
{
	const SVG = 'http://www.w3.org/2000/svg';
	const FULL_TURN = 360;
	const HALF_TURN = 180;
	const LINE_HEIGHT = 1.25;
	const NOTE_STEP = 5;
	const ANCHORS = Object.freeze({ start: 'start', center: 'middle', end: 'end' });

	const node = (name, attributes) => {
		const made = document.createElementNS(SVG, name);
		for (const [key, value] of Object.entries(attributes)) made.setAttribute(key, value);
		return made;
	};

	/** @returns {number} Where a text is anchored in its box. */
	const anchorAt = ({ x, w, align }) =>
		align === 'end' ? x + w : align === 'center' ? x + w / 2 : x;

	/** An arc of a ring; a whole turn is a circle. */
	function ring({ x, y, w, size, turn, sweep }, color) {
		const radius = (w - size) / 2;
		const [cx, cy] = [x + w / 2, y + w / 2];
		const stroke = { fill: 'none', stroke: color, 'stroke-width': size, 'stroke-linecap': 'round' };
		if (sweep >= FULL_TURN) return node('circle', { cx, cy, r: radius, ...stroke });
		const at = (degrees) => {
			const angle = ((degrees - 90) * Math.PI) / HALF_TURN;
			return `${cx + radius * Math.cos(angle)} ${cy + radius * Math.sin(angle)}`;
		};
		const large = sweep > HALF_TURN ? 1 : 0;
		return node('path', {
			d: `M ${at(turn)} A ${radius} ${radius} 0 ${large} 1 ${at(turn + sweep)}`,
			...stroke
		});
	}

	const pathOf = (points) =>
		points.map((place, i) => (i % 2 ? place : `${i ? 'L' : 'M'} ${place}`)).join(' ');

	const PAINT = Object.freeze({
		box: ({ x, y, w, h, size }, fill) =>
			node('rect', { x, y, width: w, height: h, rx: size, fill }),
		ring,
		line: ({ points, size }, stroke) =>
			node('path', {
				d: pathOf(points),
				fill: 'none',
				stroke,
				'stroke-width': size,
				'stroke-linecap': 'round',
				'stroke-linejoin': 'round'
			}),
		area: ({ points }, fill) => node('path', { d: `${pathOf(points)} Z`, fill }),
		text: (shape, fill) => {
			const made = node('text', {
				x: anchorAt(shape),
				y: shape.foot,
				fill,
				'font-size': shape.size,
				'font-weight': shape.strong ? 700 : 400,
				'text-anchor': ANCHORS[shape.align]
			});
			made.textContent = shape.text;
			return made;
		},
		note: (shape, fill) => {
			const made = node('foreignObject', {
				x: shape.x,
				y: shape.y,
				width: shape.w,
				height: shape.h
			});
			const text = document.createElement('div');
			text.className = 'widget-note';
			text.style.color = fill;
			text.style.fontSize = `${shape.size}px`;
			text.style.lineHeight = LINE_HEIGHT;
			text.textContent = shape.text;
			made.append(text);
			return made;
		}
	});

	/** Makes a text that is wider, or a note that is taller, than its box smaller. */
	function fit(made, shape) {
		if (shape.kind === 'note') {
			const text = made.firstChild;
			const isOut = () => text.offsetHeight > shape.h || text.scrollWidth > shape.w;
			// While it is fitted a word is never cut, so a word too wide shows as one.
			text.style.overflowWrap = 'normal';
			for (let size = shape.size; isOut() && size - NOTE_STEP >= shape.least; size -= NOTE_STEP)
				text.style.fontSize = `${size - NOTE_STEP}px`;
			text.style.overflowWrap = '';
			return;
		}
		const wide = made.getComputedTextLength();
		if (wide > shape.w) made.setAttribute('font-size', (shape.size * shape.w) / wide);
	}

	/**
	 * Replaces what an element holds with a widget.
	 * @param {HTMLElement} holder Where it goes; it must be on the page, so texts can be measured.
	 * @param {{w: number, h: number, said: string, shapes: object[]}} drawing The engine's drawing.
	 * @param {Record<string, string>} colors The color of each role.
	 * @param {number} opacity The ground's, in percent.
	 */
	window.paintWidget = (holder, drawing, colors, opacity) => {
		const svg = node('svg', {
			viewBox: `0 0 ${drawing.w} ${drawing.h}`,
			role: 'img',
			'aria-label': drawing.said,
			direction: 'ltr'
		});
		holder.replaceChildren(svg);
		for (const shape of drawing.shapes) {
			const made = PAINT[shape.kind](shape, colors[shape.color]);
			if (shape.color === 'ground') made.setAttribute('fill-opacity', opacity / 100);
			svg.append(made);
			if (shape.text) fit(made, shape);
		}
	};
}
