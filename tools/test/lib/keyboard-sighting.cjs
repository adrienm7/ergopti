// tools/test/lib/keyboard-sighting.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Sighting
 * DESCRIPTION:
 * Finds what looks like a keyboard in a rendered page, whatever drew it, and
 * says which ones @ergopti/keyviz did not draw. The source gate
 * (test-keyboards-use-keyviz.cjs) knows hand-drawn boards by the shapes their
 * code takes, so one written another way would pass it; this one looks at the
 * result (maintainer, 2026-12-23: every keyboard, 100 %, uses keyviz).
 *
 * FEATURES & RATIONALE:
 * 1. Read, then judge. The page only lists its small boxes (an element with a
 *    border or a fill, a table cell, an SVG shape) and the short texts in them;
 *    the judgement is plain code, tested without a browser
 *    (test-keyboard-sighting.cjs).
 * 2. Two signs of a keyboard. Letters: rows of close boxes, one row under the
 *    other, holding many different letters, out of alphabetical order (in
 *    order, it is a character table) and each about once: a table of what each
 *    key types on every layer repeats a letter along its row. Key names: a block of close boxes with
 *    several names such as Tab, Shift and Ctrl, its other keys blank or
 *    showing actions, as a navigation layer does.
 * 3. A canvas has no boxes to read, so one named a keyboard is taken as one.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

/** What a drawing by keyviz sits in: the mounted board, or its SVG alone. */
const KEYVIZ_ROOTS = '.keyviz-root, svg.keyviz';

/** What the page reads. Sizes in CSS pixels. */
const READING = Object.freeze({
	roots: KEYVIZ_ROOTS,
	// The size of a key, from a thumbnail's to a poster's.
	keyMin: 8,
	keyMax: 160,
	// A key's legend is short; a longer text is prose.
	legendMax: 24,
	// How far from a text its box may be: a legend in a span in a key.
	boxDepth: 4
});

/** What makes boxes a keyboard. Distances are shares of a key's height. */
const RULES = Object.freeze({
	// Boxes of one row share their centre within this.
	rowDrift: 0.45,
	gapInRow: 0.8,
	gapBetweenRows: 1,
	// Letters: a one-hand board has three rows of five.
	rowKeys: 5,
	rows: 2,
	letters: 12,
	// The share of a row's boxes that hold one character.
	singleShare: 0.5,
	// Above this share of neighbours in alphabetical order, it is a character table.
	orderedShare: 0.85,
	// The share of a board's letters that differ: a keyboard has each letter once.
	distinctShare: 0.6,
	// Key names: how many different ones, in a block of how many boxes and rows.
	names: 5,
	blockKeys: 30,
	blockRows: 3
});

// The names a canvas showing a keyboard starts with, in the scanned languages: a
// chart whose name only mentions the keyboard is not one.
const CANVAS_NAME = /^\s*(?:clavier|keyboard)\b/i;
const NAMED_KEYS = Object.freeze([
	'escape',
	'tab',
	'caps_lock',
	'shift',
	'ctrl',
	'alt',
	'alt_gr',
	'enter',
	'backspace'
]);
const NAME_GLYPHS = Object.freeze({
	'⎋': 'escape',
	esc: 'escape',
	'⇥': 'tab',
	'↹': 'tab',
	'⇪': 'caps_lock',
	'⇧': 'shift',
	'⌃': 'ctrl',
	control: 'ctrl',
	'⌥': 'alt',
	option: 'alt',
	'⏎': 'enter',
	'↩': 'enter',
	return: 'enter',
	'⌫': 'backspace'
});
const NAME_LOCALES = Object.freeze(['en', 'fr']);

/** Every spelling of the named keys, lower case, to its key: the catalogue's own words. */
function keyNames() {
	const names = new Map(Object.entries(NAME_GLYPHS));
	const folder = path.join(repoPaths.abs('ergoptia.shared'), 'core/i18n/data/locales');
	for (const locale of NAME_LOCALES) {
		const strings = JSON.parse(fs.readFileSync(path.join(folder, `${locale}.json`), 'utf8'));
		for (const key of NAMED_KEYS)
			for (const family of ['layer_editor.key', 'key_name', 'keyviz.legend']) {
				const name = strings[`${family}.${key}`];
				if (typeof name === 'string') names.set(name.toLowerCase(), key);
			}
	}
	return names;
}

// ============================
// ======= 1/ Reading =========
// ============================

/* These functions run in the page, from their source text (pageScript): they
   use their arguments, one another and the page's globals, nothing of Node. */

/** Whether an element is drawn at the size of a key. */
function keySized(rect, reading) {
	return [rect.width, rect.height].every(
		(size) => size >= reading.keyMin && size <= reading.keyMax
	);
}

/** Whether an HTML element draws a box of its own. */
function isBox(element) {
	if (/^(?:TD|TH|KBD|BUTTON)$/.test(element.tagName)) return true;
	const style = getComputedStyle(element);
	return (
		parseFloat(style.borderTopWidth) > 0 ||
		(style.outlineStyle !== 'none' && parseFloat(style.outlineWidth) > 0) ||
		style.boxShadow !== 'none' ||
		style.backgroundImage !== 'none' ||
		!/^(?:transparent|rgba\(.*, 0\))$/.test(style.backgroundColor)
	);
}

/** The document and every open shadow tree in it. */
function treesOf(root) {
	const trees = [root];
	for (let index = 0; index < trees.length; index++)
		for (const element of trees[index].querySelectorAll('*'))
			if (element.shadowRoot) trees.push(element.shadowRoot);
	return trees;
}

/** A short address of an element, for the failure message. */
function addressOf(element) {
	const parts = [];
	for (let node = element; node && node !== document.body && parts.length < 4; ) {
		const classes = [...node.classList].slice(0, 2).map((name) => '.' + name);
		parts.unshift(node.id ? '#' + node.id : node.localName + classes.join(''));
		if (node.id) break;
		node = node.parentElement;
	}
	return parts.join(' > ');
}

/** The key-sized boxes of a tree outside keyviz: HTML boxes and SVG shapes. */
function boxesOf(tree, reading) {
	const shapes = /^(?:rect|path|circle|ellipse|polygon|use|image)$/;
	const boxes = new Map();
	for (const element of tree.querySelectorAll('*')) {
		const rect = element.getBoundingClientRect();
		if (!keySized(rect, reading) || element.closest(reading.roots)) continue;
		const drawn = element.ownerSVGElement ? shapes.test(element.localName) : isBox(element);
		if (drawn && getComputedStyle(element).visibility !== 'hidden')
			boxes.set(element, { element, rect, legends: [] });
	}
	return boxes;
}

/** The box a text is drawn in: its closest ancestor, or the smallest shape under an SVG text. */
function boxOfText(holder, boxes, reading) {
	const label = holder.closest('text');
	if (label) {
		const rect = label.getBoundingClientRect();
		const x = rect.left + rect.width / 2;
		const y = rect.top + rect.height / 2;
		const under = [...boxes.values()].filter(
			({ element, rect: r }) =>
				element.ownerSVGElement === label.ownerSVGElement &&
				r.left <= x &&
				x <= r.right &&
				r.top <= y &&
				y <= r.bottom
		);
		const area = (box) => box.rect.width * box.rect.height;
		return under.sort((a, b) => area(a) - area(b))[0];
	}
	let element = holder;
	for (let depth = 0; element && depth < reading.boxDepth; depth++) {
		if (boxes.has(element)) return boxes.get(element);
		element = element.parentElement;
	}
	return undefined;
}

/** What a page shows: its boxes with their texts, its named canvases, its keyviz drawings. */
function readPage(reading) {
	const page = { boxes: [], canvases: [], keyviz: 0 };
	const shown = (element) => element.getClientRects().length > 0;
	for (const tree of treesOf(document)) {
		const boxes = boxesOf(tree, reading);
		const walker = document.createTreeWalker(tree, NodeFilter.SHOW_TEXT);
		while (walker.nextNode()) {
			const text = walker.currentNode.data.trim();
			const holder = walker.currentNode.parentElement;
			if (!text || text.length > reading.legendMax || !holder || !shown(holder)) continue;
			if (!holder.closest(reading.roots)) boxOfText(holder, boxes, reading)?.legends.push(text);
		}
		for (const { element, rect, legends } of boxes.values())
			page.boxes.push({
				where: addressOf(element),
				left: rect.left,
				right: rect.right,
				top: rect.top,
				bottom: rect.bottom,
				legends
			});
		for (const canvas of tree.querySelectorAll('canvas'))
			if (shown(canvas) && !canvas.closest(reading.roots))
				page.canvases.push({
					where: addressOf(canvas),
					name: canvas.getAttribute('aria-label') || canvas.title || ''
				});
		page.keyviz += [...tree.querySelectorAll(reading.roots)].filter(
			(root) => shown(root) && !root.parentElement?.closest(reading.roots)
		).length;
	}
	return page;
}

/**
 * Runs in the page: waits until its markup stops changing. A fold builds what
 * it holds once open, and a slow machine read some pages before, others after.
 */
function settled({ quietMs, limitMs }) {
	return new Promise((done) => {
		let quiet;
		const end = () => {
			observer.disconnect();
			clearTimeout(quiet);
			clearTimeout(limit);
			done();
		};
		const observer = new MutationObserver(() => {
			clearTimeout(quiet);
			quiet = setTimeout(end, quietMs);
		});
		observer.observe(document, { childList: true, subtree: true, characterData: true });
		quiet = setTimeout(end, quietMs);
		const limit = setTimeout(end, limitMs);
	});
}

/** The script a page or frame evaluates to be read. */
function pageScript() {
	const parts = [keySized, isBox, treesOf, addressOf, boxesOf, boxOfText, readPage];
	return `(() => { ${parts.map(String).join('\n')}\nreturn readPage(${JSON.stringify(READING)}); })()`;
}

// ============================
// ======= 2/ Judging =========
// ============================

const LETTER = /^\p{L}$/u;
const centre = (box) => (box.top + box.bottom) / 2;
const height = (box) => box.bottom - box.top;
const single = (box) => box.legends.find((legend) => Array.from(legend).length === 1);
const letterOf = (box) =>
	box.legends
		.flatMap((legend) => legend.split(/\s+/))
		.find((legend) => LETTER.test(legend))
		?.toLowerCase();

/** Boxes in rows: those of one height band, left to right. */
function bandsOf(boxes) {
	const bands = [];
	for (const box of [...boxes].sort((a, b) => centre(a) - centre(b))) {
		const band = bands[bands.length - 1];
		if (band && centre(box) - centre(band[0]) <= RULES.rowDrift * height(band[0])) band.push(box);
		else bands.push([box]);
	}
	return bands.map((band) => band.sort((a, b) => a.left - b.left));
}

/** The runs of close boxes of a row that could be a keyboard's: most hold one character. */
function runsOf(band) {
	const runs = [[]];
	for (const box of band) {
		const run = runs[runs.length - 1];
		const last = run[run.length - 1];
		if (last && box.left - last.right > RULES.gapInRow * height(last)) runs.push([box]);
		else run.push(box);
	}
	return runs.filter(
		(run) =>
			run.length >= RULES.rowKeys &&
			run.filter((box) => single(box) !== undefined).length >= RULES.singleShare * run.length
	);
}

/** Whether a row sits right under another and over at least half its width. */
function follows(above, run) {
	const [left, right] = [run[0].left, run[run.length - 1].right];
	const [l, r] = [above[0].left, above[above.length - 1].right];
	return (
		centre(run[0]) - centre(above[0]) <= (1 + RULES.gapBetweenRows) * height(above[0]) &&
		Math.min(right, r) - Math.max(left, l) >= Math.min(right - left, r - l) / 2
	);
}

/** The boards of letters: rows one under the other, many letters, not in alphabetical order. */
function letterBoards(boxes) {
	const boards = [];
	for (const run of bandsOf(boxes.filter((box) => box.legends.length > 0)).flatMap(runsOf)) {
		const board = boards.find((rows) => follows(rows[rows.length - 1], run));
		if (board) board.push(run);
		else boards.push([run]);
	}
	return boards
		.filter((rows) => {
			const letters = rows.flat().map(letterOf).filter(Boolean);
			const ordered = letters.filter((l, i) => i > 0 && letters[i - 1].localeCompare(l) <= 0);
			return (
				rows.length >= RULES.rows &&
				new Set(letters).size >= RULES.letters &&
				new Set(letters).size >= RULES.distinctShare * letters.length &&
				ordered.length < RULES.orderedShare * (letters.length - 1)
			);
		})
		.map((rows) => ({
			where: rows[0][0].where,
			shows: rows.flat().map(letterOf).filter(Boolean).join(''),
			boxes: rows.flat()
		}));
}

/** Whether two boxes are as close as two keys of one board. */
function close(a, b) {
	const reach = RULES.gapInRow * Math.min(height(a), height(b));
	return (
		a.left - b.right <= reach &&
		b.left - a.right <= reach &&
		a.top - b.bottom <= reach &&
		b.top - a.bottom <= reach
	);
}

/** The block of close boxes around one. */
function blockOf(seed, boxes) {
	const block = [seed];
	let left = boxes.filter((box) => box !== seed);
	for (let index = 0; index < block.length; index++) {
		const near = new Set(left.filter((box) => close(block[index], box)));
		block.push(...near);
		left = left.filter((box) => !near.has(box));
	}
	return block;
}

/** The boards of key names: a block of keys holding several, whatever the others show. */
function namedBoards(boxes, names) {
	const nameOf = (box) =>
		box.legends.map((legend) => names.get(legend.toLowerCase())).find(Boolean);
	let seeds = boxes.filter(nameOf);
	const boards = [];
	while (new Set(seeds.map(nameOf)).size >= RULES.names) {
		const block = blockOf(seeds[0], boxes);
		const shown = new Set(block.map(nameOf).filter(Boolean));
		if (
			shown.size >= RULES.names &&
			block.length >= RULES.blockKeys &&
			bandsOf(block).length >= RULES.blockRows
		)
			boards.push({ where: seeds[0].where, shows: [...shown].join(' '), boxes: block });
		seeds = seeds.filter((box) => !block.includes(box));
	}
	return boards;
}

/**
 * The keyboards a page shows that keyviz did not draw.
 * @param {{boxes: object[], canvases: object[]}} page - From pageScript.
 * @param {Map<string, string>} names - From keyNames.
 * @returns {Array<{where: string, shows: string}>}
 */
function strangers(page, names) {
	const lettered = letterBoards(page.boxes);
	const taken = new Set(lettered.flatMap((board) => board.boxes));
	// A board with letters has its key names too: it is one keyboard.
	const named = namedBoards(page.boxes, names).filter(
		(board) => !board.boxes.some((box) => taken.has(box))
	);
	const canvases = page.canvases.filter((canvas) => CANVAS_NAME.test(canvas.name));
	return [
		...[...lettered, ...named].map(({ where, shows }) => ({ where, shows })),
		...canvases.map(({ where, name }) => ({ where, shows: `canvas « ${name} »` }))
	];
}

module.exports = { keyNames, pageScript, settled, strangers };
