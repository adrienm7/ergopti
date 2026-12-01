// tools/test/lib/htmlcs.cjs

/**
 * ==============================================================================
 * MODULE: HTML_CodeSniffer Scan
 * DESCRIPTION:
 * Runs HTML_CodeSniffer's WCAG2AAA standard in a page or frame the
 * accessibility gates already opened for axe-core, beside it. The maintainer
 * added it to the AAA audit on 2026-11-24 (docs/memory/maintainer-decisions.md,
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
 * colour keeps HTML_CodeSniffer's own parser, and an error that still reads
 * NaN is counted under its code suffixed with UNMEASURED_SUFFIX, apart from
 * a measured ratio below 7:1. A contrast error on SVG text is not taken from
 * HTML_CodeSniffer at all: its glyphs are painted with their fill over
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
// The suffix of a contrast error whose ratio HTML_CodeSniffer could not compute.
const UNMEASURED_SUFFIX = '.Unmeasured';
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
// A pixel is ink when a channel differs by this much between the shot with the labels and the shot without.
const INK_THRESHOLD = 24;
// The id of the style that hides every SVG label for the shot without them.
const SVG_PROBE_STYLE_ID = 'ergopti-svg-label-probe';
// Labels listed per failing code in a report row.
const SVG_TARGETS = 8;
// Elements described per code in a report row; the count holds them all.
const TARGETS_PER_ROW = 5;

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
 * @returns {Promise<{rows: Array<{type: string, code: string, help: string, nodes: number, targets: string[], elements: Array<{path: string, target: string}>}>, rendered: string[]}>}
 *   elements: the unrendered rows' elements, every one, for settleUnrendered;
 *   rendered: the selectors of the elements the page renders now.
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
						rows.set(key, { type, code, help: message.msg, nodes: 0, targets: [], elements: [] });
					const row = rows.get(key);
					row.nodes += 1;
					if (row.targets.length < perRow) row.targets.push(describe(element));
					if (hidden) row.elements.push({ path: pathOf(element), target: describe(element) });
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
 * Lists the SVG labels the page renders, with what the pixel check needs.
 * Runs in the page, so it uses nothing from this module's scope.
 * @param {number} boldWeight - The font weight from which a label is bold.
 * @returns {Array<{path: string, text: string, red: number, green: number, blue: number, alpha: number, px: number, bold: boolean}>}
 */
function collectSvgText(boldWeight) {
	const pathOf = window.ErgoptiHtmlcs.elementPath;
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
		const style = getComputedStyle(element);
		if (style.fill === 'none') continue;
		const bounds = element.getBoundingClientRect();
		if (bounds.width <= 0 || bounds.height <= 0) continue;
		const fill = toBytes(style.fill);
		let alpha = fill.alpha * (Number.parseFloat(style.fillOpacity) || 0);
		for (let node = element; node && node.nodeType === 1; node = node.parentElement)
			alpha *= Number.parseFloat(getComputedStyle(node).opacity);
		if (alpha <= 0) continue;
		const matrix = element.getScreenCTM();
		const scale = matrix ? Math.hypot(matrix.a, matrix.b) : 1;
		labels.push({
			path: pathOf(element),
			text,
			red: fill.red,
			green: fill.green,
			blue: fill.blue,
			alpha,
			px: Number.parseFloat(style.fontSize) * scale,
			bold: Number.parseInt(style.fontWeight, 10) >= boldWeight
		});
	}
	return labels;
}

/**
 * Where the labels stand now, in the frame's viewport, after scrolling the
 * first of them to the centre. Runs in the page.
 * @param {[string[], string]} arguments - The labels still to measure and the
 *   path to scroll to.
 * @returns {Array<{left: number, top: number, width: number, height: number, hit: boolean}|null>}
 *   hit: whether the label is the topmost thing in its svg at its centre
 *   (false when an overflow clips it or another element covers it).
 */
function locateSvgText([paths, first]) {
	document.querySelector(first)?.scrollIntoView({ block: 'center', inline: 'center' });
	return paths.map((path) => {
		const element = document.querySelector(path);
		if (!element) return null;
		const bounds = element.getBoundingClientRect();
		const top = document.elementFromPoint(
			bounds.left + bounds.width / 2,
			bounds.top + bounds.height / 2
		);
		return {
			left: bounds.left,
			top: bounds.top,
			width: bounds.width,
			height: bounds.height,
			hit: Boolean(top) && (top === element || element.ownerSVGElement?.contains(top) === true)
		};
	});
}

/**
 * Hides, or shows again, every SVG label for the shot without them. Runs in
 * the page and waits two frames so the shot sees the change.
 * @param {{hide: boolean, id: string}} options
 * @returns {Promise<void>}
 */
function probeSvgText({ hide, id }) {
	document.getElementById(id)?.remove();
	if (hide) {
		const style = document.createElement('style');
		style.id = id;
		style.textContent =
			'svg text, svg tspan { fill-opacity: 0 !important; stroke: none !important; transition: none !important; }';
		document.head.appendChild(style);
	}
	return new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
}

/**
 * Compares the shot with the labels and the shot without them, per label.
 * Runs in a blank page that decodes both PNGs on canvases. For each label the
 * ink pixels (the ones its glyphs changed) are read from the shot without the
 * labels, which is what lies behind them, and the label's colour, composited
 * with its opacity, is compared with each: the lowest ratio is the label's.
 * A label with no ink is read against every pixel of its box when it is the
 * topmost thing at its centre (a colour too close to its backdrop to show),
 * and skipped when something clips or covers it.
 * @param {{with: string, without: string, scale: number, labels: object[], threshold: number}} options -
 *   Base64 PNGs, the device pixels per CSS pixel, the labels with their
 *   rectangles in the shot, and the channel difference that marks ink.
 * @returns {Promise<Array<{ratio: number, behind: number[]|null}|null>>} behind: the
 *   backdrop pixel of the lowest ratio; null: skipped.
 */
async function compareSvgShots({ with: withLabels, without, scale, labels, threshold }) {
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
	const [shown, hidden] = [await decode(withLabels), await decode(without)];
	const luminance = (red, green, blue) => {
		const channel = (value) => {
			const unit = value / 255;
			return unit <= 0.03928 ? unit / 12.92 : ((unit + 0.055) / 1.055) ** 2.4;
		};
		return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue);
	};
	return labels.map((label) => {
		const left = Math.max(0, Math.floor(label.left * scale));
		const top = Math.max(0, Math.floor(label.top * scale));
		const width = Math.min(shown.canvas.width - left, Math.ceil(label.width * scale) + 1);
		const height = Math.min(shown.canvas.height - top, Math.ceil(label.height * scale) + 1);
		if (width <= 0 || height <= 0) return null;
		const a = shown.getImageData(left, top, width, height).data;
		const b = hidden.getImageData(left, top, width, height).data;
		const lowest = {
			ink: { ratio: Infinity, behind: null },
			all: { ratio: Infinity, behind: null }
		};
		for (let at = 0; at < a.length; at += 4) {
			const ink = Math.max(
				Math.abs(a[at] - b[at]),
				Math.abs(a[at + 1] - b[at + 1]),
				Math.abs(a[at + 2] - b[at + 2])
			);
			const mix = (own, behind) => Math.round(label.alpha * own + (1 - label.alpha) * behind);
			const text = luminance(
				mix(label.red, b[at]),
				mix(label.green, b[at + 1]),
				mix(label.blue, b[at + 2])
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
		if (lowest.ink.ratio !== Infinity) return lowest.ink;
		// A label too close to its backdrop to leave ink is read against all of it.
		return label.hit ? lowest.all : null;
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
 * Measures every rendered SVG label on its pixels (WCAG 1.4.6): the labels
 * are measured a viewport at a time, the first unmeasured one scrolled to the
 * centre, with a shot of the page as it shows and one with every label
 * hidden. A label that does not fit its viewport throws, as the measure
 * could not read it.
 * @param {object} frame - A Playwright page or frame.
 * @returns {Promise<Array<{rule: string, impact: string, help: string, nodes: number, targets: string[]}>>}
 *   Counted rows, one per threshold code that has a failing label.
 */
async function scanSvgText(frame) {
	const labels = await frame.evaluate(collectSvgText, BOLD_WEIGHT);
	if (!labels.length) return [];
	const page = typeof frame.page === 'function' ? frame.page() : frame;
	const offset = await frameBox(frame);
	const viewport = await page.mainFrame().evaluate(() => ({
		width: document.documentElement.clientWidth,
		height: document.documentElement.clientHeight
	}));
	const room = offset || { x: 0, y: 0, width: viewport.width, height: viewport.height };
	const decoding = await page.context().browser().newContext();
	const decoder = await decoding.newPage();
	const results = new Map();
	try {
		let pending = labels;
		while (pending.length) {
			const located = await frame.evaluate(locateSvgText, [
				pending.map((label) => label.path),
				pending[0].path
			]);
			await page
				.mainFrame()
				.evaluate(
					() =>
						new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)))
				);
			const batch = [];
			pending.forEach((label, index) => {
				const box = located[index];
				// The frame's own viewport is the room the label must fit.
				const fits =
					box &&
					box.left >= 0 &&
					box.top >= 0 &&
					box.left + box.width <= room.width &&
					box.top + box.height <= room.height;
				if (fits) batch.push({ ...label, ...box, left: box.left + room.x, top: box.top + room.y });
			});
			assert.ok(
				batch.some((label) => label.path === pending[0].path),
				'SVG label does not fit the viewport: ' + pending[0].text
			);
			const withLabels = (await page.screenshot({ type: 'png' })).toString('base64');
			await frame.evaluate(probeSvgText, { hide: true, id: SVG_PROBE_STYLE_ID });
			const without = (await page.screenshot({ type: 'png' })).toString('base64');
			await frame.evaluate(probeSvgText, { hide: false, id: SVG_PROBE_STYLE_ID });
			const scale = await page.mainFrame().evaluate(() => window.devicePixelRatio);
			const measured = await decoder.evaluate(compareSvgShots, {
				with: withLabels,
				without,
				scale,
				labels: batch,
				threshold: INK_THRESHOLD
			});
			batch.forEach((label, index) => results.set(label.path, measured[index]));
			const done = new Set(batch.map((label) => label.path));
			pending = pending.filter((label) => !done.has(label.path));
		}
	} finally {
		await decoding.close();
	}
	const failing = new Map();
	for (const label of labels) {
		const measured = results.get(label.path);
		if (!measured) continue;
		const large = label.px >= LARGE_TEXT_PX || (label.bold && label.px >= LARGE_BOLD_TEXT_PX);
		const needed = large ? AAA_LARGE_RATIO : AAA_RATIO;
		if (measured.ratio >= needed) continue;
		const code = (large ? CODE_LARGE : CODE_NORMAL) + SVG_PIXELS_SUFFIX;
		if (!failing.has(code))
			failing.set(code, {
				rule: HTMLCS_RULE_PREFIX + code,
				impact: 'error',
				help:
					'SVG text needs a contrast ratio of ' +
					needed +
					':1 against what it is painted over, measured on the pixels',
				nodes: 0,
				targets: [],
				elements: []
			});
		const row = failing.get(code);
		row.nodes += 1;
		if (row.targets.length < SVG_TARGETS)
			row.targets.push(
				'«' +
					label.text +
					'» ' +
					measured.ratio.toFixed(2) +
					':1 (needs ' +
					needed +
					':1) rgb(' +
					[label.red, label.green, label.blue].join(',') +
					') on ' +
					(measured.behind ? 'rgb(' + measured.behind.join(',') + ')' : 'no ink')
			);
	}
	return [...failing.values()];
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
	for (const row of rows)
		if (row.type === 'error')
			errors.push({
				rule: HTMLCS_RULE_PREFIX + row.code,
				impact: 'error',
				help: row.help,
				nodes: row.nodes,
				targets: row.targets,
				elements: row.elements
			});
		else others.push({ ...row, elements: undefined });
	errors.push(...(await scanSvgText(frame)));
	return { errors, others, rendered };
}

module.exports = {
	HTMLCS_STANDARD,
	HTMLCS_RULE_PREFIX,
	MESSAGE_TYPES,
	UNMEASURED_SUFFIX,
	UNRENDERED_SUFFIX,
	SVG_PIXELS_SUFFIX,
	CONTRAST_CODE,
	htmlcsSource,
	resolveColours,
	elementPath,
	isRendered,
	runHtmlcs,
	collectSvgText,
	scanSvgText,
	settleUnrendered,
	renderedPaths,
	scanHtmlcs
};
