// tools/test/lib/htmlcs.cjs

/**
 * ==============================================================================
 * MODULE: HTML_CodeSniffer Scan
 * DESCRIPTION:
 * Runs HTML_CodeSniffer's WCAG2AAA standard in a page or frame the
 * accessibility gates already opened for axe-core, beside it. The maintainer
 * added it to the AAA audit on 2026-11-24 ({docs.memory}/maintainer-decisions.md,
 * « Agent decisions reviewed on 2026-11-24 »). Its bundle is read from the
 * pinned npm package on disk, never from the network. Only its errors are
 * gated, per code, in a ratchet of their own: its warnings and notices ask a
 * person to judge (reading level, abbreviations, sign language) and are
 * listed in the gates' reports, not counted.
 *
 * An error on an element the page does not render (checkVisibility() false:
 * inside a hidden screen, a closed dialog or a folded panel) is counted too,
 * under its code suffixed with UNRENDERED_SUFFIX (maintainer decision, TODO
 * « What HTML_CodeSniffer's ratchet counts »): HTML_CodeSniffer judges such
 * markup as if it were shown, so an empty heading a script fills when its
 * screen opens reads as a failure. The gates give each hidden screen a
 * fixture state that shows it, and settleUnrendered() drops an unrendered
 * error whose element another state of the same window and scheme rendered:
 * that state judges it, and its errors count there. A hidden element no
 * state ever renders stays counted, so a screen without a fixture state
 * fails the ratchet.
 *
 * HTML_CodeSniffer 2.5.1 parses only integer rgb() and hex colours. Chromium
 * computes color-mix() and the oklch() tokens as color(srgb …) or oklab(…),
 * which it read as NaN, so it reported a contrast « of NaN:1 » for nearly
 * every element of the pages, and a real failure hid among them. Its parser
 * is therefore given the browser's own conversion (resolveColours): a colour
 * the browser accepts is painted on a one-pixel canvas and read back as the
 * sRGB bytes the screen shows. A string the browser does not accept as a
 * colour keeps HTML_CodeSniffer's own parser. Text painted over a background
 * image or gradient is beyond it: it reads « NaN:1 » for some, and for a
 * translucent layer over the gradient it compares the text with the layer's
 * colour alone and passes it. Those texts (its NaN rows' elements and every
 * rendered text with an image or a gradient behind it) are measured on the
 * pixels instead (measureOnPixels), as the SVG labels below: one below its
 * threshold counts under its G17 or G18 code suffixed with PIXELS_SUFFIX,
 * one the shots cannot read (covered, or never shown) under
 * UNMEASURED_SUFFIX. Glyphs a background-clip: text gradient paints are read
 * in that gradient's colours; emoji, visually hidden text and the options of
 * a closed list are not held to a ratio. The measure follows the page as a
 * reader sees it: it scrolls instantly, waits for the fades a scroll starts,
 * holds endless animations still, shows a fixed layer by scrolling or by
 * focus, reads only the parts of a line nothing covers, ignores the pixels a
 * script changed between two shots, and shoots again when the page moved.
 * A contrast error on SVG text is not
 * taken from HTML_CodeSniffer at all: its glyphs are painted with their fill over
 * sibling shapes (a heatmap's keys), while HTML_CodeSniffer compares the CSS
 * colour with the parents' backgrounds. Every rendered SVG text is measured
 * on the pixels instead (scanSvgText): the page is shot with the labels and
 * with them hidden, and each label's colour is compared with every pixel
 * its glyphs cover (7:1, 4.5:1 for large text). A failing label is counted
 * under its G17 or G18 code suffixed with SVG_PIXELS_SUFFIX.
 *
 * The bundle is a UMD module: a page that defines an AMD loader or a global
 * « exports » would swallow it, so it is evaluated with both shadowed and
 * its exports copied onto window.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');

// The standard run: WCAG 2.x level AAA, which holds the A and AA checks too.
const HTMLCS_STANDARD = 'WCAG2AAA';
// Prefix of a counted row's rule, so an HTML_CodeSniffer code never reads as an axe rule.
const HTMLCS_RULE_PREFIX = 'htmlcs:';
// HTML_CodeSniffer's message types (HTMLCS.ERROR, WARNING and NOTICE).
const MESSAGE_TYPES = Object.freeze({ 1: 'error', 2: 'warning', 3: 'notice' });
// The suffix of a contrast error whose ratio neither HTML_CodeSniffer nor the
// pixel check (measureOnPixels) could read.
const UNMEASURED_SUFFIX = '.Unmeasured';
// The suffix of a contrast error HTML_CodeSniffer could not compute (a
// translucent layer over a gradient or an image), measured on the pixels
// (measureOnPixels) below its threshold.
const PIXELS_SUFFIX = '.Pixels';
// The contrast techniques (1.4.3 and 1.4.6, G17 and G18) whose message carries the ratio.
const CONTRAST_CODE = /\.1_4_[36]\.G1[78]\b/;
// The suffix of an error on an element the page does not render (inside a
// hidden screen, a closed dialog or a folded panel): counted, until a state
// of the same window renders the element (settleUnrendered).
const UNRENDERED_SUFFIX = '.Unrendered';
// The suffix of a contrast error on SVG text, measured on the pixels
// (scanSvgText) instead of by HTML_CodeSniffer's parents' backgrounds.
const SVG_PIXELS_SUFFIX = '.SvgPixels';
// WCAG 1.4.6 contrast thresholds: 7:1, and 4.5:1 for large text.
const AAA_RATIO = 7;
const AAA_LARGE_RATIO = 4.5;
// Large text (WCAG): at least 24 CSS px, or 18.66 CSS px (14 pt) bold.
const LARGE_TEXT_PX = 24;
const LARGE_BOLD_TEXT_PX = 18.66;
const BOLD_WEIGHT = 700;
// The HTML_CodeSniffer codes of the two thresholds (G17: 7:1, G18: large text).
const CODE_NORMAL = 'WCAG2AAA.Principle1.Guideline1_4.1_4_6.G17.Fail';
const CODE_LARGE = 'WCAG2AAA.Principle1.Guideline1_4.1_4_6.G18.Fail';
// A pixel is ink when a channel differs by this much between the shot with the glyphs and the shot without.
const INK_THRESHOLD = 24;
// The id of the style that hides the measured glyphs for the shot without them.
const INK_PROBE_STYLE_ID = 'ergopti-ink-probe';
// The attribute that marks the HTML elements whose glyphs that style hides.
const INK_PROBE_ATTRIBUTE = 'data-ergopti-ink-probe';
// The attribute that marks the element whose background-clip: text gradient
// paints a measured text, for the shot of that gradient over its whole box.
const INK_OWNER_ATTRIBUTE = 'data-ergopti-ink-owner';
// What probeInk needs to find the probe style and the marked elements.
const INK_PROBE = Object.freeze({
	id: INK_PROBE_STYLE_ID,
	attribute: INK_PROBE_ATTRIBUTE,
	ownerAttribute: INK_OWNER_ATTRIBUTE
});
// The width of the strips of a text line tested for what covers them.
const STRIP_PX = 4;
// How far a fixed or sticky layer's shadow may reach over text it does not
// cover: a strip that close to one is left to a later shot.
const OVERLAY_SHADOW_PX = 8;
// How long a scroll-triggered reveal may take to start (AOS throttles its
// scroll handler to 99 ms).
const REVEAL_DELAY_MS = 150;
// The longest wait for the animations a scroll starts (a section fading in).
// host-bound: an animation that never ends is measured as it is by then.
const SETTLE_TIMEOUT_MS = 3000;
// Where measureInk first scrolls the first target still to measure: its top
// this share of the viewport below the top, so the shot holds the most texts
// after it (centred, it held half as many).
const INK_LEAD = 0.1;
// How many of the targets still to measure, in the page's order, each shot
// looks for in view: the ones after them wait for a later shot. Locating all
// of them each time cost a second per shot on a page of thousands of texts.
const INK_WINDOW = 400;
// Batches shot again because the page moved under the shots, before the
// measure gives up.
const MAX_INK_MOVES = 20;
// Texts listed per failing code in a report row.
const INK_TARGETS = 8;
// Elements described per code in a report row; the count holds them all.
const TARGETS_PER_ROW = 5;
// The rows of checkPixelMeasure's page (about 12 screens, twice as many
// texts as INK_WINDOW), and its cells below 7:1: on the first screen, past
// the first window of texts, and on the last row.
const PIXEL_CHECK_ROWS = 400;
const PIXEL_CHECK_FAINT = Object.freeze(['cell-3-1', 'cell-217-0', 'cell-399-1']);
// Its cell in white over a backdrop that turns light three quarters along: only the
// end of its line fails, so a measure that skips pixels of a box passes it.
const PIXEL_CHECK_SPLIT = 'cell-301-0';

/**
 * The element a path from elementPath names now: document.querySelector(path),
 * answered from the element found for it before while that element still
 * matches it and is its only match (the path's top is the document's root,
 * or an id no other element bears). Resolving thousands of nth-child paths
 * through querySelector cost a quarter of a second per shot on a page of
 * long tables; matches() reads only the element's own ancestors. Runs in the
 * page.
 * @param {string} path
 * @returns {?Element}
 */
function findPath(path) {
	const found = window.ErgoptiHtmlcs.found || (window.ErgoptiHtmlcs.found = new Map());
	const known = found.get(path);
	const only = (element) => {
		// Every step but the top is one :nth-child( (CSS.escape escapes the
		// colon and the parenthesis of an id).
		const steps = path.split(':nth-child(').length - 1;
		let top = element;
		for (let step = path.startsWith('#') ? steps : steps - 1; step > 0 && top; step -= 1)
			top = top.parentElement;
		return path.startsWith('#')
			? Boolean(top) && document.querySelectorAll('#' + CSS.escape(top.id)).length === 1
			: top === document.documentElement;
	};
	if (known && known.isConnected && known.matches(path) && only(known)) return known;
	const element = document.querySelector(path);
	if (element) found.set(path, element);
	else found.delete(path);
	return element;
}

/**
 * The bundle, wrapped to install HTMLCS and its standards on window whatever
 * module loader the page defines.
 * @returns {string} A script for page.evaluate or frame.evaluate.
 */
function htmlcsSource() {
	const bundle = fs.readFileSync(require.resolve('html_codesniffer/build/HTMLCS.js'), 'utf8');
	return (
		'(function (define, exports, module) {\n' +
		bundle +
		'\n}).call(window, undefined, undefined, undefined);\n(' +
		resolveColours.toString() +
		')();\nwindow.ErgoptiHtmlcs = { elementPath: ' +
		elementPath.toString() +
		', isRendered: ' +
		isRendered.toString() +
		', inkOf: ' +
		inkOf.toString() +
		', colourReader: ' +
		colourReader.toString() +
		', visuallyHidden: ' +
		visuallyHidden.toString() +
		', sharpShadow: ' +
		sharpShadow.toString() +
		', findPath: ' +
		findPath.toString() +
		' };'
	);
}

/**
 * Hands HTML_CodeSniffer the colours the screen shows. Runs in the page once
 * the bundle is installed, so it uses nothing from this module's scope.
 * 1. Its parser receives every colour the browser accepts, converted by the
 *    browser itself: painted on a one-pixel canvas and read back as sRGB bytes.
 * 2. Its style reader receives, for a translucent background or text colour,
 *    that colour composited over the backgrounds behind it (the page's canvas
 *    colour at the root), as axe-core does: HTML_CodeSniffer 2.5.1 gives up on
 *    any alpha below 1 and reports « NaN:1 », which hid every measured ratio
 *    of the washes the themes draw. A fully transparent background still reads
 *    rgba(0, 0, 0, 0), so its own walk up to the parents' backgrounds and
 *    background images is unchanged. A translucent layer over a background
 *    image or gradient is left as it is: no single colour stands for what
 *    shows through, so it stays unmeasured.
 * @returns {void}
 */
function resolveColours() {
	const util = window.HTMLCS.util;
	const parse = util.colourStrToRGB;
	const readStyle = util.style;
	// The forms HTML_CodeSniffer's own parser reads: integer rgb()/rgba() and hex.
	const native = /^(rgba?\(\s*\d+,\s*\d+,\s*\d+[^)]*\)|#[0-9a-f]{3,8})$/i;
	const canvas = document.createElement('canvas');
	canvas.width = 1;
	canvas.height = 1;
	const context = canvas.getContext('2d', { willReadFrequently: true });
	const toBytes = (text) => {
		context.clearRect(0, 0, 1, 1);
		context.fillStyle = text;
		context.fillRect(0, 0, 1, 1);
		const [red, green, blue, alpha] = context.getImageData(0, 0, 1, 1).data;
		return { red, green, blue, alpha: alpha / 255 };
	};
	util.colourStrToRGB = function (colour) {
		const text = String(colour).trim();
		if (native.test(text) || !CSS.supports('color', text)) return parse(colour);
		const bytes = toBytes(text);
		return {
			red: bytes.red / 255,
			green: bytes.green / 255,
			blue: bytes.blue / 255,
			alpha: bytes.alpha
		};
	};
	let pageCanvas = null;
	// The colour the page is painted on below every background: the
	// browser's Canvas colour in the page's colour scheme.
	const canvasColour = () => {
		if (pageCanvas) return pageCanvas;
		const probe = document.createElement('div');
		probe.style.backgroundColor = 'Canvas';
		document.documentElement.appendChild(probe);
		pageCanvas = toBytes(getComputedStyle(probe).backgroundColor);
		probe.remove();
		return pageCanvas;
	};
	const over = (top, below) => ({
		red: Math.round(top.alpha * top.red + (1 - top.alpha) * below.red),
		green: Math.round(top.alpha * top.green + (1 - top.alpha) * below.green),
		blue: Math.round(top.alpha * top.blue + (1 - top.alpha) * below.blue),
		alpha: 1
	});
	// What is painted behind an element: null when an image or a gradient
	// shows through, which no single colour stands for.
	const behind = (element) => {
		const parent = element.parentElement;
		return parent ? backdrop(parent) : canvasColour();
	};
	// The opaque colour an element's own background paints, with what is behind it.
	const backdrop = (element) => {
		const style = getComputedStyle(element);
		const own = toBytes(style.backgroundColor);
		if (own.alpha === 1) return own;
		if (style.backgroundImage !== 'none') return null;
		const below = behind(element);
		return below && over(own, below);
	};
	const serialise = (bytes) => 'rgb(' + bytes.red + ', ' + bytes.green + ', ' + bytes.blue + ')';
	util.style = function (element, pseudo) {
		const style = readStyle.call(util, element, pseudo);
		if (!style || pseudo || element.nodeType !== 1) return style;
		const background = toBytes(style.backgroundColor);
		const text = toBytes(style.color);
		if (background.alpha === 1 && text.alpha === 1) return style;
		const below = behind(element);
		// An image or a gradient shows through: left to HTML_CodeSniffer, which
		// cannot measure it either and reports it unmeasured.
		if (!below || (background.alpha > 0 && style.backgroundImage !== 'none')) return style;
		const paint = background.alpha === 0 ? null : over(background, below);
		const overrides = {
			backgroundColor: paint ? serialise(paint) : 'rgba(0, 0, 0, 0)',
			color: text.alpha === 1 ? style.color : serialise(over(text, paint || below))
		};
		return new Proxy(style, {
			get(target, property) {
				if (Object.prototype.hasOwnProperty.call(overrides, property)) return overrides[property];
				const value = target[property];
				return typeof value === 'function' ? value.bind(target) : value;
			}
		});
	};
}

/**
 * A stable selector of an element: its id when it has a unique one, else its
 * position under its parent, up to the nearest such id. It runs in the page,
 * so it uses nothing from this module's scope; the bundle's installer shares
 * it with runHtmlcs and the SVG label collector.
 * @param {Element} element
 * @returns {string}
 */
function elementPath(element) {
	const parts = [];
	for (let node = element; node && node.nodeType === 1; node = node.parentElement) {
		if (node.id && document.getElementById(node.id) === node) {
			parts.unshift('#' + CSS.escape(node.id));
			break;
		}
		let index = 1;
		for (
			let sibling = node.previousElementSibling;
			sibling;
			sibling = sibling.previousElementSibling
		)
			index += 1;
		parts.unshift(node.tagName.toLowerCase() + ':nth-child(' + index + ')');
	}
	return parts.join('>');
}

/**
 * Whether the page renders an element. An option or a group of options is
 * rendered as long as its select is (checkVisibility() is false for the
 * options of a closed list, which are no hidden content). It runs in the
 * page; the bundle's installer shares it with runHtmlcs and the collectors.
 * @param {Element} element
 * @returns {boolean}
 */
function isRendered(element) {
	const owner = element.matches('option, optgroup') ? element.closest('select') : element;
	return Boolean(owner) && owner.checkVisibility();
}

/**
 * Runs the standard on the document and groups the messages by type, code and
 * whether the element is rendered. Runs in the page, so it uses nothing from
 * this module's scope except what the bundle's installer put on window.
 * Contrast errors on SVG text are left out: scanSvgText measures them.
 * @param {{standard: string, types: Object<number, string>, perRow: number, contrastCode: string, unmeasured: string, unrendered: string}} options
 * @returns {Promise<{rows: Array<{type: string, code: string, help: string, nodes: number, targets: string[], elements: Array<{path: string, target: string}>, measure: string[]}>, rendered: string[]}>}
 *   elements: the unrendered rows' elements, every one, for settleUnrendered;
 *   measure: the rendered elements of an unmeasured contrast row, every one,
 *   for measureOnPixels; rendered: the selectors of the elements the page
 *   renders now.
 */
function runHtmlcs({ standard, types, perRow, contrastCode, unmeasured, unrendered }) {
	const contrast = new RegExp(contrastCode);
	const { elementPath: pathOf, isRendered } = window.ErgoptiHtmlcs;
	const describe = (element) => {
		if (!element || element.nodeType !== 1) return '(document)';
		const id = element.id ? '#' + element.id : '';
		const classes = [...element.classList]
			.slice(0, 2)
			.map((name) => '.' + name)
			.join('');
		return element.tagName.toLowerCase() + id + classes;
	};
	return new Promise((resolve, reject) => {
		window.HTMLCS.process(
			standard,
			document,
			() => {
				const rows = new Map();
				for (const message of window.HTMLCS.getMessages()) {
					const type = types[message.type];
					if (!type) return reject(new Error('Unknown HTML_CodeSniffer type ' + message.type));
					const element = message.element;
					const isContrast = contrast.test(message.code);
					if (isContrast && element instanceof SVGElement) continue;
					const shown = !element || element.nodeType !== 1 || isRendered(element);
					const hidden = type === 'error' && !shown;
					let code =
						isContrast && message.msg.includes('NaN:1') ? message.code + unmeasured : message.code;
					if (hidden) code += unrendered;
					const key = type + ' ' + code;
					if (!rows.has(key))
						rows.set(key, {
							type,
							code,
							help: message.msg,
							nodes: 0,
							targets: [],
							elements: [],
							measure: []
						});
					const row = rows.get(key);
					row.nodes += 1;
					if (row.targets.length < perRow) row.targets.push(describe(element));
					if (hidden) row.elements.push({ path: pathOf(element), target: describe(element) });
					else if (code.endsWith(unmeasured)) row.measure.push(pathOf(element));
				}
				const rendered = [];
				for (const element of document.body.querySelectorAll('*'))
					if (isRendered(element)) rendered.push(pathOf(element));
				resolve({ rows: [...rows.values()], rendered });
			},
			() => reject(new Error('HTML_CodeSniffer could not load ' + standard))
		);
	});
}

/**
 * The colour, opacity and size of a text target, as the pixel check reads
 * them. Runs in the page (inside collectSvgText and collectHtmlText).
 * @param {Element} element
 * @param {function(string): {red: number, green: number, blue: number, alpha: number}} toBytes
 * @param {number} boldWeight - The font weight from which a text is bold.
 * @param {string} paint - The computed property that paints its glyphs.
 * @returns {{red: number, green: number, blue: number, alpha: number, px: number, bold: boolean}}
 */
function inkOf(element, toBytes, boldWeight, paint) {
	const style = getComputedStyle(element);
	const shadow =
		paint === 'color' && toBytes(style.webkitTextFillColor).alpha === 0
			? window.ErgoptiHtmlcs.sharpShadow(style)
			: null;
	const colour = toBytes(shadow || style[paint]);
	let alpha = colour.alpha * (paint === 'fill' ? Number.parseFloat(style.fillOpacity) || 0 : 1);
	for (let node = element; node && node.nodeType === 1; node = node.parentElement)
		alpha *= Number.parseFloat(getComputedStyle(node).opacity);
	const matrix = paint === 'fill' ? element.getScreenCTM() : null;
	const scale = matrix ? Math.hypot(matrix.a, matrix.b) : 1;
	return {
		red: colour.red,
		green: colour.green,
		blue: colour.blue,
		alpha,
		px: Number.parseFloat(style.fontSize) * scale,
		bold: Number.parseInt(style.fontWeight, 10) >= boldWeight
	};
}

/**
 * Whether an element's text is visually hidden: it or an ancestor is clipped
 * to nothing (the screen-reader-only pattern: clip rect(0 0 0 0), clip-path
 * inset(50%), or a 1 px box that hides its overflow). Runs in the page.
 * @param {Element} element
 * @returns {boolean}
 */
function visuallyHidden(element) {
	for (let node = element; node && node.nodeType === 1; node = node.parentElement) {
		const style = getComputedStyle(node);
		if (style.clipPath === 'inset(50%)' || style.clip === 'rect(0px, 0px, 0px, 0px)') return true;
		const box = node.getBoundingClientRect();
		if (box.width <= 1 && box.height <= 1 && style.overflow === 'hidden') return true;
	}
	return false;
}

/**
 * The colour of a text-shadow with no offset and no blur, which paints a
 * copy of the glyphs over themselves; null when there is none. Runs in the
 * page.
 * @param {CSSStyleDeclaration} style - The element's computed style.
 * @returns {?string}
 */
function sharpShadow(style) {
	if (!style.textShadow || style.textShadow === 'none') return null;
	for (const layer of style.textShadow.split(/,(?![^(]*\))/)) {
		const match = layer.trim().match(/^(rgba?\([^)]*\)) 0px 0px 0px$/);
		if (match) return match[1];
	}
	return null;
}

/**
 * A one-pixel canvas that reads any CSS colour back as the sRGB bytes the
 * screen shows. Runs in the page.
 * @returns {function(string): {red: number, green: number, blue: number, alpha: number}}
 */
function colourReader() {
	const canvas = document.createElement('canvas');
	canvas.width = 1;
	canvas.height = 1;
	const context = canvas.getContext('2d', { willReadFrequently: true });
	return (text) => {
		context.clearRect(0, 0, 1, 1);
		context.fillStyle = text;
		context.fillRect(0, 0, 1, 1);
		const [red, green, blue, alpha] = context.getImageData(0, 0, 1, 1).data;
		return { red, green, blue, alpha: alpha / 255 };
	};
}

/**
 * Lists the SVG labels the page renders, with what the pixel check needs.
 * Runs in the page; it reads the helpers the bundle's installer put on
 * window.ErgoptiHtmlcs.
 * @param {number} boldWeight - The font weight from which a label is bold.
 * @returns {Array<{path: string, text: string, red: number, green: number, blue: number, alpha: number, px: number, bold: boolean}>}
 */
function collectSvgText(boldWeight) {
	const { elementPath: pathOf, inkOf: readInk, colourReader: reader } = window.ErgoptiHtmlcs;
	const toBytes = reader();
	const labels = [];
	for (const element of document.querySelectorAll('svg text')) {
		const text = (element.textContent || '').replace(/\s+/g, ' ').trim();
		// A label under an inert subtree (the page behind a modal dialog) is an inactive component, which WCAG 1.4.6 does not hold to a ratio.
		if (
			!text ||
			element.closest('[inert]') ||
			!element.checkVisibility({ checkVisibilityCSS: true })
		)
			continue;
		if (getComputedStyle(element).fill === 'none') continue;
		const bounds = element.getBoundingClientRect();
		if (bounds.width <= 0 || bounds.height <= 0) continue;
		const ink = readInk(element, toBytes, boldWeight, 'fill');
		if (ink.alpha <= 0) continue;
		labels.push({ path: pathOf(element), text, ...ink });
	}
	return labels;
}

/**
 * Describes the HTML elements whose contrast HTML_CodeSniffer could not
 * compute (a translucent layer over a gradient or an image), for the pixel
 * check, and marks them with the probe attribute that hides their text in
 * the shot without it. Runs in the page.
 * @param {{paths: string[], boldWeight: number, attribute: string, ownerAttribute: string}} options -
 *   attribute marks each element with its kind; ownerAttribute marks the
 *   element whose background-clip: text gradient paints a clip target.
 * @returns {Array<{path: string, text: string, kind: string, red: number, green: number, blue: number, alpha: number, px: number, bold: boolean}|null>}
 *   In the paths' order. kind: « color », glyphs painted with the colour;
 *   « clip », painted by a background-clip: text gradient. null for an
 *   element that is gone or paints its glyphs some other way (a text fill
 *   colour of its own), which this check cannot read: it stays unmeasured.
 */
function collectHtmlText({ paths, boldWeight, attribute, ownerAttribute }) {
	const { inkOf: readInk, colourReader: reader } = window.ErgoptiHtmlcs;
	const toBytes = reader();
	return paths.map((path) => {
		const element = document.querySelector(path);
		if (!element) return null;
		const style = getComputedStyle(element);
		const fill = toBytes(style.webkitTextFillColor);
		const colour = toBytes(style.color);
		// A gradient clipped to the glyphs (background-clip: text) paints them,
		// on the element or on an ancestor whose text it is: its glyphs are
		// read from a shot with that gradient over its whole box.
		// Every such gradient around the glyphs: the nearest paints them, the
		// others are clipped to the same glyphs under them, not behind them.
		const owners = [];
		for (let node = element; node && node.nodeType === 1; node = node.parentElement) {
			const clip = getComputedStyle(node);
			if (clip.backgroundClip === 'text' || clip.webkitBackgroundClip === 'text') owners.push(node);
		}
		const owner = owners[0] || null;
		// A select shows its value, the text of its chosen option.
		const text = (
			element.matches('select')
				? [...element.selectedOptions].map((option) => option.textContent)
				: [...element.childNodes]
						.filter((node) => node.nodeType === 3)
						.map((node) => node.nodeValue)
		)
			.join(' ')
			.replace(/\s+/g, ' ')
			.trim();
		// A closed list draws only its value, with the select's own colour: its
		// options are not on the page (the open list is the system's).
		if (element.matches('option, optgroup')) return { path, text, kind: 'hidden' };
		// Text clipped to nothing (a visually hidden heading) is not shown.
		if (window.ErgoptiHtmlcs.visuallyHidden(element)) return { path, text, kind: 'hidden' };
		// Emoji are pictures drawn in their own colours, not text in a colour.
		if (/^[\p{Extended_Pictographic}\p{Emoji_Component}\u200d\ufe0f\s]+$/u.test(text))
			return { path, text, kind: 'picture' };
		const sameFill = ['red', 'green', 'blue', 'alpha'].every((key) => fill[key] === colour[key]);
		// A transparent fill under a sharp text-shadow (no offset, no blur): the
		// shadow is what paints the glyphs, in its colour; a glow around it is not.
		const shadow = fill.alpha === 0 ? window.ErgoptiHtmlcs.sharpShadow(style) : null;
		// « cover »: glyphs in their own colour over a gradient clipped to them,
		// which lies under them, not behind them: hidden with them.
		const own = owner ? 'cover' : 'color';
		const kind = shadow ? own : owner && fill.alpha === 0 ? 'clip' : sameFill ? own : null;
		if (!kind) return null;
		element.setAttribute(attribute, kind);
		for (const node of owners) node.setAttribute(ownerAttribute, '');
		return { path, text, kind, ...readInk(element, toBytes, boldWeight, 'color') };
	});
}

/**
 * Scrolls a target into the frame's viewport and waits for what
 * that starts to end: a page that reveals its sections on scroll fades them
 * in, and their glyphs must be shot, and their colour read, once shown.
 * Runs in the page.
 * @param {{path: string, timeout: number, revealMs: number, lead: ?number}} options - The
 *   target, the longest wait for the animations (an endless one is not
 *   waited for but held at its start), how long a scroll-triggered
 *   reveal may take to start, and the share of the viewport above the
 *   target's top (null: the target is centred).
 * @returns {Promise<boolean>} Whether a control was focused to show the
 *   target (the page then shows a layer it does not show otherwise).
 */
async function settleInk({ path, timeout, revealMs, lead }) {
	// A control focused to show the previous target is let go first.
	window.ErgoptiHtmlcs.focused?.blur();
	window.ErgoptiHtmlcs.focused = null;
	// Instant: a page that scrolls smoothly would still be moving at the shots.
	// With a lead, the target's top stops that share of the viewport below the
	// top (a scroll margin, held while it scrolls), past any scroll padding.
	const scrolled = document.querySelector(path);
	if (scrolled && lead !== null) {
		const margin = scrolled.style.getPropertyValue('scroll-margin-top');
		const priority = scrolled.style.getPropertyPriority('scroll-margin-top');
		scrolled.style.setProperty('scroll-margin-top', lead * window.innerHeight + 'px', 'important');
		scrolled.scrollIntoView({ behavior: 'instant', block: 'start', inline: 'center' });
		if (margin) scrolled.style.setProperty('scroll-margin-top', margin, priority);
		else scrolled.style.removeProperty('scroll-margin-top');
	} else scrolled?.scrollIntoView({ behavior: 'instant', block: 'center', inline: 'center' });
	const frame = () =>
		new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
	await frame();
	// A scroll-triggered reveal (AOS) starts its fade from a throttled handler.
	await new Promise((resolve) => setTimeout(resolve, revealMs));
	const target = document.querySelector(path);
	const shown = () => {
		let opacity = 1;
		for (let node = target; node && node.nodeType === 1; node = node.parentElement)
			opacity *= Number.parseFloat(getComputedStyle(node).opacity);
		return opacity > 0;
	};
	const pinned = () => {
		for (let node = target; node && node.nodeType === 1; node = node.parentElement)
			if (getComputedStyle(node).position === 'fixed') return true;
		return false;
	};
	// A fixed layer the page shows only at some scroll (a download bar past the
	// hero): the page is scrolled until it appears.
	if (target && pinned() && !shown()) {
		const room = document.documentElement.scrollHeight - window.innerHeight;
		for (const share of [0.25, 0.5, 0.75, 0.1, 0.9]) {
			window.scrollTo({ top: share * room, behavior: 'instant' });
			await frame();
			await new Promise((resolve) => setTimeout(resolve, revealMs));
			await Promise.all(
				document
					.getAnimations()
					.filter((animation) => animation.effect?.getComputedTiming().endTime !== Infinity)
					.map((animation) => animation.finished.catch(() => undefined))
			);
			if (shown()) break;
		}
		// One that only the keyboard's focus shows (:focus-visible) is focused.
		const control = shown() ? null : target.closest('a[href], button, [tabindex]');
		if (control) {
			control.focus({ focusVisible: true });
			window.ErgoptiHtmlcs.focused = control;
			await frame();
		}
	}
	const finite = document
		.getAnimations()
		.filter((animation) => animation.effect?.getComputedTiming().endTime !== Infinity)
		.map((animation) => animation.finished.catch(() => undefined));
	await Promise.race([Promise.all(finite), new Promise((resolve) => setTimeout(resolve, timeout))]);
	// An endless animation (a glow, a shimmer) is held at its start, so every
	// shot and every run sees the same frame; probeInk plays it again at the end.
	window.ErgoptiHtmlcs.held = window.ErgoptiHtmlcs.held || [];
	for (const animation of document.getAnimations())
		if (
			animation.effect?.getComputedTiming().endTime === Infinity &&
			animation.playState === 'running'
		) {
			animation.currentTime = 0;
			animation.pause();
			window.ErgoptiHtmlcs.held.push(animation);
		}
	await frame();
	// Whether a control was focused to show the target: then it is read alone,
	// the layer it shows lying over the rest of the page.
	return Boolean(window.ErgoptiHtmlcs.focused);
}

/**
 * Where the targets' glyphs stand now, in the frame's viewport, and the
 * colour they are painted in now. Runs in the page.
 * @param {{paths: string[], boldWeight: number, attribute: string, stripPx: number, shadowPx: number, quick: boolean}} options -
 *   The targets still to measure, the probe attribute that names a clip
 *   target (its glyphs take its gradient: only its opacity is read), and
 *   the width of the strips tested for what covers a line of text, and how
 *   far a fixed or sticky layer's shadow may reach. quick: the whole line
 *   boxes, covered parts included, for the bound measureInk proves first
 *   (the strips' hit tests stop at the first strip shown).
 * @returns {Array<{rects: Array<{left: number, top: number, width: number, height: number}>, hit: boolean, ink: object}|null>}
 *   rects: an SVG label's box, or the parts nothing covers of the line boxes
 *   (quick: the whole line boxes)
 *   of an element's own text (not its children's, measured on their own); hit: whether the target is
 *   the topmost thing at its first box's centre (false when an overflow
 *   clips it or another element, a sticky header, covers it); ink: its
 *   colour and opacity now (inkOf), after a fade the scroll started. null:
 *   gone, or a target after the first whose first box's centre lies outside
 *   the viewport (not hit, so not shot now).
 */
function locateInk({ paths, boldWeight, attribute, stripPx, shadowPx, quick }) {
	const { inkOf: readInk, colourReader: reader } = window.ErgoptiHtmlcs;
	const toBytes = reader();
	const boxes = (element) => {
		if (element instanceof SVGElement) return [element.getBoundingClientRect()];
		// A select draws its value inside its border and padding.
		if (element.matches('select')) {
			const box = element.getBoundingClientRect();
			const style = getComputedStyle(element);
			const side = (name) => Number.parseFloat(style[name]) || 0;
			const left = side('borderLeftWidth') + side('paddingLeft');
			const top = side('borderTopWidth') + side('paddingTop');
			return [
				{
					left: box.left + left,
					top: box.top + top,
					width: box.width - left - side('borderRightWidth') - side('paddingRight'),
					height: box.height - top - side('borderBottomWidth') - side('paddingBottom')
				}
			];
		}
		const rects = [];
		for (const node of element.childNodes) {
			if (node.nodeType !== 3 || !node.nodeValue.trim()) continue;
			const range = document.createRange();
			range.selectNodeContents(node);
			for (const rect of range.getClientRects())
				if (rect.width > 0 && rect.height > 0) rects.push(rect);
		}
		return rects.length ? rects : [element.getBoundingClientRect()];
	};
	// Only the target, its content or its own SVG count: an ancestor on top
	// means an overflow clips the target there (the page shows through).
	const owns = (element, x, y) => {
		const top = document.elementFromPoint(x, y);
		return (
			Boolean(top) &&
			(top === element || element.contains(top) || element.ownerSVGElement?.contains(top) === true)
		);
	};
	// Whether a fixed or sticky layer other than the target's own lies at a
	// point: its shadow may darken text it does not cover (a banner, a bar).
	// A point past the viewport's edge is read at that edge: elementFromPoint
	// answers null there, which let a text along the bottom of a shot pass
	// under the corner of a rotated fixed banner (the dev site's ribbon).
	const overlayAt = (element, x, y) => {
		const inX = Math.min(Math.max(x, 0), window.innerWidth - 1);
		const inY = Math.min(Math.max(y, 0), window.innerHeight - 1);
		for (let node = document.elementFromPoint(inX, inY); node; node = node.parentElement) {
			const position = getComputedStyle(node).position;
			if (position === 'fixed' || position === 'sticky') return !node.contains(element);
		}
		return false;
	};
	// The parts of a line of text nothing covers, in strips STRIP_PX wide: a
	// fixed banner or bar over part of the line hides those glyphs, which are
	// not compared with it.
	// first: stop at the first strip shown (whether any part is shown).
	const uncovered = (element, rect, first = false) => {
		const strips = [];
		for (let x = rect.left; x < rect.left + rect.width; x += stripPx) {
			const width = Math.min(stripPx, rect.left + rect.width - x);
			// Both edges and the middle, at three heights: a strip half covered is dropped.
			const shown =
				[0.25, 0.5, 0.75].every((at) =>
					[0.5, width / 2, width - 0.5].every((dx) =>
						owns(element, x + dx, rect.top + rect.height * at)
					)
				) &&
				[
					[x - shadowPx, rect.top - shadowPx],
					[x + width + shadowPx, rect.top - shadowPx],
					[x - shadowPx, rect.top + rect.height + shadowPx],
					[x + width + shadowPx, rect.top + rect.height + shadowPx]
				].every(([px, py]) => !overlayAt(element, px, py));
			const last = strips[strips.length - 1];
			if (!shown) continue;
			if (last && Math.abs(last.left + last.width - x) < 0.01) last.width += width;
			else strips.push({ left: x, top: rect.top, width, height: rect.height });
			if (first) break;
		}
		return strips;
	};
	return paths.map((path, index) => {
		const element = window.ErgoptiHtmlcs.findPath(path);
		if (!element) return null;
		// A later target whose first box's centre lies outside the viewport is
		// not hit there (elementFromPoint answers null), and measureInk only
		// shoots a later target that is hit: it waits for a later shot, without
		// the hit-testing below, whose style change per target lays the page
		// out again (quadratic on a page of thousands of texts).
		if (index > 0) {
			const first = boxes(element)[0];
			const x = first.left + first.width / 2;
			const y = first.top + first.height / 2;
			if (x < 0 || y < 0 || x > window.innerWidth || y > window.innerHeight) return null;
		}
		// Hit-testing reads the target even where the page lets the pointer through it.
		const pointer = element.style.getPropertyValue('pointer-events');
		const priority = element.style.getPropertyPriority('pointer-events');
		element.style.setProperty('pointer-events', 'auto', 'important');
		const rects = boxes(element).map((rect) => ({
			left: rect.left,
			top: rect.top,
			width: rect.width,
			height: rect.height
		}));
		const centre = rects[0];
		const hit = owns(element, centre.left + centre.width / 2, centre.top + centre.height / 2);
		// Quick: the whole line boxes, and whether any strip of them is shown.
		const whole = element instanceof SVGElement || quick;
		const shownRects = whole ? rects : rects.flatMap((rect) => uncovered(element, rect));
		const anyShown =
			element instanceof SVGElement ||
			(quick
				? hit && rects.some((rect) => uncovered(element, rect, true).length > 0)
				: shownRects.length > 0);
		if (pointer) element.style.setProperty('pointer-events', pointer, priority);
		else element.style.removeProperty('pointer-events');
		const ink = readInk(
			element,
			toBytes,
			boldWeight,
			element instanceof SVGElement ? 'fill' : 'color'
		);
		if (element.getAttribute(attribute) === 'clip') {
			ink.alpha = 1;
			for (let node = element; node && node.nodeType === 1; node = node.parentElement)
				ink.alpha *= Number.parseFloat(getComputedStyle(node).opacity);
		}
		// A fade or a move still running on it or around it: read once it ends.
		let moving = false;
		for (let node = element; node && node.nodeType === 1 && !moving; node = node.parentElement)
			moving = node
				.getAnimations()
				.some(
					(animation) =>
						animation.playState === 'running' &&
						animation.effect?.getComputedTiming().endTime !== Infinity
				);
		return {
			rects: shownRects.length ? shownRects : rects,
			hit: hit && anyShown,
			ink,
			moving
		};
	});
}

/**
 * Hides, or shows again, the glyphs of every SVG label and of every element
 * carrying the probe attribute, for the shot without them (hide), or paints
 * each background-clip: text gradient over its whole box, for the shot of
 * the colours its glyphs take (paint). Runs in the page and waits two frames
 * so the shot sees the change.
 * @param {{hide: boolean, paint: boolean, id: string, attribute: string, ownerAttribute: string, done: boolean, kinds: object}} options -
 *   done: the measure is over, the probe attributes are removed too; kinds:
 *   each kind's target paths.
 * @returns {Promise<void>}
 */
function probeInk({ hide, paint, id, attribute, ownerAttribute, done, kinds = {} }) {
	document.getElementById(id)?.remove();
	if (done) {
		for (const name of [attribute, ownerAttribute])
			for (const element of document.querySelectorAll('[' + name + ']'))
				element.removeAttribute(name);
		for (const animation of window.ErgoptiHtmlcs.held || []) animation.play();
		window.ErgoptiHtmlcs.focused?.blur();
		window.ErgoptiHtmlcs.focused = null;
		window.ErgoptiHtmlcs.held = [];
	}
	if (hide || paint) {
		const style = document.createElement('style');
		style.id = id;
		// Each kind's targets, by the probe attribute and by their path: a script
		// that rewrites a target's text (a typing demo) drops the attribute, not
		// the place. A path is listed only while it names an element that lost
		// the attribute: one still marked is matched by the attribute, one gone
		// by nothing. Thousands of paths in the style (a page of long tables)
		// cost a second of style recalculation per shot.
		const of = (kind) =>
			[
				'[' + attribute + '="' + kind + '"]',
				...(kinds[kind] || []).filter((path) => {
					const element = window.ErgoptiHtmlcs.findPath(path);
					return Boolean(element) && element.getAttribute(attribute) !== kind;
				})
			].join(', ');
		// The other glyphs go in both shots: only the target's own glyphs, or its
		// gradient, may differ from what lies behind it.
		// The glyphs go by their fill, not their colour: a border or a shadow in
		// currentColor stays, or it would read as ink beside them.
		// A stroke goes by its opacity: without a stroke, the box of an outlined SVG
		// text shrinks, and the page would read as moving under the shots.
		const others =
			'svg text, svg tspan { fill-opacity: 0 !important; stroke-opacity: 0 !important; transition: none !important; }' +
			'\n' +
			of('color') +
			' { -webkit-text-fill-color: transparent !important; text-shadow: none !important; transition: none !important; }' +
			'\n' +
			of('cover') +
			' { visibility: hidden !important; transition: none !important; }' +
			'\n';
		style.textContent = hide
			? others +
				of('clip') +
				' { visibility: hidden !important; transition: none !important; }' +
				'\n' +
				// A gradient clipped to text lies under the glyphs it is clipped to.
				'[' +
				ownerAttribute +
				'] { background-image: none !important; }'
			: others +
				'[' +
				ownerAttribute +
				'] { -webkit-background-clip: border-box !important; background-clip: border-box !important; transition: none !important; }';
		document.head.appendChild(style);
	}
	return new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
}

/**
 * Compares the shot with the glyphs and the shot without them, per target.
 * Runs in a blank page that decodes both PNGs on canvases. For each target
 * the ink pixels (the ones its glyphs changed) are read from the shot without
 * them, which is what lies behind them, and the target's colour, composited
 * with its opacity, is compared with each: the lowest ratio is the target's.
 * A target with no ink is read against every pixel of its boxes when it is
 * the topmost thing at its centre (a colour too close to its backdrop to
 * show), and skipped when something clips or covers it.
 *
 * Without the shots with the glyphs (with: null), it answers a bound: each
 * target's colour against every pixel of its boxes in the shot without
 * them. Each pixel's ratio depends on that shot alone, and the measure reads
 * a subset of those pixels (its ink, in uncovered parts of the boxes), so
 * the bound is never above the ratio the measure would find there.
 * @param {{with: ?string, again: ?string, without: string, paint: string|null, origin: ?{x: number, y: number}, scale: number, targets: object[], threshold: number}} options -
 *   origin: where the shots' top left corner lies in the viewport, when
 *   they hold only a part of it (CSS pixels; null: the whole viewport).
 *   Base64 PNGs (again: a second shot with the glyphs, after the others;
 *   paint: the shot of the clip gradients, when a target is one), the device pixels per CSS pixel, the targets with their boxes in
 *   the shot, and the channel difference that marks ink.
 * @returns {Promise<Array<{ratio: number, behind: number[]|null}|null>>} behind: the
 *   backdrop pixel of the lowest ratio; null: skipped (a bound: no pixel).
 */
async function compareInkShots({
	with: withInk,
	again,
	without,
	paint,
	origin = null,
	scale,
	targets,
	threshold
}) {
	const decode = async (base64) => {
		const image = new Image();
		image.src = 'data:image/png;base64,' + base64;
		await image.decode();
		const canvas = document.createElement('canvas');
		canvas.width = image.width;
		canvas.height = image.height;
		const context = canvas.getContext('2d', { willReadFrequently: true });
		context.drawImage(image, 0, 0);
		return context;
	};
	const bound = withInk === null;
	const hidden = await decode(without);
	const shown = bound ? null : await decode(withInk);
	const painted = paint ? await decode(paint) : null;
	const repeated = bound ? null : await decode(again);
	const luminance = (red, green, blue) => {
		const channel = (value) => {
			const unit = value / 255;
			return unit <= 0.03928 ? unit / 12.92 : ((unit + 0.055) / 1.055) ** 2.4;
		};
		return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue);
	};
	return targets.map((target) => {
		const lowest = {
			ink: { ratio: Infinity, behind: null },
			all: { ratio: Infinity, behind: null }
		};
		const mix = (own, behind) => Math.round(target.alpha * own + (1 - target.alpha) * behind);
		for (const rect of target.rects) {
			const left = Math.max(0, Math.floor(rect.left * scale) - (origin ? origin.x * scale : 0));
			const top = Math.max(0, Math.floor(rect.top * scale) - (origin ? origin.y * scale : 0));
			const width = Math.min(hidden.canvas.width - left, Math.ceil(rect.width * scale) + 1);
			const height = Math.min(hidden.canvas.height - top, Math.ceil(rect.height * scale) + 1);
			if (width <= 0 || height <= 0) continue;
			const b = hidden.getImageData(left, top, width, height).data;
			const a = bound ? b : shown.getImageData(left, top, width, height).data;
			const c = bound ? b : repeated.getImageData(left, top, width, height).data;
			// A clip target's glyph colour at each pixel: its gradient, painted alone.
			const g = target.kind === 'clip' ? painted.getImageData(left, top, width, height).data : null;
			for (let at = 0; at < a.length; at += 4) {
				// A pixel that changed between the two shots with the glyphs moves
				// on its own (a script typing, a caret): it is not read.
				if (
					Math.max(
						Math.abs(a[at] - c[at]),
						Math.abs(a[at + 1] - c[at + 1]),
						Math.abs(a[at + 2] - c[at + 2])
					) >= threshold
				)
					continue;
				// A clip target's glyphs are its gradient: a pixel its painted box
				// does not cover is an antialiased edge spilling past the box.
				if (
					g &&
					Math.max(
						Math.abs(g[at] - b[at]),
						Math.abs(g[at + 1] - b[at + 1]),
						Math.abs(g[at + 2] - b[at + 2])
					) < threshold
				)
					continue;
				const ink = Math.max(
					Math.abs(a[at] - b[at]),
					Math.abs(a[at + 1] - b[at + 1]),
					Math.abs(a[at + 2] - b[at + 2])
				);
				const text = g
					? luminance(g[at], g[at + 1], g[at + 2])
					: luminance(
							mix(target.red, b[at]),
							mix(target.green, b[at + 1]),
							mix(target.blue, b[at + 2])
						);
				const back = luminance(b[at], b[at + 1], b[at + 2]);
				const ratio = (Math.max(text, back) + 0.05) / (Math.min(text, back) + 0.05);
				for (const [name, counted] of [
					['ink', ink >= threshold],
					['all', true]
				])
					if (counted && ratio < lowest[name].ratio)
						lowest[name] = { ratio, behind: [b[at], b[at + 1], b[at + 2]] };
			}
		}
		if (bound) return lowest.all.ratio !== Infinity ? lowest.all : null;
		if (lowest.ink.ratio !== Infinity) return lowest.ink;
		// A target too close to its backdrop to leave ink is read against all of it.
		return target.hit && lowest.all.ratio !== Infinity ? lowest.all : null;
	});
}

/**
 * The box of a frame's viewport in the top page's viewport, so a rectangle
 * read inside the frame can be cut out of a shot of the whole page.
 * @param {object} frame - A Playwright page or frame.
 * @returns {Promise<{x: number, y: number, width: number, height: number}|null>}
 *   Null for the page itself.
 */
async function frameBox(frame) {
	if (typeof frame.page !== 'function' || frame === frame.page().mainFrame()) return null;
	const box = await (await frame.frameElement()).boundingBox();
	assert.ok(box, 'The frame is not rendered');
	return box;
}

/**
 * Where a target stands in the top page's viewport, the frame's place
 * included, as one string to compare.
 * @param {object} frame - A Playwright page or frame.
 * @param {string} path - The target's selector.
 * @returns {Promise<string>}
 */
async function inkAnchor(frame, path) {
	const box = await frameBox(frame);
	const rect = await frame.evaluate((selector) => {
		const bounds = document.querySelector(selector)?.getBoundingClientRect();
		return bounds ? [bounds.left, bounds.top, bounds.width, bounds.height] : null;
	}, path);
	return JSON.stringify([box && [box.x, box.y], rect]);
}

/**
 * Hides, or shows again, the text caret of every editable element of the
 * document, as Playwright's page.screenshot does before each shot (an inline
 * transparent caret-color, the element's own value restored after). Runs in
 * the page.
 * @param {boolean} hide - Hide the carets (true) or restore them (false).
 * @returns {void}
 */
function hideCarets(hide) {
	if (hide) {
		const kept = new Map();
		for (const element of document.querySelectorAll('input, textarea, [contenteditable]')) {
			kept.set(element, [
				element.style.getPropertyValue('caret-color'),
				element.style.getPropertyPriority('caret-color')
			]);
			element.style.setProperty('caret-color', 'transparent', 'important');
		}
		window.ErgoptiInkCarets = kept;
		return;
	}
	for (const [element, [value, priority]] of window.ErgoptiInkCarets || [])
		element.style.setProperty('caret-color', value, priority);
	window.ErgoptiInkCarets = null;
}

/**
 * Shoots a Chromium page's viewport as PNG bytes, as page.screenshot does
 * (carets hidden in every frame, the fonts loaded, the visual viewport
 * clipped), but through the DevTools protocol with optimizeForSpeed: a
 * faster, still lossless, PNG compression. Playwright offers no such option,
 * and the encoding was most of the time of a shot (measured: about 450 ms per
 * shot on a 1440 by 900 viewport, 180 ms with it).
 * @param {object} page - A Playwright page in Chromium.
 * @param {object} session - A DevTools protocol session on that page.
 * @returns {function(?{x: number, y: number, width: number, height: number}): Promise<string>}
 *   Shoots the viewport, or the part of it a clip names (CSS pixels, from
 *   its top left corner), and answers the PNG in base64.
 */
function inkShooter(page, session) {
	const size = page.viewportSize();
	assert.ok(size, 'The pixel measure needs a fixed viewport');
	return async (part = null) => {
		const frames = page.frames().filter((frame) => !frame.isDetached());
		await Promise.all(frames.map((frame) => frame.evaluate(hideCarets, true)));
		try {
			await page.mainFrame().evaluate(() => document.fonts.ready.then(() => undefined));
			const { visualViewport } = await session.send('Page.getLayoutMetrics');
			assert.ok(!part || visualViewport.scale === 1, 'A part of a zoomed viewport is not shot');
			const { data } = await session.send('Page.captureScreenshot', {
				format: 'png',
				optimizeForSpeed: true,
				captureBeyondViewport: false,
				clip: part
					? {
							x: visualViewport.pageX + part.x,
							y: visualViewport.pageY + part.y,
							width: part.width,
							height: part.height,
							scale: 1
						}
					: {
							x: visualViewport.pageX,
							y: visualViewport.pageY,
							width: Math.ceil(size.width / visualViewport.scale),
							height: Math.ceil(size.height / visualViewport.scale),
							scale: visualViewport.scale
						}
			});
			return data;
		} finally {
			await Promise.all(frames.map((frame) => frame.evaluate(hideCarets, false)));
		}
	};
}

/**
 * Whether a located target's glyphs fit the shot: the frame's own viewport
 * and the page's.
 * @param {{rects: Array<{left: number, top: number, width: number, height: number}>}} box - From locateInk.
 * @param {{x: number, y: number, width: number, height: number}} room - The frame's viewport in the page's.
 * @param {{width: number, height: number}} viewport - The page's viewport.
 * @returns {boolean}
 */
function fitsShot(box, room, viewport) {
	return box.rects.every(
		(rect) =>
			rect.left >= 0 &&
			rect.top >= 0 &&
			rect.left + rect.width <= room.width &&
			rect.top + rect.height <= room.height &&
			room.x + rect.left >= 0 &&
			room.y + rect.top >= 0 &&
			room.x + rect.left + rect.width <= viewport.width &&
			room.y + rect.top + rect.height <= viewport.height
	);
}

/**
 * The part of the page's viewport that holds every pixel compareInkShots
 * reads for these targets (each box widened to whole pixels, and one more),
 * in whole CSS pixels.
 * @param {Array<{rects: Array<{left: number, top: number, width: number, height: number}>}>} targets -
 *   Their boxes in the page's viewport.
 * @param {{width: number, height: number}} viewport - The page's viewport.
 * @returns {{x: number, y: number, width: number, height: number}}
 */
function clipOf(targets, viewport) {
	const rects = targets.flatMap((target) => target.rects);
	const x = Math.max(0, Math.floor(Math.min(...rects.map((rect) => rect.left))) - 1);
	const y = Math.max(0, Math.floor(Math.min(...rects.map((rect) => rect.top))) - 1);
	const right = Math.min(
		viewport.width,
		Math.ceil(Math.max(...rects.map((rect) => rect.left + rect.width))) + 2
	);
	const bottom = Math.min(
		viewport.height,
		Math.ceil(Math.max(...rects.map((rect) => rect.top + rect.height))) + 2
	);
	return { x, y, width: right - x, height: bottom - y };
}

/**
 * Measures text targets on their pixels (WCAG 1.4.6), a viewport at a time:
 * the first unmeasured target is scrolled near the top (INK_LEAD), or to the
 * centre when it is not shot whole and uncovered there. One shot with every
 * target's glyphs hidden first proves the targets in view whose colour holds
 * its threshold against every pixel of their boxes (a bound never above
 * their measure, compareInkShots): on a page of thousands of texts that pass,
 * most shots end there. Then, for the first target if it is not proved and
 * for the others in view, the page is shot as
 * it shows and with every target's glyphs hidden (probeInk), and each target
 * that fits the viewport uncovered is compared (compareInkShots). The first
 * target is measured even when covered or too large for the viewport, so the
 * walk always moves on: covered, it reads as skipped (null) unless its glyphs
 * left ink; too large, it throws, as the measure could not read it.
 * @param {object} frame - A Playwright page or frame.
 * @param {Array<{path: string}>} targets - From collectSvgText or collectHtmlText.
 * @returns {Promise<Map<string, {ratio: number, behind: number[]|null}|null>>}
 *   Per path; null: skipped.
 */
async function measureInk(frame, targets) {
	const results = new Map();
	if (!targets.length) return results;
	const page = typeof frame.page === 'function' ? frame.page() : frame;
	const viewport = await page.mainFrame().evaluate(() => ({
		width: document.documentElement.clientWidth,
		height: document.documentElement.clientHeight
	}));
	const frameElement = (await frameBox(frame)) ? await frame.frameElement() : null;
	// Every HTML target's path, by kind, for the probe style.
	const kinds = {};
	for (const target of targets)
		if (target.kind) (kinds[target.kind] = kinds[target.kind] || []).push(target.path);
	const session = await page.context().newCDPSession(page);
	const shoot = inkShooter(page, session);
	const decoding = await page.context().browser().newContext();
	const decoder = await decoding.newPage();
	// Where the listed targets stand now (locateInk), quick or exact, in the
	// page's viewport: hit only where the page shows the frame too.
	const place = async (list, quick) => {
		const located = await frame.evaluate(locateInk, {
			paths: list.map((target) => target.path),
			boldWeight: BOLD_WEIGHT,
			attribute: INK_PROBE_ATTRIBUTE,
			stripPx: STRIP_PX,
			shadowPx: OVERLAY_SHADOW_PX,
			quick
		});
		await page
			.mainFrame()
			.evaluate(
				() => new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)))
			);
		// Read again each time: scrolling inside a frame scrolls the page
		// that holds it too, which moves the frame in the shot.
		const offset = await frameBox(frame);
		const room = offset || { x: 0, y: 0, width: viewport.width, height: viewport.height };
		// Inside a frame, the page must show the frame at each target's
		// centre: an overflow of the page can clip the frame itself.
		const shown = frameElement
			? await page.mainFrame().evaluate(
					([element, points]) =>
						points.map(
							(point) => !point || document.elementFromPoint(point.x, point.y) === element
						),
					[
						frameElement,
						located.map((box) =>
							box
								? {
										x: room.x + box.rects[0].left + box.rects[0].width / 2,
										y: room.y + box.rects[0].top + box.rects[0].height / 2
									}
								: null
						)
					]
				)
			: located.map(() => true);
		located.forEach((box, index) => {
			if (box) box.hit = box.hit && shown[index];
		});
		return { located, room };
	};
	// A target as compareInkShots reads it: its colour now and its boxes in the shot.
	const shotTarget = (target, box, room) => ({
		...target,
		red: box.ink.red,
		green: box.ink.green,
		blue: box.ink.blue,
		alpha: box.ink.alpha,
		hit: box.hit,
		rects: box.rects.map((rect) => ({ ...rect, left: rect.left + room.x, top: rect.top + room.y }))
	});
	const scale = await page.mainFrame().evaluate(() => window.devicePixelRatio);
	try {
		let pending = targets;
		let moves = 0;
		// A page that moves under the shots is shot again, up to MAX_INK_MOVES
		// times in a row.
		const moved = (text) => {
			moves += 1;
			assert.ok(moves <= MAX_INK_MOVES, 'The page keeps moving under the shots: ' + text);
		};
		while (pending.length) {
			// The first target near the top of the viewport, so the shot holds
			// the most targets after it; centred when it is not shot whole and
			// uncovered there (a tall text, a layer over the top).
			let alone;
			let placed;
			for (const lead of [INK_LEAD, null]) {
				alone = await frame.evaluate(settleInk, {
					path: pending[0].path,
					timeout: SETTLE_TIMEOUT_MS,
					revealMs: REVEAL_DELAY_MS,
					lead
				});
				placed = await place(pending.slice(0, INK_WINDOW), true);
				const first = placed.located[0];
				if (
					lead === null ||
					(first &&
						!alone &&
						!first.moving &&
						first.ink.alpha > 0 &&
						first.hit &&
						fitsShot(first, placed.room, viewport))
				)
					break;
			}
			// First the bound: one shot without the glyphs proves every target in
			// view whose whole boxes, covered parts included, hold its threshold
			// (compareInkShots). Only the others are measured on their ink.
			const provable = [];
			pending.slice(0, INK_WINDOW).forEach((target, index) => {
				const box = placed.located[index];
				if (
					box &&
					box.hit &&
					box.ink.alpha > 0 &&
					!box.moving &&
					!(alone && index !== 0) &&
					target.kind !== 'clip' &&
					fitsShot(box, placed.room, viewport)
				)
					provable.push(shotTarget(target, box, placed.room));
			});
			if (provable.length) {
				const before = await inkAnchor(frame, provable[0].path);
				await frame.evaluate(probeInk, { ...INK_PROBE, kinds, hide: true });
				// Only the part of the viewport the boxes cover is shot.
				const origin = Number.isInteger(scale) ? clipOf(provable, viewport) : null;
				const without = await shoot(origin);
				await frame.evaluate(probeInk, INK_PROBE);
				if (before !== (await inkAnchor(frame, provable[0].path))) {
					moved(provable[0].text);
					continue;
				}
				const bounds = await decoder.evaluate(compareInkShots, {
					with: null,
					again: null,
					without,
					paint: null,
					origin,
					scale,
					targets: provable,
					threshold: INK_THRESHOLD
				});
				provable.forEach((target, index) => {
					if (bounds[index] && bounds[index].ratio >= neededRatio(target))
						results.set(target.path, bounds[index]);
				});
				moves = 0;
				// The first target proved: the walk moves on to the next.
				if (results.has(pending[0].path)) {
					pending = pending.filter((target) => !results.has(target.path));
					continue;
				}
				pending = pending.filter((target) => !results.has(target.path));
			}
			const { located, room } = await place(pending.slice(0, INK_WINDOW), false);
			const batch = [];
			pending.slice(0, INK_WINDOW).forEach((target, index) => {
				const box = located[index];
				const fits = box && fitsShot(box, room, viewport);
				// No opacity at all: a target the scroll settled for is not shown, one
				// still waiting for its own scroll may fade in then.
				if (box && box.ink.alpha <= 0) {
					if (index === 0) results.set(target.path, null);
				} else if (box && box.moving && index !== 0) {
					// Left for its own turn, when the scroll settles for it.
				} else if (alone && index !== 0) {
					// Left for a shot without the layer the focus showed.
				} else if (fits && (box.hit || index === 0)) batch.push(shotTarget(target, box, room));
				else if (!box && index === 0) results.set(target.path, null);
			});
			// Text that cannot fit the viewport even scrolled to (larger than it, or
			// held off-screen) cannot be shot whole: it is left unread, and counted.
			// An SVG label left unread would count nowhere: it fails here instead.
			if (
				!results.has(pending[0].path) &&
				!batch.some((target) => target.path === pending[0].path)
			) {
				assert.ok(pending[0].kind, 'SVG label does not fit the viewport: ' + pending[0].text);
				results.set(pending[0].path, null);
			}
			// Where the batch stands, read again after the shots: a page that
			// moved meanwhile (a smooth scroll still running, a late layout)
			// would compare glyphs with what lies elsewhere, so the batch is
			// shot again.
			if (!batch.length) {
				// The first target is gone: it was recorded as unread.
				pending = pending.filter((target) => !results.has(target.path));
				continue;
			}
			const anchor = batch[0].path;
			const before = await inkAnchor(frame, anchor);
			const withInk = await shoot();
			await frame.evaluate(probeInk, { ...INK_PROBE, kinds, hide: true });
			const without = await shoot();
			await frame.evaluate(probeInk, INK_PROBE);
			let paint = null;
			if (batch.some((target) => target.kind === 'clip')) {
				await frame.evaluate(probeInk, { ...INK_PROBE, kinds, paint: true });
				paint = await shoot();
				await frame.evaluate(probeInk, INK_PROBE);
			}
			// Shot again with the glyphs: a pixel a script changed meanwhile (a
			// typing demo) is not read.
			const again = await shoot();
			if (before !== (await inkAnchor(frame, anchor))) {
				moved(batch[0].text);
				continue;
			}
			const measured = await decoder.evaluate(compareInkShots, {
				with: withInk,
				again,
				without,
				paint,
				scale,
				targets: batch,
				threshold: INK_THRESHOLD
			});
			batch.forEach((target, index) => results.set(target.path, measured[index]));
			pending = pending.filter((target) => !results.has(target.path));
			// Counted per batch: a page that moves once in a while is shot again.
			moves = 0;
		}
	} finally {
		await frame.evaluate(probeInk, { ...INK_PROBE, done: true });
		await decoding.close();
		await session.detach();
	}
	return results;
}

/**
 * The ratio a text needs (WCAG 1.4.6): 7:1, or 4.5:1 for large text.
 * @param {{px: number, bold: boolean}} target
 * @returns {number}
 */
function neededRatio(target) {
	const large = target.px >= LARGE_TEXT_PX || (target.bold && target.px >= LARGE_BOLD_TEXT_PX);
	return large ? AAA_LARGE_RATIO : AAA_RATIO;
}

/**
 * Counts the measured targets below their threshold, one row per code: 7:1
 * (G17), or 4.5:1 for large text (G18), suffixed with the measure's suffix.
 * @param {object[]} targets - With their colour, size and weight.
 * @param {Map<string, object|null>} results - From measureInk.
 * @param {string} suffix - SVG_PIXELS_SUFFIX or PIXELS_SUFFIX.
 * @param {string} what - The kind of text, for the row's help.
 * @returns {Array<{rule: string, impact: string, help: string, nodes: number, targets: string[], elements: object[]}>}
 */
function failingRows(targets, results, suffix, what) {
	const failing = new Map();
	for (const target of targets) {
		const measured = results.get(target.path);
		if (!measured) continue;
		const needed = neededRatio(target);
		if (measured.ratio >= needed) continue;
		const code = (needed === AAA_LARGE_RATIO ? CODE_LARGE : CODE_NORMAL) + suffix;
		if (!failing.has(code))
			failing.set(code, {
				rule: HTMLCS_RULE_PREFIX + code,
				impact: 'error',
				help:
					what +
					' needs a contrast ratio of ' +
					needed +
					':1 against what it is painted over, measured on the pixels',
				nodes: 0,
				targets: [],
				elements: []
			});
		const row = failing.get(code);
		row.nodes += 1;
		row.elements.push({ path: target.path, ratio: measured.ratio });
		if (row.targets.length < INK_TARGETS)
			row.targets.push(
				'«' +
					target.text +
					'» ' +
					measured.ratio.toFixed(2) +
					':1 (needs ' +
					needed +
					':1) ' +
					(target.kind === 'clip'
						? 'gradient'
						: 'rgb(' + [target.red, target.green, target.blue].join(',') + ')') +
					' on ' +
					(measured.behind ? 'rgb(' + measured.behind.join(',') + ')' : 'no ink')
			);
	}
	return [...failing.values()];
}

/**
 * Measures every rendered SVG label on its pixels (WCAG 1.4.6).
 * @param {object} frame - A Playwright page or frame.
 * @returns {Promise<Array<{rule: string, impact: string, help: string, nodes: number, targets: string[]}>>}
 *   Counted rows, one per threshold code that has a failing label.
 */
async function scanSvgText(frame) {
	const labels = await frame.evaluate(collectSvgText, BOLD_WEIGHT);
	const results = await measureInk(frame, labels);
	return failingRows(labels, results, SVG_PIXELS_SUFFIX, 'SVG text');
}

/**
 * The rendered elements whose own text is painted over a background image or
 * gradient, which HTML_CodeSniffer cannot measure: walking up from the
 * element, a background image is met before an opaque background colour.
 * HTML_CodeSniffer reads « NaN:1 » for some of them and, for a translucent
 * layer over the gradient, compares the text with the layer's colour alone
 * and passes it. Runs in the page.
 * @returns {string[]} Their selectors.
 */
function collectOverImages() {
	const { elementPath: pathOf, colourReader: reader } = window.ErgoptiHtmlcs;
	const toBytes = reader();
	const skipped = 'script, style, noscript, template, title, option, optgroup, svg, svg *';
	const overImage = (element) => {
		for (let node = element; node && node.nodeType === 1; node = node.parentElement) {
			const style = getComputedStyle(node);
			if (style.backgroundImage !== 'none') return true;
			if (toBytes(style.backgroundColor).alpha === 1) return false;
		}
		return false;
	};
	const paths = [];
	for (const element of document.body.querySelectorAll('*')) {
		if (element.matches(skipped) || element.closest('[inert]')) continue;
		// A select has no text of its own: it draws its value, measured in its box.
		const ownText =
			element.matches('select') ||
			[...element.childNodes].some((node) => node.nodeType === 3 && node.nodeValue.trim() !== '');
		if (!ownText || !element.checkVisibility({ visibilityProperty: true })) continue;
		if (window.ErgoptiHtmlcs.visuallyHidden(element)) continue;
		if (overImage(element)) paths.push(pathOf(element));
	}
	return paths;
}

/**
 * Measures on the pixels the text HTML_CodeSniffer cannot measure: the
 * rendered elements of its « NaN:1 » rows and every rendered text painted
 * over a background image or gradient (collectOverImages). A text below its
 * threshold is counted under its G17 or G18 code suffixed with PIXELS_SUFFIX;
 * one the check cannot read (covered, gone, or painted with a gradient
 * clipped to its glyphs) is counted under its row's code, or G17's, suffixed
 * with UNMEASURED_SUFFIX.
 * @param {object} frame - A Playwright page or frame.
 * @param {Array<{rule: string, measure: string[]}>} rows - The scan's unmeasured rows.
 * @returns {Promise<object[]>} The rows to count in their place.
 */
async function measureOnPixels(frame, rows) {
	// A picture (an emoji) or text clipped to nothing is not text shown in a colour.
	const unshown = (target) => target.kind === 'picture' || target.kind === 'hidden';
	const measurable = (target) => Boolean(target) && !unshown(target);
	const overImages = await frame.evaluate(collectOverImages);
	const paths = [...new Set([...rows.flatMap((row) => row.measure), ...overImages])];
	if (!paths.length) return [];
	let described;
	let results;
	try {
		described = await frame.evaluate(collectHtmlText, {
			paths,
			boldWeight: BOLD_WEIGHT,
			attribute: INK_PROBE_ATTRIBUTE,
			ownerAttribute: INK_OWNER_ATTRIBUTE
		});
		results = await measureInk(frame, described.filter(measurable));
	} finally {
		// The probe attribute must not outlive this measure: left on an element,
		// it would hide that element's colour (and its SVG's currentColor) in
		// the next shots without glyphs, the SVG labels' among them.
		await frame.evaluate(probeInk, { ...INK_PROBE, done: true });
	}
	const targets = described.filter(measurable);
	const counted = failingRows(targets, results, PIXELS_SUFFIX, 'Text');
	const unread = new Map();
	const leave = (rule, help, path) => {
		if (!unread.has(rule))
			unread.set(rule, { rule, impact: 'error', help, nodes: 0, targets: [], elements: [] });
		const left = unread.get(rule);
		left.nodes += 1;
		if (left.targets.length < TARGETS_PER_ROW) left.targets.push(path);
	};
	// A picture (emoji) is no text to hold to a ratio: read as such.
	const read = (path) => {
		const target = described[paths.indexOf(path)];
		return Boolean(target && (unshown(target) || results.get(path)));
	};
	const fromRows = new Set();
	for (const row of rows)
		for (const path of row.measure) {
			fromRows.add(path);
			if (!read(path)) leave(row.rule, row.help, path);
		}
	for (const path of overImages)
		if (!fromRows.has(path) && !read(path))
			leave(
				HTMLCS_RULE_PREFIX + CODE_NORMAL + UNMEASURED_SUFFIX,
				'Text over a background image or gradient the pixel check could not read',
				path
			);
	return [...counted, ...unread.values()];
}

/**
 * The selectors of the elements a frame renders now, for a state the gate
 * walks but does not scan: what it shows settles the unrendered errors of
 * the same group (settleUnrendered).
 * @param {object} frame - A Playwright page or frame.
 * @param {string} source - htmlcsSource().
 * @returns {Promise<string[]>}
 */
async function renderedPaths(frame, source) {
	await frame.evaluate(source);
	return frame.evaluate(() => {
		const { elementPath, isRendered } = window.ErgoptiHtmlcs;
		return [...document.body.querySelectorAll('*')].filter(isRendered).map(elementPath);
	});
}

/**
 * Settles the unrendered errors of scans taken in the states of one window:
 * an unrendered error whose element one of the scans of its group rendered is
 * dropped (the state that shows it judges it, and its errors count there);
 * the others stay counted, so a hidden screen no fixture state shows fails
 * the ratchet. Only scans of the same group (a window in one colour scheme)
 * settle each other.
 * @param {Array<{group: string, errors: object[], rendered: string[]}>} scans
 * @returns {object[][]} Each scan's counted rows, in the scans' order.
 */
function settleUnrendered(scans) {
	const shown = new Map();
	for (const scan of scans) {
		if (!shown.has(scan.group)) shown.set(scan.group, new Set());
		for (const path of scan.rendered) shown.get(scan.group).add(path);
	}
	return scans.map((scan) => {
		const rows = [];
		for (const row of scan.errors) {
			if (!row.rule.endsWith(UNRENDERED_SUFFIX)) {
				rows.push(row);
				continue;
			}
			const left = row.elements.filter((element) => !shown.get(scan.group).has(element.path));
			if (left.length)
				rows.push({
					...row,
					nodes: left.length,
					targets: left.slice(0, TARGETS_PER_ROW).map((element) => element.target),
					elements: left
				});
		}
		return rows;
	});
}

/**
 * Injects the bundle into one frame and runs the standard there, then
 * measures its SVG labels on the pixels.
 * @param {object} frame - A Playwright page or frame.
 * @param {string} source - htmlcsSource(), read once per run.
 * @returns {Promise<{errors: object[], others: object[], rendered: string[]}>}
 *   errors: rows counted under « htmlcs:<code> » (an error on an unrendered
 *   element under the code with UNRENDERED_SUFFIX, to settle with
 *   settleUnrendered; a failing SVG label under SVG_PIXELS_SUFFIX); others:
 *   the warnings and notices, for the report; rendered: the selectors of the
 *   elements the frame renders, which settleUnrendered reads.
 */
async function scanHtmlcs(frame, source) {
	await frame.evaluate(source);
	const { rows, rendered } = await frame.evaluate(runHtmlcs, {
		standard: HTMLCS_STANDARD,
		types: MESSAGE_TYPES,
		perRow: TARGETS_PER_ROW,
		contrastCode: CONTRAST_CODE.source,
		unmeasured: UNMEASURED_SUFFIX,
		unrendered: UNRENDERED_SUFFIX
	});
	const errors = [];
	const others = [];
	const unmeasured = [];
	for (const row of rows) {
		if (row.type !== 'error') {
			others.push({ ...row, elements: undefined, measure: undefined });
			continue;
		}
		const counted = {
			rule: HTMLCS_RULE_PREFIX + row.code,
			impact: 'error',
			help: row.help,
			nodes: row.nodes,
			targets: row.targets,
			elements: row.elements
		};
		if (row.measure.length) unmeasured.push({ ...counted, measure: row.measure });
		else errors.push(counted);
	}
	errors.push(...(await measureOnPixels(frame, unmeasured)));
	errors.push(...(await scanSvgText(frame)));
	return { errors, others, rendered };
}

/**
 * A page of PIXEL_CHECK_ROWS table rows over a gradient, under a sticky
 * header, whose cells read at 7:1 but for the PIXEL_CHECK_FAINT ones, spread
 * from the first screen to the last, and PIXEL_CHECK_SPLIT, which fails only
 * along the end of its line: what checkPixelMeasure measures.
 * @returns {string} The page's HTML.
 */
function pixelCheckPage() {
	const rows = [];
	for (let row = 0; row < PIXEL_CHECK_ROWS; row += 1) {
		const cells = [0, 1].map((column) => {
			const name = 'cell-' + row + '-' + column;
			if (PIXEL_CHECK_FAINT.includes(name)) return '<td class="faint">' + name + '</td>';
			if (name === PIXEL_CHECK_SPLIT)
				return '<td class="split">' + name + ' over a backdrop that turns light</td>';
			return '<td>' + name + '</td>';
		});
		rows.push('<tr>' + cells.join('') + '</tr>');
	}
	return (
		'<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Pixel check</title><style>' +
		'body { margin: 0; color: #fff; font: 16px sans-serif; background: linear-gradient(#001a33, #002b4d); }' +
		'header { position: sticky; top: 0; height: 60px; background: #000; }' +
		'.faint { color: #5a6b7c; }' +
		'.split { background: linear-gradient(90deg, transparent 75%, #ddd 75%); }' +
		// A fixed bar along the bottom whose light glow reaches past the
		// viewport's edge: a row cut by that edge must wait for a later shot,
		// not be read against the glow (the dev site's ribbon, 2026-12-15).
		'footer { position: fixed; bottom: 0; left: 0; right: 0; height: 2px; background: #fff; box-shadow: 0 0 6px 10px #fff; }' +
		'main { padding-bottom: 40px; }' +
		'</style></head><body><header>Pixel check</header><main><table><caption>Rows</caption>' +
		'<tbody>' +
		rows.join('') +
		'</tbody></table></main><footer></footer></body></html>'
	);
}

/**
 * Proves, before a gate trusts it, that the pixel measure still fails low
 * contrast on a long page: every faint cell of pixelCheckPage and its split
 * cell, and no other, are counted below 7:1, and every cell is read (none
 * left unmeasured). The
 * measure skips the targets outside the viewport without hit-testing them
 * (locateInk): a cell it would then never shoot fails here.
 * @param {object} browser - A Playwright Chromium browser.
 * @param {string} source - htmlcsSource().
 * @returns {Promise<number>} How long the measure took, in milliseconds.
 */
async function checkPixelMeasure(browser, source) {
	const context = await browser.newContext({ viewport: { width: 1440, height: 900 } });
	try {
		const page = await context.newPage();
		await page.setContent(pixelCheckPage());
		const started = Date.now();
		const { errors } = await scanHtmlcs(page.mainFrame(), source);
		const took = Date.now() - started;
		const contrast = errors.filter((row) => CONTRAST_CODE.test(row.rule));
		assert.deepEqual(
			contrast.map((row) => row.rule),
			[HTMLCS_RULE_PREFIX + CODE_NORMAL + PIXELS_SUFFIX],
			'The pixel measure must count the faint cells, and only them: ' + JSON.stringify(contrast)
		);
		const texts = contrast[0].targets.map((target) => target.match(/^«([^» ]*)/)[1]).sort();
		const failing = [...PIXEL_CHECK_FAINT, PIXEL_CHECK_SPLIT].sort();
		assert.deepEqual(texts, failing, 'The faint cells and the split one fail');
		assert.equal(contrast[0].nodes, failing.length, 'No other cell fails');
		return took;
	} finally {
		await context.close();
	}
}

module.exports = {
	HTMLCS_STANDARD,
	HTMLCS_RULE_PREFIX,
	MESSAGE_TYPES,
	UNMEASURED_SUFFIX,
	UNRENDERED_SUFFIX,
	SVG_PIXELS_SUFFIX,
	PIXELS_SUFFIX,
	CONTRAST_CODE,
	htmlcsSource,
	resolveColours,
	elementPath,
	isRendered,
	runHtmlcs,
	collectSvgText,
	collectHtmlText,
	scanSvgText,
	collectOverImages,
	measureOnPixels,
	settleUnrendered,
	renderedPaths,
	scanHtmlcs,
	checkPixelMeasure
};
