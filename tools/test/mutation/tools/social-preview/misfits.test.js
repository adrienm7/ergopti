// tools/test/mutation/tools/social-preview/misfits.test.js

/**
 * ==============================================================================
 * MODULE: Social Preview Misfits Mutation Suite
 * DESCRIPTION:
 * The measurement over a fake page whose every box is chosen: a sound page has
 * no misfit, and each rule is checked at its tolerance and just past it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import vm from 'node:vm';

import { SOURCES } from './lib/fakes.js';

const FILE = path.join(SOURCES, 'misfits.js');
const factory = vm.compileFunction(
	`${fs.readFileSync(FILE, 'utf8')}\nreturn SocialPreviewMisfits;`,
	['document', 'getComputedStyle', 'NodeFilter', 'innerWidth', 'innerHeight'],
	{ filename: FILE }
);

/** A rectangle from its edges. */
const rect = (left, top, right, bottom) => ({
	left,
	top,
	right,
	bottom,
	width: right - left,
	height: bottom - top
});

/** An element answering closest() from a table. */
const element = (closest = {}, more = {}) => ({
	closest: (selector) => closest[selector] ?? null,
	getBoundingClientRect: () => more.box,
	...more
});

/** A card with its padding, and one part per shared selector. */
function card(box, { padding = [0, 0, 0, 0], parts = {} } = {}) {
	const [paddingLeft, paddingRight, paddingTop, paddingBottom] = padding.map((v) => `${v}px`);
	const places = Object.fromEntries(
		['.promise', '.demo', '.groups', 'h3', 'li', 'li span'].map((name) => {
			const { top = 10, height = 20, font = 12 } = parts[name] ?? {};
			return [name, element({}, { box: { top, height }, style: { fontSize: `${font}px` } })];
		})
	);
	return element(
		{},
		{
			box,
			style: { paddingLeft, paddingRight, paddingTop, paddingBottom },
			querySelector: (selector) => places[selector]
		}
	);
}

/** A text node; its ink is 7 above and 2 below the baseline, 8 under the line's top. */
function words(data, lines, closest = {}) {
	const parentElement = element(closest, {
		style: { fontStyle: 'italic', fontWeight: '800', fontSize: '10px', fontFamily: 'F' }
	});
	return { data, parentElement, lines: lines.map(([left, top, right]) => ({ left, top, right })) };
}

/** A drawing or the logo. */
function picture(box, { closest = {}, classes = '' } = {}) {
	return element(closest, { box, classList: { value: classes } });
}

/** Keys of a small keyboard: rows of left edges, each key 10 wide. */
const keys = (...rows) =>
	rows.flatMap((lefts, row) =>
		lefts.map((left) => element({}, { box: rect(left, row * 20, left + 10, row * 20 + 10) }))
	);

/**
 * What the measurement finds on a page.
 * @param {object} [scene] The parts of the page; the defaults are sound.
 * @param {number} [margin]
 * @returns {{found: string[], fonts: string[], asked: unknown[]}}
 */
function find(scene = {}, margin = 0.05) {
	const {
		texts = [],
		pictures = [],
		cards = [],
		title = rect(100, 40, 300, 80),
		footer = rect(100, 440, 300, 450),
		smallKeys = keys([0, 12, 30])
	} = scene;
	const fonts = [];
	const asked = [];
	const pen = {
		set font(value) {
			fonts.push(value);
			this.size = Number(/(\d+)px/.exec(value)[1]);
		},
		measureText(text) {
			asked.push(text);
			return {
				fontBoundingBoxAscent: this.size * 0.8,
				actualBoundingBoxAscent: this.size * 0.7,
				actualBoundingBoxDescent: this.size * 0.2
			};
		}
	};
	const text = { querySelectorAll: (selector) => (selector === 'svg, img' ? pictures : []) };
	const NodeFilter = { SHOW_TEXT: 4 };
	const document = {
		createElement: (tag) => ({
			getContext: (kind) => (tag === 'canvas' && kind === '2d' ? pen : null)
		}),
		createTreeWalker: (root, show) => {
			const left = root === text && show === 4 ? [...texts] : [];
			return { nextNode: () => left.shift() ?? null };
		},
		createRange: () => {
			let node;
			return {
				selectNodeContents: (given) => (node = given),
				getClientRects: () => node.lines
			};
		},
		querySelector: (selector) =>
			({
				'.text': text,
				h1: { getBoundingClientRect: () => title },
				'.footer': { getBoundingClientRect: () => footer }
			})[selector],
		querySelectorAll: (selector) => ({ '.card': cards, '.small-key': smallKeys })[selector]
	};
	const api = factory(document, (given) => given.style, NodeFilter, 1000, 500);
	return { found: api.find(margin), fonts, asked };
}

const found = (scene, margin) => find(scene, margin).found;
const NEAR = (name) => `${name} is too near an edge`;
const BESIDE = (name) => `the picture beside « ${name} »`;
const logo = (box) => picture(box, { classes: 'logo' });

test('a sound page has no misfit', () => {
	const home = card(rect(100, 100, 400, 400));
	const made = {
		texts: [words('a', [[120, 120, 160]], { '.card': home })],
		pictures: [picture(rect(200, 200, 220, 220), { closest: { '.card': home } })],
		cards: [home, card(rect(500, 100, 800, 400)), card(rect(820, 100, 900, 400))]
	};
	assert.deepEqual(found(made), []);
});

test('words are measured by their ink at a large size, on a whole pixel', () => {
	const run = find({ texts: [words('hi', [[100, 100.4, 120]])] });
	assert.deepEqual(run.fonts, ['italic 800 10px F', 'italic 800 1000px F']);
	assert.deepEqual(run.asked, ['hi', 'hi']);
	// baseline = round(line top + 8); ink from 7 above it to 2 below
	const at = (top) => [words('w', [[100, top, 120]])];
	assert.deepEqual(found({ texts: at(24) }), []);
	assert.deepEqual(found({ texts: at(22.6) }), [NEAR('« w »')]);
	assert.deepEqual(found({ texts: at(465) }), []);
	assert.deepEqual(found({ texts: at(465.6) }), [NEAR('« w »')]);
});

test('the free edge, with half a pixel of tolerance on each side', () => {
	const at = (box) => found({ pictures: [logo(box)] });
	assert.deepEqual(at(rect(49.5, 24.5, 950.5, 475.5)), []);
	for (const box of [
		rect(49, 100, 60, 110),
		rect(100, 24, 110, 30),
		rect(900, 100, 951, 110),
		rect(100, 400, 110, 476)
	])
		assert.deepEqual(at(box), [NEAR(BESIDE('logo'))]);
	// The margin is a share of the width and of the height
	assert.deepEqual(found({ pictures: [logo(rect(100, 50, 900, 450))] }, 0.1), []);
	for (const box of [
		rect(99, 100, 200, 110),
		rect(100, 49, 200, 60),
		rect(800, 100, 901, 110),
		rect(100, 400, 200, 451)
	])
		assert.deepEqual(found({ pictures: [logo(box)] }, 0.1), [NEAR(BESIDE('logo'))]);
});

test('words broken over lines, in a card, are named with their count', () => {
	const broken = words('two', [
		[100, 100, 120],
		[100, 130, 120]
	]);
	assert.deepEqual(found({ texts: [broken] }), ['« two » is broken over 2 lines']);
});

test('the glow is not measured', () => {
	const glow = words('g', [[0, 0, 5]], { '[aria-hidden]': {} });
	const after = words('h', [[0, 100, 5]]);
	assert.deepEqual(found({ texts: [glow, after] }), [NEAR('« h »')]);
});

test('a card holds its content inside its padding', () => {
	const home = card(rect(100, 100, 400, 400), { padding: [10, 20, 30, 40] });
	const inside = (box) =>
		found({
			pictures: [picture(box, { closest: { '.card': home, 'p, li, h2': { textContent: ' x ' } } })],
			cards: [home]
		});
	assert.deepEqual(inside(rect(109.5, 129.5, 380.5, 360.5)), []);
	for (const box of [
		rect(109, 200, 200, 210),
		rect(200, 129, 210, 140),
		rect(200, 200, 381, 210),
		rect(200, 200, 210, 361)
	])
		assert.deepEqual(inside(box), [`${BESIDE('x')} leaves its card`]);
});

test('boxes overlap past half a pixel both ways, unless in one sentence', () => {
	const at = (left, top) =>
		found({
			pictures: [logo(rect(100, 100, 120, 120)), logo(rect(left, top, left + 20, top + 20))]
		});
	const both = [`${BESIDE('logo')} and ${BESIDE('logo')} overlap`];
	assert.deepEqual(at(119, 119), both);
	assert.deepEqual(at(81, 81), both);
	assert.deepEqual(at(119.5, 100), []);
	assert.deepEqual(at(100, 119.5), []);
	assert.deepEqual(at(80.5, 100), []);
	assert.deepEqual(at(100, 80.5), []);
	assert.deepEqual(at(200, 100), []);
	assert.deepEqual(at(100, 200), []);
	const title = {};
	const pair = (first, second) =>
		found({
			texts: [
				words('a', [[100, 100, 120]], { h1: first }),
				words('b', [[110, 100, 130]], { h1: second })
			],
			title: rect(0, 400, 1, 401)
		});
	assert.deepEqual(pair(title, title), []);
	assert.deepEqual(pair(title, {}), ['« a » and « b » overlap']);
	assert.deepEqual(pair(undefined, undefined), ['« a » and « b » overlap']);
});

test('one sentence per misfit, never twice', () => {
	const edge = () => logo(rect(0, 100, 10, 110));
	const far = logo(rect(0, 200, 10, 210));
	assert.deepEqual(found({ pictures: [edge(), far] }), [NEAR(BESIDE('logo'))]);
});

test('cards stay off the edge and under the title’s words', () => {
	const under = (cardTop, textTop) =>
		found({
			texts: [words('t', [[100, textTop, 120]])],
			cards: [card(rect(100, cardTop, 400, 400))],
			title: rect(100, 40, 300, 80)
		});
	// The ink of a line at 60 ends at 70
	assert.deepEqual(under(70, 60), []);
	assert.deepEqual(under(69, 60), ['a card covers the title']);
	// Words above the title's top are not the title's
	assert.deepEqual(
		found({
			pictures: [logo(rect(600, 40, 610, 200))],
			cards: [card(rect(100, 100, 400, 400))],
			title: rect(100, 40, 300, 80)
		}),
		[]
	);
	assert.deepEqual(
		found({
			pictures: [logo(rect(600, 41, 610, 200))],
			cards: [card(rect(100, 100, 400, 400))],
			title: rect(100, 40, 300, 80)
		}),
		['a card covers the title']
	);
	// A card's own words are not the title's
	const home = card(rect(100, 100, 400, 400));
	assert.deepEqual(
		found({ texts: [words('c', [[120, 120, 160]], { '.card': home })], cards: [home] }),
		[]
	);
	// The lowest word counts, not the highest
	assert.deepEqual(
		found({
			texts: [words('a', [[100, 60, 120]]), words('b', [[200, 90, 220]])],
			cards: [card(rect(500, 80, 900, 400))]
		}),
		['a card covers the title']
	);
	assert.deepEqual(found({ cards: [card(rect(40, 100, 400, 400))] }), [
		'a card is too near an edge'
	]);
});

test('the two hands of the small keyboard stand apart, on every row', () => {
	const apart = ['the two hands of the small keyboard are not set apart'];
	const at = (...rows) => found({ smallKeys: keys(...rows) });
	// gaps of 2 inside a hand
	assert.deepEqual(at([0, 12, 30], [0, 12, 30]), []);
	assert.deepEqual(at([0, 12, 24.6]), []);
	assert.deepEqual(at([0, 12, 24.5]), apart);
	assert.deepEqual(at([0, 12, 24]), apart);
	assert.deepEqual(at([0, 12, 30], [0, 12, 24]), apart);
	assert.deepEqual(at([0, 12, 30, 48]), apart);
});

test('the line under the cards touches neither them nor the edge', () => {
	const out = ['the line under the cards is out of its place'];
	const at = (top, bottom) =>
		found({
			cards: [card(rect(100, 100, 400, 400)), card(rect(500, 100, 800, 420))],
			footer: rect(100, top, 300, bottom)
		});
	assert.deepEqual(at(420, 490), []);
	assert.deepEqual(at(419, 450), out);
	assert.deepEqual(at(430, 491), out);
});

test('the cards share one grid', () => {
	const grid = (name, parts) =>
		found({
			cards: [
				card(rect(100, 100, 300, 400)),
				card(rect(350, 100, 550, 400), { parts: { [name]: parts } }),
				card(rect(600, 100, 800, 400))
			]
		});
	const off = (name) => [`« ${name} » is not the same in the three cards`];
	const sized = ['h3', 'li', 'li span'];
	for (const name of ['.promise', '.demo', '.groups', ...sized]) {
		assert.deepEqual(grid(name, { top: 10.2 }), off(name), name);
		assert.deepEqual(grid(name, { top: 9.8 }), off(name), name);
		assert.deepEqual(grid(name, { height: 21 }), name === '.groups' ? [] : off(name), name);
		assert.deepEqual(grid(name, { font: 13 }), sized.includes(name) ? off(name) : [], name);
	}
	// A tenth of a pixel is the same place
	const near = (top) =>
		found({
			cards: [
				card(rect(100, 100, 300, 400), { parts: { '.demo': { top: 0 } } }),
				card(rect(350, 100, 550, 400), { parts: { '.demo': { top } } })
			]
		});
	assert.deepEqual(near(0.1), []);
	assert.deepEqual(near(0.11), off('.demo'));
});
