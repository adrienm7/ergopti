// tools/test/lib/visual-geometry/page/model.js

/**
 * ==============================================================================
 * MODULE: Visual Geometry Model
 * DESCRIPTION:
 * What a reader sees of a document, measured inside the page: which boxes are
 * drawn, where each block's visible edge is, which lines its text makes and
 * how its children fall into rows. Every rule of the visual geometry gate
 * reads this model, so « the left edge of a panel » means one thing in all
 * of them.
 *
 * FEATURES & RATIONALE:
 * 1. The edge of a block is the edge of what it draws (its border or fill,
 *    else its text), never of its transparent box: a shifted panel inside a
 *    straight wrapper is seen shifted.
 * 2. A drawing (keyboard, chart, picture) is one box: its inside is its own
 *    two-dimensional composition.
 * 3. Styles and boxes are read once per element and kept: the rules read the
 *    same elements many times.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { DRAWINGS, CONTROLS, TOGGLES } = geometry.selectors;

	/** The union of rectangles, or null when there is none. */
	function union(rects) {
		if (!rects.length) return null;
		return {
			left: Math.min(...rects.map((rect) => rect.left)),
			top: Math.min(...rects.map((rect) => rect.top)),
			right: Math.max(...rects.map((rect) => rect.right)),
			bottom: Math.max(...rects.map((rect) => rect.bottom))
		};
	}

	/** Alpha of a computed colour. */
	function alphaOf(colour) {
		if (colour === 'transparent') return 0;
		const found = /(?:\/|rgba\([^,]+,[^,]+,[^,]+,)\s*([\d.]+)\s*\)$/.exec(colour);
		return found ? Number(found[1]) : 1;
	}

	/** Remembers what a function answered for each element. */
	function kept(read) {
		const known = new Map();
		return (element) => {
			if (!known.has(element)) known.set(element, read(element));
			return known.get(element);
		};
	}

	const style = kept((element) => getComputedStyle(element));

	const rect = kept((element) => {
		const { left, top, right, bottom } = element.getBoundingClientRect();
		return { left, top, right, bottom };
	});

	/** Whether an element is turned: its upright box is not what a reader sees of it. */
	const turned = (element) => {
		const matrix = /^matrix\(([^)]+)\)$/.exec(style(element).transform);
		return (
			matrix !== null &&
			matrix[1]
				.split(',')
				.slice(1, 3)
				.some((part) => Number(part) !== 0)
		);
	};

	const isDrawing = kept((element) => element.matches(DRAWINGS) || turned(element));

	/** A box drawn for screen readers only: one clipped pixel. */
	const spokenOnly = kept((element) => {
		const box = rect(element);
		const css = style(element);
		return (
			box.right - box.left <= 2 &&
			box.bottom - box.top <= 2 &&
			(css.overflow !== 'visible' || css.clipPath !== 'none' || css.clip !== 'auto')
		);
	});

	const visible = kept((element) => {
		const parent = element.parentElement;
		if (parent && parent !== document.body && spokenWithin(parent)) return false;
		return (
			element.checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
			!spokenOnly(element)
		);
	});
	const spokenWithin = kept(
		(element) =>
			spokenOnly(element) || (element.parentElement !== null && spokenWithin(element.parentElement))
	);

	/** Whether an element is laid out beside its siblings rather than placed over them. */
	const inFlow = kept(
		(element) => !/absolute|fixed/.test(style(element).position) && style(element).float === 'none'
	);

	/** Font size in the window's pixels, a CSS zoom included. */
	const em = kept((element) => parseFloat(style(element).fontSize) * (element.currentCSSZoom || 1));

	const SIDES = ['Top', 'Right', 'Bottom', 'Left'];
	const hasBorder = (css, side) =>
		parseFloat(css[`border${side}Width`]) > 0 &&
		css[`border${side}Style`] !== 'none' &&
		alphaOf(css[`border${side}Color`]) > 0;

	/** The colour an element stands on. */
	const ground = kept((element) => {
		for (let node = element.parentElement; node; node = node.parentElement) {
			const colour = style(node).backgroundColor;
			if (alphaOf(colour) > 0) return colour;
		}
		return 'rgb(255, 255, 255)';
	});

	/** A shadow around the box, not a line drawn inside one of its sides. */
	const isLifted = (css) => css.boxShadow !== 'none' && !/inset/.test(css.boxShadow);

	/** A picture that covers its box; an underline drawn as a picture does not. */
	const COVERING = /^(auto|cover|100%( 100%| auto)?)$/;

	/** Whether an element draws a box of its own: a frame on every side, a fill or a shadow. */
	const painted = kept((element) => {
		if (isDrawing(element) || element.matches('input, select, textarea, iframe, video'))
			return true;
		const css = style(element);
		if (css.display === 'inline' || css.display === 'contents') return false;
		// A fill cut to the letters colours the text and draws no box.
		if (/text/.test(css.backgroundClip || css.webkitBackgroundClip)) return false;
		if (SIDES.every((side) => hasBorder(css, side)) || isLifted(css)) return true;
		if (css.backgroundImage !== 'none' && COVERING.test(css.backgroundSize)) return true;
		return alphaOf(css.backgroundColor) > 0 && css.backgroundColor !== ground(element);
	});

	/** The part of a box its children are laid out in: its borders and padding left out. */
	const room = kept((element) => {
		const css = style(element);
		const zoom = element.currentCSSZoom || 1;
		const box = rect(element);
		const taken = (side) =>
			((parseFloat(css[`padding${side}`]) || 0) + (parseFloat(css[`border${side}Width`]) || 0)) *
			zoom;
		return {
			left: box.left + taken('Left'),
			top: box.top + taken('Top'),
			right: box.right - taken('Right'),
			bottom: box.bottom - taken('Bottom')
		};
	});

	/** The rectangles of one text node, one per line and per run. */
	function textRects(node) {
		const range = document.createRange();
		range.selectNodeContents(node);
		return Array.from(range.getClientRects()).filter((box) => box.width > 0 && box.height > 0);
	}

	/** The lines an element's own text makes (not its children's), top to bottom. */
	const ownLines = kept((element) =>
		mergeLines(
			Array.from(element.childNodes)
				.filter((node) => node.nodeType === Node.TEXT_NODE && node.data.trim())
				.flatMap(textRects)
		)
	);

	/** Lines of neighbouring columns a run can stand among. */
	const NEAR_LINES = 16;

	/** Runs that share a line, joined into it. */
	function mergeLines(rects) {
		const lines = [];
		for (const { left, top, right, bottom } of [...rects].sort((a, b) => a.top - b.top)) {
			// Sorted by their top: only the last lines can still share theirs.
			const line = lines
				.slice(-NEAR_LINES)
				.find(
					(each) => Math.min(each.bottom, bottom) - Math.max(each.top, top) > (bottom - top) / 2
				);
			if (line) Object.assign(line, union([line, { left, top, right, bottom }]));
			else lines.push({ left, top, right, bottom });
		}
		return lines;
	}

	/** The children a reader sees, through the boxes that make none (display: contents). */
	const children = kept((element) =>
		Array.from(element.children).flatMap((child) => {
			if (style(child).display === 'contents') return children(child);
			return visible(child) ? [child] : [];
		})
	);

	/** The visible children laid out in the flow. */
	const flow = kept((element) => children(element).filter(inFlow));

	/** Whether an element's first line starts with a mark its text does not hold: an arrow, a quote. */
	const isMarked = (element) =>
		element.matches('q') || (element.matches('summary') && style(element).display === 'list-item');

	/** What a block draws: its own box when it has one, else its text and its children. */
	const ink = kept((element) => {
		if (!visible(element)) return null;
		if (painted(element)) return rect(element);
		const parts = flow(element).map(ink).filter(Boolean);
		const held = union([...ownLines(element), ...parts]);
		if (!held) return held;
		const box = rect(element);
		// What a box scrolls or cuts is not seen past its sides.
		const cut = style(element).display !== 'inline' && style(element).overflowX !== 'visible';
		return {
			...held,
			left: isMarked(element) ? box.left : cut ? Math.max(held.left, box.left) : held.left,
			right: cut ? Math.min(held.right, box.right) : held.right
		};
	});

	/** What a block holds, its own box left out. */
	const content = kept((element) =>
		isDrawing(element)
			? null
			: union([...ownLines(element), ...flow(element).map(ink).filter(Boolean)])
	);

	/** What fills a box: a chart laid over it out of the flow fills it as a block would. */
	const filled = kept((element) =>
		union(
			[
				content(element),
				...Array.from(element.querySelectorAll('canvas, svg, img')).filter(visible).map(rect)
			].filter(Boolean)
		)
	);

	/** Every line of text under an element, its drawings left out. */
	const lines = kept((element) => {
		if (isDrawing(element) || !visible(element)) return [];
		return mergeLines([...ownLines(element), ...children(element).flatMap(lines)]);
	});

	/** The blocks of a column as rows: what overlaps vertically stands in one row. */
	function rowsOf(elements) {
		const rows = [];
		const placed = elements
			.map((element) => ({ element, box: ink(element) }))
			.filter((part) => part.box)
			.sort((a, b) => a.box.top - b.box.top);
		for (const part of placed) {
			const row = rows.at(-1);
			if (row && part.box.top < row.box.bottom - 1) {
				row.parts.push(part);
				row.box = union([row.box, part.box]);
			} else rows.push({ parts: [part], box: part.box });
		}
		for (const row of rows) row.parts.sort((a, b) => a.box.left - b.box.left);
		return rows;
	}

	/** What tells the kind of an element: its tag and its classes, a build's scope hash left out. */
	const signature = kept((element) => {
		const classes = Array.from(element.classList).filter(
			(name) => !/^(s|svelte)-[\w-]{6,}$/.test(name) && !geometry.selectors.STATE.test(name)
		);
		return [element.tagName.toLowerCase(), ...classes].join('.');
	});

	/** The path that names an element in the findings: stable across languages and sizes. */
	const describe = kept((element) => {
		const parts = [];
		for (let node = element; node && node !== document.body; node = node.parentElement) {
			parts.unshift(node.id ? `${node.tagName.toLowerCase()}#${node.id}` : signature(node));
			if (node.id || parts.length === 4) break;
		}
		return parts.join(' > ');
	});

	/** A box as wide as the window: the page's own ground, not a block of it. */
	const spansWindow = (box) => box.right - box.left >= document.documentElement.clientWidth - 1;

	/** The visible elements under one, hidden branches and the inside of drawings skipped whole. */
	function below(element, found) {
		for (const child of element.children) {
			if (style(child).display === 'none') continue;
			if (visible(child)) found.push(child);
			if (!isDrawing(child)) below(child, found);
		}
		return found;
	}

	let all = null;
	/** Every visible element, in the document's order: read once for all the rules. */
	const elements = () => (all ??= below(document.body, [document.body]));

	const textOf = (element) => (element.textContent || '').replace(/\s+/g, ' ').trim();

	geometry.model = {
		style,
		rect,
		visible,
		inFlow,
		em,
		painted,
		ground,
		room,
		ownLines,
		mergeLines,
		textRects,
		lines,
		children,
		flow,
		ink,
		content,
		filled,
		rowsOf,
		signature,
		describe,
		spansWindow,
		textOf,
		textRects,
		union,
		isDrawing,
		isControl: (element) => element.matches(CONTROLS),
		isToggle: (element) => element.matches(TOGGLES),
		elements
	};
})(window.__visualGeometry);
