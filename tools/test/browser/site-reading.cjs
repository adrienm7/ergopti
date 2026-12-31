// tools/test/browser/site-reading.cjs

/**
 * ==============================================================================
 * MODULE: Site Reading Checks
 * DESCRIPTION:
 * What a reader who enlarges or spaces the text needs, measured in the page
 * (TODO « Full accessibility », « Dyslexia and reading »): no text clipped by
 * a box that hides its overflow and no two texts drawn over each other once
 * the WCAG 1.4.12 spacing and 200 % text apply, no justified prose (its
 * uneven word gaps make rivers that dyslexic readers lose their line in,
 * WCAG 1.4.8), and prose lines of at most MAX_LINE_CHARACTERS characters
 * (WCAG 1.4.8 asks for 80 at most; 45 to 80 reads best), and no sentence
 * of 30 words or more in the running text (« long-sentence », WCAG 3.1.5,
 * the plain-language review of the seventh pass made a gate). Nothing placed
 * under the sticky header (the table of contents, the narrow-screen banner)
 * may slide under it once the header grows with the text. On a phone, with
 * 200 % text or 200 % zoom, no page scrolls sideways (« reflow », WCAG
 * 1.4.10): at the 320 px the criterion names and at a common 375 px phone,
 * and at a 400 % zoom of a 1280 × 1024 window, where text must not be
 * clipped or overlap either (« zoom-4x », WCAG 1.4.4 and 1.4.10).
 *
 * The measuring function runs inside the page (page.evaluate), so it only
 * uses what it receives as arguments. site-accessibility.playwright.cjs runs
 * it on every audited page and in every Studio frame of the page (the
 * Comparer, the editor and the Optimiser), and ratchets its counts.
 * ==============================================================================
 */

'use strict';

// WCAG 1.4.8 (AAA, cheap at AA): no more than 80 characters per line.
const MAX_LINE_CHARACTERS = 80;
// The narrowest column whose text may be justified, in rem: about 55 characters. Under it
// the gaps between the words grow too wide to follow a line.
const MIN_JUSTIFIED_REM = 28;
// A paragraph shorter than this cannot show a long line worth measuring.
const MIN_MEASURED_CHARACTERS = 120;
// Plain language (WCAG 3.1.5): a sentence of this many words or more is cut
// in two or rewritten (the seventh pass's review threshold).
const MAX_SENTENCE_WORDS = 29;
// Two text lines overlap when they share at least this share of the shorter
// line's height (a descender touching the next line's ascender is not an
// overlap) and more than OVERLAP_MIN_WIDTH_PX horizontally.
const OVERLAP_MIN_SHARE = 0.25;
const OVERLAP_MIN_WIDTH_PX = 2;
// Sub-pixel rounding of text boxes against their container.
const CLIP_TOLERANCE_PX = 1;
// The site header (SiteHeader.svelte).
const SITE_HEADER_SELECTOR = 'header.top';
// The reflow widths (WCAG 1.4.10 names 320 CSS pixels; 375 is a common phone)
// and the phone's height in CSS pixels.
const REFLOW_WIDTHS = Object.freeze([320, 375]);
const REFLOW_HEIGHT = 640;

// The user style sheet of the WCAG 1.4.12 test (the « text spacing »
// bookmarklet): a reader's own spacing, which the site must not break.
const TEXT_SPACING_CSS = [
	'* { line-height: 1.5 !important; letter-spacing: 0.12em !important;',
	'word-spacing: 0.16em !important; }',
	'p { margin-bottom: 2em !important; }'
].join(' ');

// The site's own reading settings at their largest.
const LARGEST_PREFERENCES = Object.freeze({ text: '200', spacing: 'wide' });

/**
 * The phone reading modes, measured for reflow only: « text-<width> » is the
 * site's largest settings in a phone window of that width, « zoom-<width> »
 * a 200 % browser zoom of a window twice as wide (the same CSS pixels, twice
 * the device pixels).
 */
const PHONE_MODES = Object.fromEntries(
	REFLOW_WIDTHS.flatMap((width) => [
		[
			'text-' + width,
			Object.freeze({
				viewport: Object.freeze({ width, height: REFLOW_HEIGHT }),
				deviceScaleFactor: 1,
				preferences: LARGEST_PREFERENCES,
				styleSheet: null,
				checks: Object.freeze(['reflow'])
			})
		],
		[
			'zoom-' + width,
			Object.freeze({
				viewport: Object.freeze({ width, height: REFLOW_HEIGHT }),
				deviceScaleFactor: 2,
				preferences: null,
				styleSheet: null,
				checks: Object.freeze(['reflow'])
			})
		]
	])
);

/**
 * A 400 % browser zoom of a 1280 × 1024 window, the reference WCAG 1.4.10
 * names for « 320 CSS pixels » (and 256 for content that scrolls sideways):
 * a quarter of the CSS pixels, four times the device pixels. Measured there:
 * reflow (no sideways scroll), text clipped by a box that hides its overflow,
 * text drawn over text, and nothing under the sticky header, whose share of a
 * 256 px window is what 1.4.10 warns about. Left to the other modes: the
 * justification, line length and sentence length, which do not depend on the
 * zoom (« default » measures them), and the 1.4.12 spacing sheet, which
 * 1.4.10 does not combine with the zoom (« zoom » and « text » add it).
 */
const ZOOM_400_MODE = Object.freeze({
	viewport: Object.freeze({ width: 320, height: 256 }),
	deviceScaleFactor: 4,
	preferences: null,
	styleSheet: null,
	checks: Object.freeze(['reflow', 'text-clipped', 'text-overlap', 'header-cover'])
});

/**
 * Pages a reading mode cannot measure yet, per mode, each with its reason;
 * the gate skips them (isPending) and test-site-accessibility-ratchet.cjs
 * checks the names. Remove a row once its reason is fixed.
 */
const PENDING_ROUTES = Object.freeze({});

/**
 * Whether a page is left out of a reading mode (PENDING_ROUTES).
 * @param {string} mode - A key of READING_MODES.
 * @param {string} route
 * @returns {boolean}
 */
function isPending(mode, route) {
	return Object.hasOwn(PENDING_ROUTES, mode) && PENDING_ROUTES[mode].includes(route);
}

/**
 * The reading conditions each page is measured in. « zoom » is a 200 % browser
 * zoom of the CI window (half the CSS pixels) with the 1.4.12 style sheet;
 * « text » is the site's own settings at their largest, 200 % text and wide
 * spacing, in the full window; « default » is an unchanged visit, where
 * justification and line length are measured; the phone modes (PHONE_MODES)
 * measure reflow; « zoom-4x » is the 400 % zoom (ZOOM_400_MODE).
 */
const READING_MODES = Object.freeze({
	default: Object.freeze({
		viewport: Object.freeze({ width: 1440, height: 900 }),
		deviceScaleFactor: 1,
		preferences: null,
		styleSheet: null,
		checks: Object.freeze(['justified-text', 'line-length', 'long-sentence'])
	}),
	zoom: Object.freeze({
		viewport: Object.freeze({ width: 720, height: 450 }),
		deviceScaleFactor: 2,
		preferences: null,
		styleSheet: TEXT_SPACING_CSS,
		checks: Object.freeze(['text-clipped', 'text-overlap', 'justified-text', 'header-cover'])
	}),
	text: Object.freeze({
		viewport: Object.freeze({ width: 1440, height: 900 }),
		deviceScaleFactor: 1,
		preferences: LARGEST_PREFERENCES,
		styleSheet: null,
		checks: Object.freeze(['text-clipped', 'text-overlap', 'justified-text', 'header-cover'])
	}),
	...PHONE_MODES,
	'zoom-4x': ZOOM_400_MODE
});

/**
 * Measure the reading problems of the document it runs in. Self-contained:
 * Playwright serializes it into the page.
 * @param {{checks: string[], maxLine: number, minMeasured: number, overlapShare: number,
 *   overlapWidth: number, clipTolerance: number, exclude: string[],
 *   reflowExempt: string[], reflowScrollers: boolean}} options
 * @returns {Object<string, string[]>} Per check, a short description of each offending element.
 */
function measureReading(options) {
	const describe = (element) => {
		const parts = [];
		for (
			let node = element;
			node && node !== document.body && parts.length < 3;
			node = node.parentElement
		) {
			let part = node.tagName.toLowerCase();
			if (node.id) part += '#' + node.id;
			else if (typeof node.className === 'string' && node.className.trim())
				part += '.' + node.className.trim().split(/\s+/).slice(0, 2).join('.');
			parts.unshift(part);
		}
		const text = (element.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 40);
		return parts.join(' > ') + ' « ' + text + ' »';
	};
	// What a closed panel holds has no box, but reading its style makes the browser work
	// it out each time: the Comparer keeps 100 000 such elements. They are walked past.
	const drawn = { elements: [], texts: [] };
	const walker = document.createTreeWalker(
		document.documentElement,
		NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT,
		(node) =>
			node.nodeType === Node.ELEMENT_NODE && getComputedStyle(node).display === 'none'
				? NodeFilter.FILTER_REJECT
				: NodeFilter.FILTER_ACCEPT
	);
	for (let node = walker.nextNode(); node; node = walker.nextNode())
		(node.nodeType === Node.TEXT_NODE ? drawn.texts : drawn.elements).push(node);
	/** Answers for an element from what its parent answered, each one asked once. */
	const inherited = (answer) => {
		const known = new Map();
		const ask = (element) => {
			if (!known.has(element)) known.set(element, answer(element, ask));
			return known.get(element);
		};
		return ask;
	};
	// A row the browser leaves out while it is out of view (content-visibility:
	// auto) keeps a placeholder's height: its text, measured there, ends past
	// its row and the box around it, which no reader ever sees, since the row is
	// laid out as it comes into view. Every such row is laid out for the measure.
	const leftOut = drawn.elements
		.filter((element) => getComputedStyle(element).contentVisibility === 'auto')
		.map((element) => ({ element, inline: element.style.contentVisibility }));
	for (const { element } of leftOut) element.style.contentVisibility = 'visible';
	const visible = (element) =>
		element.checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
		element.getClientRects().length > 0;
	// Elements read by screen readers only, clipped to one pixel on purpose
	// (.visually-hidden). A 0×0 box alone proves nothing: a `display: contents`
	// wrapper has one.
	const screenReaderOnly = inherited((node, ask) => {
		const box = node.getBoundingClientRect();
		if (box.width <= 2 && box.height <= 2) {
			const style = getComputedStyle(node);
			if (style.overflow !== 'visible' || style.clipPath !== 'none' || style.clip !== 'auto')
				return true;
		}
		return node.parentElement ? ask(node.parentElement) : false;
	});
	// Elements holding text of their own, outside SVG drawings.
	const textElements = [];
	const seen = new Set();
	for (const node of drawn.texts) {
		const parent = node.parentElement;
		if (!parent || seen.has(parent) || !node.data.trim()) continue;
		if (parent.closest('svg, script, style, noscript, template')) continue;
		seen.add(parent);
		if (options.exclude.some((selector) => parent.closest(selector))) continue;
		if (visible(parent) && !screenReaderOnly(parent)) textElements.push(parent);
	}
	const lineRects = (element) => {
		const rects = [];
		for (const child of element.childNodes) {
			if (child.nodeType !== Node.TEXT_NODE || !child.data.trim()) continue;
			const range = document.createRange();
			range.selectNodeContents(child);
			for (const rect of range.getClientRects())
				if (rect.width > 0 && rect.height > 0) rects.push(rect);
		}
		return rects;
	};
	// The ancestors that cut what overflows them, innermost first, each with
	// its padding box (what it keeps) and whether it scrolls (what it cuts can
	// still be scrolled to) or hides, per axis. The client sizes are in the
	// box's own CSS pixels and its rectangle in the window's: under a CSS
	// zoom (the shared theme's larger text zooms the body) they differ by the
	// zoom, so the sizes are scaled by the box's rectangle over its own size.
	const clippers = inherited((box, ask) => {
		if (!box || box === document.documentElement) return [];
		const outside = ask(box.parentElement);
		const style = getComputedStyle(box);
		if (style.overflowX === 'visible' && style.overflowY === 'visible') return outside;
		const outer = box.getBoundingClientRect();
		const scaleX = box.offsetWidth ? outer.width / box.offsetWidth : 1;
		const scaleY = box.offsetHeight ? outer.height / box.offsetHeight : 1;
		const left = outer.left + box.clientLeft * scaleX;
		const top = outer.top + box.clientTop * scaleY;
		const own = {
			left,
			top,
			right: left + box.clientWidth * scaleX,
			bottom: top + box.clientHeight * scaleY,
			x: style.overflowX,
			y: style.overflowY
		};
		return [own, ...outside];
	});
	const found = {};
	if (options.checks.includes('text-clipped')) {
		const clipped = [];
		const tolerance = options.clipTolerance;
		const sides = (rect) =>
			['left', 'top', 'right', 'bottom'].map((side) => Math.round(rect[side])).join(' ');
		for (const element of textElements) {
			const rects = lineRects(element);
			let hit = null;
			let cutter = null;
			// Up to the first box that scrolls: past it, the text is reached by scrolling.
			for (const box of clippers(element)) {
				const hidesX = /hidden|clip/.test(box.x);
				const hidesY = /hidden|clip/.test(box.y);
				cutter = box;
				hit = rects.find(
					(rect) =>
						(hidesX && (rect.left < box.left - tolerance || rect.right > box.right + tolerance)) ||
						(hidesY && (rect.top < box.top - tolerance || rect.bottom > box.bottom + tolerance))
				);
				if (hit || /auto|scroll/.test(box.x + box.y)) break;
			}
			// Where the line and the box stand: a clipping seen once on a runner is
			// not always reproduced elsewhere.
			if (hit) clipped.push(`${describe(element)}, line ${sides(hit)} in ${sides(cutter)}`);
		}
		found['text-clipped'] = clipped;
	}
	if (options.checks.includes('text-overlap')) {
		// A rotated line's client rect is its upright bounding box, far larger
		// than the line (the site's corner banner is turned 40°): such text is
		// left out rather than reported for overlapping its own box.
		const rotated = inherited((node, ask) => {
			const matrix = /^matrix\(([^)]+)\)$/.exec(getComputedStyle(node).transform);
			if (matrix) {
				const [, b, c] = matrix[1].split(',').map(Number);
				if (b !== 0 || c !== 0) return true;
			}
			return node.parentElement ? ask(node.parentElement) : false;
		});
		// Only the part of each line its scrolling or clipping ancestors show.
		const lines = [];
		for (const element of textElements) {
			if (rotated(element)) continue;
			const boxes = clippers(element);
			for (const line of lineRects(element)) {
				const rect = { left: line.left, top: line.top, right: line.right, bottom: line.bottom };
				for (const box of boxes) {
					if (box.x !== 'visible') {
						rect.left = Math.max(rect.left, box.left);
						rect.right = Math.min(rect.right, box.right);
					}
					if (box.y !== 'visible') {
						rect.top = Math.max(rect.top, box.top);
						rect.bottom = Math.min(rect.bottom, box.bottom);
					}
				}
				rect.height = rect.bottom - rect.top;
				// The full line height judges the share, not the part left visible.
				rect.lineHeight = line.height;
				if (rect.right - rect.left > 0 && rect.height > 0) lines.push({ element, rect });
			}
		}
		// A dialog or an overlay drawn on an opaque surface over the page hides
		// the page's text on purpose (an app window's error view, a modal
		// list): the two lines are not drawn over each other but one in place
		// of the other. Judged where both lines meet, by the boxes the browser
		// stacks there: the lower line is under an overlay when an opaque box
		// above it, outside its own ancestors, is or sits in a dialog, a sticky
		// bar, or a fixed or absolute box covering half the window. Lines out of the
		// window cannot be hit-tested: they stay counted, unless one is held by an
		// open dialog with an opaque ground, which lies over the page it opens on.
		const opaque = (element) => {
			const style = getComputedStyle(element);
			if (style.backgroundImage !== 'none') return true;
			const colour = style.backgroundColor;
			if (colour === 'transparent') return false;
			const slash = /\/\s*([\d.]+%?)\s*\)$/.exec(colour);
			const comma = /^rgba\([^,]+,[^,]+,[^,]+,\s*([\d.]+)\s*\)$/.exec(colour);
			const alpha = slash || comma;
			if (!alpha) return true;
			const value = alpha[1].endsWith('%') ? parseFloat(alpha[1]) / 100 : parseFloat(alpha[1]);
			return value >= 0.95;
		};
		const overlayOf = (element) => {
			const area = innerWidth * innerHeight;
			for (let node = element; node && node !== document.body; node = node.parentElement) {
				if (
					node.matches('dialog[open], [role="dialog"], [role="alertdialog"], [aria-modal="true"]')
				)
					return node;
				const style = getComputedStyle(node);
				// A sticky bar (a window's button row) covers what scrolls under it
				// on purpose: the reader scrolls the text out again.
				if (style.position === 'sticky') return node;
				if (style.position !== 'fixed' && style.position !== 'absolute') continue;
				const box = node.getBoundingClientRect();
				if (box.width * box.height >= area / 2) return node;
			}
			return null;
		};
		const openDialog = (element) => {
			const dialog = element.closest('dialog[open]');
			return dialog && opaque(dialog) ? dialog : null;
		};
		const underOverlay = (first, second) => {
			const a = first.rect;
			const b = second.rect;
			const x = (Math.max(a.left, b.left) + Math.min(a.right, b.right)) / 2;
			const y = (Math.max(a.top, b.top) + Math.min(a.bottom, b.bottom)) / 2;
			if (x < 0 || y < 0 || x >= innerWidth || y >= innerHeight)
				return openDialog(first.element) !== openDialog(second.element);
			const stack = document.elementsFromPoint(x, y);
			const depth = (element) =>
				stack.findIndex((node) => element.contains(node) || node === element);
			const [upper, lower] =
				depth(first.element) !== -1 &&
				(depth(second.element) === -1 || depth(first.element) < depth(second.element))
					? [first.element, second.element]
					: [second.element, first.element];
			// Both lines under a third opaque overlay holding neither (a
			// confirmation over a dialog over the page): neither is drawn there.
			const above = (element) => (depth(element) === -1 ? stack.length : depth(element));
			if (
				stack.slice(0, Math.min(above(first.element), above(second.element))).some((node) => {
					if (!opaque(node)) return false;
					const overlay = overlayOf(node);
					return (
						Boolean(overlay) &&
						!overlay.contains(first.element) &&
						!overlay.contains(second.element)
					);
				})
			)
				return true;
			const top = depth(upper);
			if (top !== -1) {
				const bottom = depth(lower) === -1 ? stack.length : depth(lower);
				for (const node of stack.slice(top, bottom)) {
					if (node.contains(lower) || !opaque(node)) continue;
					const overlay = overlayOf(node);
					if (overlay && !overlay.contains(lower)) return true;
				}
			}
			// A line's glyphs can pass its own element's box (a colour emoji
			// drawn taller than its line), so the point where two lines meet
			// can miss the element on top. The lower line is still hidden when
			// an opaque overlay holding the other line, and not this one, is
			// stacked above it there.
			const coveredBy = (above, below) => {
				const bottom = depth(below);
				if (bottom === -1) return false;
				return stack.slice(0, bottom).some((node) => {
					if (node.contains(below) || !opaque(node)) return false;
					const overlay = overlayOf(node);
					return Boolean(overlay) && overlay.contains(above) && !overlay.contains(below);
				});
			};
			return coveredBy(first.element, second.element) || coveredBy(second.element, first.element);
		};
		lines.sort((a, b) => a.rect.top - b.rect.top);
		// An inert box is painted where it is but no hit test reaches it: a
		// page made inert under a dialog, itself inert under a confirmation,
		// left both lines out of every stack, so the dialog's opaque surface
		// between them went unseen. The hit tests run with the inert
		// attributes lifted, then restored, so they see what is painted.
		const inert = Array.from(document.querySelectorAll('[inert]'));
		for (const element of inert) element.inert = false;
		// One entry per pair of elements, so a report names both sides.
		const overlapping = new Map();
		try {
			for (let i = 0; i < lines.length; i++) {
				const a = lines[i];
				for (let j = i + 1; j < lines.length && lines[j].rect.top < a.rect.bottom; j++) {
					const b = lines[j];
					if (a.element === b.element) continue;
					if (a.element.contains(b.element) || b.element.contains(a.element)) continue;
					const height = Math.min(a.rect.bottom, b.rect.bottom) - Math.max(a.rect.top, b.rect.top);
					const width = Math.min(a.rect.right, b.rect.right) - Math.max(a.rect.left, b.rect.left);
					const shorter = Math.min(a.rect.lineHeight, b.rect.lineHeight);
					if (
						height >= shorter * options.overlapShare &&
						width > options.overlapWidth &&
						!underOverlay(a, b)
					) {
						const pair = [describe(a.element), describe(b.element)].sort().join(' ↔ ');
						overlapping.set(pair, true);
					}
				}
			}
		} finally {
			for (const element of inert) element.inert = true;
		}
		found['text-overlap'] = Array.from(overlapping.keys()).sort();
	}
	// Justification is laid out by blocks: an inline element only inherits it. Running text
	// may be justified in a column that holds enough words, unless the reader refused it.
	if (options.checks.includes('justified-text')) {
		const root = document.documentElement;
		const enough = options.justifiedRem * parseFloat(getComputedStyle(root).fontSize);
		found['justified-text'] = textElements
			.filter((element) => {
				const style = getComputedStyle(element);
				if (!/justify/.test(style.textAlign) || /^(inline|contents)/.test(style.display))
					return false;
				// A text on one line has no gap to widen: a key, a button or a link inherits it unseen.
				const text = document.createRange();
				text.selectNodeContents(element);
				const bottoms = Array.from(text.getClientRects(), ({ bottom }) => bottom);
				if (Math.max(...bottoms) - Math.min(...bottoms) < parseFloat(style.fontSize)) return false;
				const running = element.matches('p, li, dd, blockquote');
				const { width } = element.getBoundingClientRect();
				return !running || root.hasAttribute('data-a11y-align') || width < enough;
			})
			.map(describe);
	}
	if (options.checks.includes('line-length')) {
		const long = [];
		for (const element of document.querySelectorAll(
			'main :is(p, li, dd, blockquote, figcaption)'
		)) {
			if (!visible(element) || screenReaderOnly(element)) continue;
			if ((element.textContent || '').trim().length < options.minMeasured) continue;
			// The words laid out in this block's own lines (not those of a nested list).
			const lines = new Map();
			const words = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
			for (let node = words.nextNode(); node; node = words.nextNode()) {
				const block = node.parentElement.closest('p, li, dd, blockquote, figcaption, ul, ol, div');
				// A hidden tooltip's words are not on the paragraph's lines.
				if (block !== element || !visible(node.parentElement)) continue;
				for (const { 0: word, index } of node.data.matchAll(/\S+/g)) {
					const range = document.createRange();
					range.setStart(node, index);
					range.setEnd(node, index + word.length);
					// A hyphenated word is on two lines: each counts the letters it holds.
					const step = range.getClientRects().length > 1 ? 1 : word.length;
					for (let at = 0; at < word.length; at += step) {
						range.setStart(node, index + at);
						range.setEnd(node, index + at + step);
						const rect = range.getBoundingClientRect();
						if (rect.width === 0) continue;
						const key = Math.round(rect.top + rect.height / 2);
						const near = (top) => Math.abs(top - key) < rect.height / 2;
						const line = Array.from(lines.keys()).find(near) ?? key;
						// A word's last letter brings the space after it.
						lines.set(line, (lines.get(line) || 0) + step + (at + step === word.length ? 1 : 0));
					}
				}
			}
			const longest = Math.max(0, ...Array.from(lines.values(), (count) => count - 1));
			if (longest > options.maxLine) long.push(describe(element) + ' ' + longest + ' characters');
		}
		found['line-length'] = long;
	}
	// Sentences of the running text, block by block (a nested list is its own
	// block), cut after a full stop, a question or exclamation mark or an
	// ellipsis followed by a capital, a digit or a quote.
	if (options.checks.includes('long-sentence')) {
		const long = [];
		for (const element of document.querySelectorAll(
			'main :is(p, li, dd, blockquote, figcaption)'
		)) {
			if (!visible(element) || screenReaderOnly(element)) continue;
			let text = '';
			const words = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
			for (let node = words.nextNode(); node; node = words.nextNode()) {
				const block = node.parentElement.closest('p, li, dd, blockquote, figcaption, ul, ol');
				if (block === element && visible(node.parentElement)) text += node.data;
			}
			for (const sentence of text
				.replace(/\s+/g, ' ')
				.split(/(?<=[.!?…])\s+(?=[«"“A-ZÀ-ÖØ-Þ0-9])/)) {
				const count = sentence.split(' ').filter((word) => /[\p{L}\p{N}]/u.test(word)).length;
				if (count > options.maxSentenceWords)
					long.push(describe(element) + ' ' + count + ' words « ' + sentence.slice(0, 60) + ' »');
			}
		}
		found['long-sentence'] = long;
	}
	// Reflow: the page scrolls sideways once its scroll width passes the
	// window's. Reported are the outermost boxes ending past the window's right
	// edge outside any box that clips or scrolls them sideways (a scrolling
	// table is reached by its own scroll bar), each with where it ends; the
	// scroll width alone when no box is found (a margin, a pseudo-element).
	// Two-dimensional content WCAG 1.4.10 lets scroll both ways (a drawing, a
	// chart, a data table) is matched by options.reflowExempt and not
	// reported, nor is the scroll width it alone causes.
	if (options.checks.includes('reflow')) {
		const root = document.documentElement;
		const limit = root.clientWidth + options.clipTolerance;
		const wide = [];
		const exempt = options.reflowExempt || [];
		let exempted = false;
		if (root.scrollWidth > limit) {
			const past = (element) => element.getBoundingClientRect().right > limit;
			const contained = (element) => {
				for (let node = element.parentElement; node && node !== root; node = node.parentElement)
					if (getComputedStyle(node).overflowX !== 'visible') return true;
				return false;
			};
			for (const element of document.body.querySelectorAll('*')) {
				if (!past(element) || !visible(element) || contained(element)) continue;
				const parent = element.parentElement;
				if (parent !== document.body && past(parent)) continue;
				if (exempt.some((selector) => element.closest(selector))) {
					exempted = true;
					continue;
				}
				const right = Math.round(element.getBoundingClientRect().right);
				wide.push(describe(element) + ' ends at ' + right + ' px of ' + root.clientWidth);
			}
			if (!wide.length && !exempted)
				wide.push('html scrolls ' + root.scrollWidth + ' px wide in ' + root.clientWidth);
		}
		// With options.reflowScrollers, a box of the page that scrolls sideways
		// is no way out either: what makes it scroll must be two-dimensional
		// content (options.reflowExempt), else the reader of its text scrolls
		// both ways as with the window. Reported are the outermost boxes ending
		// past the scroller's right edge.
		if (options.reflowScrollers)
			for (const scroller of drawn.elements) {
				if (!document.body.contains(scroller) || scroller === document.body) continue;
				if (!/auto|scroll/.test(getComputedStyle(scroller).overflowX) || !visible(scroller))
					continue;
				if (scroller.scrollWidth <= scroller.clientWidth + options.clipTolerance) continue;
				if (exempt.some((selector) => scroller.closest(selector))) continue;
				const edge = scroller.getBoundingClientRect().right + options.clipTolerance;
				const past = (element) => element.getBoundingClientRect().right > edge;
				for (const element of scroller.querySelectorAll('*')) {
					if (!past(element) || !visible(element)) continue;
					if (element.parentElement !== scroller && past(element.parentElement)) continue;
					if (exempt.some((selector) => element.closest(selector))) continue;
					const right = Math.round(element.getBoundingClientRect().right);
					wide.push(
						describe(element) +
							' scrolls sideways in ' +
							describe(scroller).split(' « ')[0] +
							', ends at ' +
							right +
							' px of ' +
							Math.round(edge)
					);
				}
			}
		found['reflow'] = wide;
	}
	for (const { element, inline } of leftOut) element.style.contentVisibility = inline;
	return found;
}

/**
 * The boxes the sticky site header covers (« header-cover »): each element
 * positioned sticky or fixed at a nonzero `top`, so meant to sit under the
 * header, whose box starts above the header's bottom edge while beside it.
 * A sticky box is measured where it starts to hold its place: the window is
 * scrolled to the top of its parent. Self-contained: Playwright serializes
 * it into the page.
 * @param {{headerSelector: string, clipTolerance: number}} options
 * @returns {Promise<string[]>} A description of each covered element, with the overlap in pixels.
 */
async function measureHeaderCover(options) {
	const header = document.querySelector(options.headerSelector);
	if (!header) throw new Error('No site header: ' + options.headerSelector);
	const frames = () =>
		new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
	const describe = (element) => {
		const parts = [];
		for (
			let node = element;
			node && node !== document.body && parts.length < 3;
			node = node.parentElement
		) {
			let part = node.tagName.toLowerCase();
			if (node.id) part += '#' + node.id;
			else if (typeof node.className === 'string' && node.className.trim())
				part += '.' + node.className.trim().split(/\s+/).slice(0, 2).join('.');
			parts.unshift(part);
		}
		return parts.join(' > ');
	};
	const placed = [];
	for (const element of document.body.querySelectorAll('*')) {
		if (header.contains(element) || element.contains(header)) continue;
		const style = getComputedStyle(element);
		if (style.position !== 'sticky' && style.position !== 'fixed') continue;
		if (!(parseFloat(style.top) > 0)) continue;
		if (!element.checkVisibility({ opacityProperty: true, visibilityProperty: true })) continue;
		placed.push(element);
	}
	const covered = [];
	for (const element of placed) {
		const sticky = getComputedStyle(element).position === 'sticky';
		if (sticky) {
			const parent = element.parentElement.getBoundingClientRect();
			window.scrollTo(0, window.scrollY + parent.top);
			await frames();
		}
		const box = element.getBoundingClientRect();
		const bar = header.getBoundingClientRect();
		if (box.width === 0 || box.height === 0) continue;
		// A sticky box at the end of its parent is pushed up by it: it scrolls
		// away with the content, as it should, instead of holding its place.
		const end = element.parentElement.getBoundingClientRect().bottom;
		if (sticky && box.bottom >= end - options.clipTolerance) continue;
		const beside = box.left < bar.right && box.right > bar.left;
		const under = bar.bottom - box.top;
		if (beside && box.top < bar.bottom - options.clipTolerance && box.bottom > bar.top)
			covered.push(describe(element) + ' ' + Math.round(under) + ' px under the header');
	}
	window.scrollTo(0, 0);
	await frames();
	return covered;
}

// The checks a Studio frame is not measured for: it has no site header, and
// its words are the 21 locales' catalogue strings, whose plain-language
// review is not this gate's (the site's pages are French and English only).
const FRAME_SKIPPED_CHECKS = Object.freeze(['header-cover', 'long-sentence']);

/**
 * Elements of a Studio frame a check leaves out, each with its reason; the
 * ratchet test checks the names. Remove a row once its reason is fixed.
 */
const PENDING_FRAME_ELEMENTS = Object.freeze([]);

/**
 * The selectors a frame leaves out of a check (PENDING_FRAME_ELEMENTS).
 * @param {string} frame - « page » or the framed file's path inside the site.
 * @param {string[]} checks
 * @returns {string[]}
 */
function pendingSelectors(frame, checks) {
	return PENDING_FRAME_ELEMENTS.filter(
		(row) => row.frame === frame && checks.includes(row.check)
	).map((row) => row.selector);
}

/**
 * The checks of a reading mode measured inside each Studio frame of a page.
 * @param {string} mode - A key of READING_MODES.
 * @returns {string[]}
 */
function frameChecks(mode) {
	const settings = READING_MODES[mode];
	if (!settings) throw new Error('Unknown reading mode: ' + mode);
	return settings.checks.filter((check) => !FRAME_SKIPPED_CHECKS.includes(check));
}

/**
 * The measuring options for one reading mode.
 * @param {string} mode - A key of READING_MODES.
 */
function optionsFor(mode) {
	const settings = READING_MODES[mode];
	if (!settings) throw new Error('Unknown reading mode: ' + mode);
	return {
		checks: [...settings.checks],
		maxLine: MAX_LINE_CHARACTERS,
		justifiedRem: MIN_JUSTIFIED_REM,
		minMeasured: MIN_MEASURED_CHARACTERS,
		maxSentenceWords: MAX_SENTENCE_WORDS,
		exclude: [],
		reflowExempt: [],
		reflowScrollers: false,
		overlapShare: OVERLAP_MIN_SHARE,
		overlapWidth: OVERLAP_MIN_WIDTH_PX,
		clipTolerance: CLIP_TOLERANCE_PX,
		headerSelector: SITE_HEADER_SELECTOR
	};
}

module.exports = {
	FRAME_SKIPPED_CHECKS,
	MAX_LINE_CHARACTERS,
	MAX_SENTENCE_WORDS,
	PENDING_FRAME_ELEMENTS,
	PENDING_ROUTES,
	READING_MODES,
	REFLOW_WIDTHS,
	SITE_HEADER_SELECTOR,
	TEXT_SPACING_CSS,
	frameChecks,
	isPending,
	pendingSelectors,
	measureHeaderCover,
	measureReading,
	optionsFor
};
