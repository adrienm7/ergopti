// tools/test/analyzer-formats/worst_groups.draw.test.cjs

/**
 * ==============================================================================
 * MODULE: Worst N-grams Tests
 * DESCRIPTION:
 * The cards of board/worst_groups.js as a user meets them: what each row says,
 * what hover and keyboard show on the board, « Corpus words » and « Show more ».
 *
 * FEATURES & RATIONALE:
 * 1. The key legend is the real one; the engine, the words of the page and the
 *    keyboard drawing are stubs with the real ones' shapes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');

const say = (key, values) => (values ? `${key} ${JSON.stringify(values)}` : key);
const word = (name, values) => say(`layout_analysis.${name}`, values);

const LAYOUT = {
	rows: {
		KeyA: ['a', 'A'],
		KeyB: ['b', 'B'],
		KeyC: ['c', 'C'],
		KeyD: [{ dead: 'circ' }, null],
		KeyE: [{ dead: 'none' }, null],
		KeyF: [{ dead: 'bare' }, null],
		KeyG: [null, null],
		KeyH: ['', 'H'],
		KeyR: ['r', 'R'],
		Space: [null, null]
	},
	dead: { circ: { ' ': '^' }, bare: { a: 'â' } },
	own: { KeyR: '★' }
};

/** createElement refuses a tag that is no name, as a browser's does. */
function strict(document) {
	const create = document.createElement;
	document.createElement = (tag) => {
		assert.match(tag, /^[a-z][a-z0-9]*$/, 'InvalidCharacterError');
		return create(tag);
	};
	return document;
}

function setup() {
	const document = strict(createDocument());
	const create = document.createElement;
	// A <data> reflects its value, as a browser's does.
	document.createElement = (tag) => {
		const node = create(tag);
		if (tag === 'data')
			Object.defineProperty(node, 'value', {
				get: () => node.getAttribute('value'),
				set: (value) => node.setAttribute('value', value)
			});
		return node;
	};
	const marked = [];
	const controllers = new Set();
	const window = {
		LAYOUT_ANALYSIS_INFO: {
			t: say,
			measure: (value, digits, unit) => `${value.toFixed(digits)} ${unit}`
		},
		LAYOUT_KEYVIZ: {
			controllerOf: (container) => (controllers.has(container) ? {} : null),
			mark: (container, marks) => marked.push({ container, marks })
		}
	};
	const worst = load('board/worst_groups.js', 'LAYOUT_ANALYSIS_WORST', {
		window,
		document,
		KEY_LEGEND: load('../_generated/key_legend.js', 'KEY_LEGEND', {}),
		LAYOUT_ANALYSIS: {
			contextLabel: (layout, code, level) => (level === 0 && (layout.own || {})[code]) || ''
		}
	});
	const box = document.createElement('div');
	document.body.append(box);
	return { document, window, worst, box, marked, controllers };
}

/** n groups, the first the heaviest. */
const groupsOf = (n, top = 4) =>
	Array.from({ length: n }, (_, i) => ({
		keys: ['KeyA', i % 2 ? 'KeyC' : 'KeyB'],
		count: n - i,
		share: top / (i + 1)
	}));

/** The events, the limit and what a key reads. */
function assertKeyLabels(worst) {
	assert.deepStrictEqual(worst.EVENTS, ['sfb', 'sfs', 'lsb', 'scissors', 'redirect_bad']);
	assert.equal(worst.DEFAULT_LIMIT, 8);
	assert.equal(worst.KEY_CLASS, 'la-ngram-key');
}

/** One card per event, titled, and what an empty one says. */
function drawCards({ worst, box }) {
	// =================================
	// ======= 1/ A key's label ========
	// =================================

	for (const [code, label] of [
		['KeyA', 'a'],
		['KeyR', '★'],
		['Space', '␣'],
		['KeyD', '^'],
		// A dead key without a terminator, or an empty key, reads its position.
		['KeyE', 'KeyE'],
		['KeyF', 'KeyF'],
		['KeyG', 'KeyG'],
		['KeyH', 'KeyH'],
		['KeyZ', 'KeyZ']
	])
		assert.equal(worst.keyLabel(LAYOUT, code), label, code);
	assert.equal(worst.keyLabel({ rows: { KeyD: [{ dead: 'circ' }] } }, 'KeyD'), 'KeyD');
	assert.equal(worst.keyLabel({ rows: { Space: [' '] } }, 'Space'), '␣');

	// ================================
	// ======= 2/ The cards ===========
	// ================================

	const highlighted = [];
	const groups = {
		sfb: [
			{ keys: ['KeyA', 'KeyB'], count: 3, share: 0.5 },
			{ keys: ['KeyC', 'KeyA', 'KeyC'], count: 1, share: 0.125 }
		],
		sfs: [{ keys: ['KeyA', 'KeyB'], count: 0, share: 0 }],
		lsb: []
	};
	box.append('old content');
	worst.draw(box, { groups, layout: LAYOUT, highlight: (keys) => highlighted.push(keys) });
	assert.ok(box.classList.contains('la-ngrams'));
	assert.ok(!box.textContent.includes('old content'));
	const cards = box.children;
	assert.deepStrictEqual(
		cards.map((card) => [card.localName, card.className]),
		worst.EVENTS.map((event) => ['section', `la-ngram-card la-ngram-${event}`])
	);
	cards.forEach((card, at) => {
		const event = worst.EVENTS[at];
		const title = card.firstElementChild;
		assert.equal(title.localName, 'h4');
		assert.equal(title.className, 'la-ngram-title');
		assert.equal(title.textContent, word(`metric.${event}`));
		assert.equal(title.id, `la-ngrams-${event}`);
		assert.equal(card.getAttribute('aria-labelledby'), title.id);
	});
	// An event without a group, listed empty or not at all, says so.
	for (const card of cards.slice(2)) {
		assert.equal(card.children.length, 2);
		assert.equal(card.lastElementChild.className, 'la-muted');
		assert.equal(card.lastElementChild.textContent, word('worst.none'));
	}
	return { cards, groups, highlighted };
}

/** A card's rows: their names, chips, bars and shares. */
function assertRows(box, cards) {
	const list = cards[0].children[1];
	assert.equal(list.localName, 'ol');
	assert.equal(list.className, 'la-ngram-list');
	assert.equal(list.id, 'la-ngrams-sfb-list');
	assert.equal(cards[0].children.length, 2, 'no « Show more » for a short card');
	assert.equal(list.children.length, 2);
	const [button, other] = box.querySelectorAll('.la-ngram');
	assert.equal(button.parentNode.localName, 'li');
	assert.equal(button.parentNode.className, '');
	assert.equal(button.parentNode.children.length, 1, 'no words button without a lookup');
	assert.equal(button.localName, 'button');
	assert.equal(button.type, 'button');
	// The name holds the visible text, its words apart.
	assert.equal(button.textContent, 'a b  0.50 %');
	assert.equal(button.getAttribute('aria-label'), 'a b: 0.50 %');
	assert.equal(other.getAttribute('aria-label'), 'c a c: 0.13 %');
	const [chips, bar, value] = button.children;
	assert.equal(chips.localName, 'kbd');
	assert.equal(chips.className, 'la-ngram-keys');
	assert.deepStrictEqual(
		chips.children.map((c) => [c.localName, c.className, c.textContent]),
		[
			['kbd', 'la-ngram-chip', 'a'],
			['kbd', 'la-ngram-chip', 'b']
		]
	);
	assert.equal(chips.textContent, 'a b');
	assert.equal(bar.className, 'la-ngram-bar');
	assert.equal(bar.getAttribute('aria-hidden'), 'true');
	assert.equal(bar.style.getPropertyValue('--la-ngram-share'), '100%');
	assert.equal(other.children[1].style.getPropertyValue('--la-ngram-share'), '25%');
	assert.equal(value.localName, 'data');
	assert.equal(value.className, 'la-ngram-share');
	assert.equal(value.value, '0.5');
	assert.equal(value.textContent, '0.50 %');
	const flat = cards[1].querySelector('.la-ngram-bar');
	assert.equal(flat.style.getPropertyValue('--la-ngram-share'), '0%');
	return button;
}

/** Hover, focus and Escape. */
function assertHighlighting(button, groups, highlighted) {
	// Hover and focus show the keys; leaving, blur and Escape hide them.
	const after = (act) => {
		highlighted.length = 0;
		act();
		return highlighted;
	};
	const keys = groups.sfb[0].keys;
	assert.deepStrictEqual(
		after(() => button.fire('mouseenter')),
		[keys]
	);
	assert.deepStrictEqual(
		after(() => button.fire('mouseleave')),
		[null]
	);
	assert.deepStrictEqual(
		after(() => button.fire('focus')),
		[keys]
	);
	button.focus();
	assert.deepStrictEqual(
		after(() => button.fire('mouseleave')),
		[],
		'the pointer leaving a focused row keeps its keys shown'
	);
	assert.deepStrictEqual(
		after(() => button.fire('blur')),
		[null]
	);
	assert.deepStrictEqual(
		after(() => button.fire('keydown', { key: 'Enter' })),
		[]
	);
	assert.deepStrictEqual(
		after(() => button.fire('keydown', { key: 'Escape' })),
		[null]
	);
}

/** A box with an id and its own limit. */
function assertOwnLimit({ document, worst }) {
	// A box with an id names its cards by it; its own limit cuts the rows.
	const second = document.createElement('div');
	second.id = 'mine';
	worst.draw(second, { groups: { sfb: groupsOf(3) }, layout: LAYOUT, highlight() {}, limit: 2 });
	assert.equal(second.querySelector('h4').id, 'mine-sfb');
	assert.equal(second.querySelectorAll('.la-ngram').length, 2);
}

/** « Show more » unfolds a card and remembers it. */
function assertShowMore({ document, worst, box }) {
	// ===================================
	// ======= 3/ « Show more » ==========
	// ===================================

	const many = { sfb: groupsOf(11), sfs: groupsOf(8) };
	const options = { groups: many, layout: LAYOUT, highlight() {} };
	worst.draw(box, options);
	const rows = (event) => box.querySelectorAll(`.la-ngram-${event} .la-ngram`);
	const more = () => box.querySelectorAll('.la-ngram-more');
	assert.equal(rows('sfb').length, 8);
	assert.equal(rows('sfs').length, 8);
	assert.equal(more().length, 1, 'eight rows need no button');
	let toggle = more()[0];
	assert.equal(toggle.localName, 'button');
	assert.equal(toggle.type, 'button');
	assert.equal(toggle.parentNode, box.firstElementChild);
	assert.equal(toggle.textContent, word('worst.more', { count: 3 }));
	assert.equal(toggle.id, 'la-ngrams-sfb-list-more');
	assert.equal(toggle.dataset.event, 'sfb');
	assert.equal(toggle.getAttribute('aria-expanded'), 'false');
	assert.equal(toggle.getAttribute('aria-controls'), 'la-ngrams-sfb-list');
	toggle.click();
	assert.equal(rows('sfb').length, 11);
	assert.equal(document.activeElement, rows('sfb')[8], 'focus on the first row added');
	// Unfolded stays unfolded across the next analyses of the box, not of another.
	worst.draw(box, options);
	assert.equal(rows('sfb').length, 11);
	const elsewhere = document.createElement('div');
	worst.draw(elsewhere, options);
	assert.equal(elsewhere.querySelectorAll('.la-ngram').length, 16);
	toggle = more()[0];
	assert.equal(toggle.textContent, word('worst.fewer', { count: 3 }));
	assert.equal(toggle.getAttribute('aria-expanded'), 'true');
	toggle.click();
	assert.equal(rows('sfb').length, 8);
	assert.equal(document.activeElement, more()[0], 'focus back on the button');
	assert.equal(more()[0].getAttribute('aria-expanded'), 'false');
	worst.draw(box, options);
	assert.equal(rows('sfb').length, 8);
}

/** Focus stays on the unfolded card. */
function assertFocusOwnCard({ document, worst }) {
	// The focus goes to the unfolded card's own rows, whichever card it is.
	const lower = document.createElement('div');
	worst.draw(lower, {
		groups: { sfb: groupsOf(3), sfs: groupsOf(9) },
		layout: LAYOUT,
		highlight() {}
	});
	lower.querySelector('.la-ngram-more').click();
	assert.equal(document.activeElement, lower.querySelectorAll('.la-ngram-sfs .la-ngram')[8]);
}

/** « Corpus words » looks a row up once, on opening. */
function assertCorpusWords({ worst, box }) {
	// ====================================
	// ======= 4/ « Corpus words » ========
	// ====================================

	const asked = [];
	const lookup = (codes) => {
		asked.push(codes);
		return codes[1] === 'KeyB'
			? { words: [{ word: 'abba' }, { word: 'cab' }], occurrences: 7 }
			: { words: [], occurrences: 0 };
	};
	worst.draw(box, { groups: { sfb: groupsOf(2) }, layout: LAYOUT, highlight() {}, words: lookup });
	const [first, next] = box.querySelectorAll('.la-ngram-words');
	const paragraphs = box.querySelectorAll('.la-ngram-found');
	const item = first.parentNode;
	assert.deepStrictEqual(
		item.childNodes.map((node) => node.className ?? node.textContent),
		['la-ngram', ' ', 'la-ngram-words', 'la-muted la-ngram-found']
	);
	assert.equal(item.childNodes[1].textContent, ' ');
	assert.equal(first.type, 'button');
	assert.equal(first.textContent, word('trace.words'));
	assert.equal(first.getAttribute('aria-label'), word('trace.words_for', { keys: 'a b' }));
	assert.equal(first.getAttribute('aria-expanded'), 'false');
	assert.equal(first.getAttribute('aria-controls'), paragraphs[0].id);
	assert.match(paragraphs[0].id, /^la-ngram-words-/);
	assert.notEqual(paragraphs[0].id, paragraphs[1].id);
	assert.equal(paragraphs[0].hidden, true);
	assert.equal(asked.length, 0, 'the words are looked up on opening only');
	first.click();
	assert.equal(first.getAttribute('aria-expanded'), 'true');
	assert.equal(paragraphs[0].hidden, false);
	assert.equal(
		paragraphs[0].textContent,
		word('trace.words_found', { words: 'abba, cab', count: 7 })
	);
	first.click();
	assert.equal(first.getAttribute('aria-expanded'), 'false');
	assert.equal(paragraphs[0].hidden, true);
	first.click();
	assert.equal(paragraphs[0].hidden, false);
	assert.deepStrictEqual(asked, [['KeyA', 'KeyB']], 'looked up once');
	next.click();
	assert.equal(paragraphs[1].textContent, word('trace.words_none'));

	// Closing a row before anything was written looks nothing up.
	asked.length = 0;
	worst.draw(box, { groups: { sfb: groupsOf(1) }, layout: LAYOUT, highlight() {}, words: lookup });
	const only = box.querySelector('.la-ngram-words');
	only.setAttribute('aria-expanded', 'true');
	only.click();
	assert.equal(asked.length, 0);
}

/** The board's keys numbered in the group's order. */
function assertBoardKeys({ document, worst, marked, controllers }) {
	// =====================================
	// ======= 5/ The board's keys =========
	// =====================================

	let board = null;
	const highlight = worst.highlighter(() => board);
	highlight(['KeyA']);
	board = document.createElement('div');
	highlight(['KeyA']);
	assert.equal(marked.length, 0, 'no board, or a board never drawn, is left alone');
	controllers.add(board);
	highlight(['KeyA', 'KeyB', 'KeyA']);
	// A key typed twice keeps its first number.
	assert.deepStrictEqual(marked, [
		{
			container: board,
			marks: {
				KeyA: { classes: ['la-ngram-key'], badge: '1' },
				KeyB: { classes: ['la-ngram-key'], badge: '2' }
			}
		}
	]);
	highlight(null);
	assert.deepStrictEqual(marked[1], { container: board, marks: null });
	// No board found (the page redraws it) even where the drawing would take it.
	controllers.add(null);
	board = null;
	highlight(['KeyA']);
	assert.equal(marked.length, 2);
}

module.exports = async () => {
	const page = setup();
	const { worst, box } = page;
	assertKeyLabels(worst);
	const { cards, groups, highlighted } = drawCards(page);
	const button = assertRows(box, cards);
	assertHighlighting(button, groups, highlighted);
	assertOwnLimit(page);
	assertShowMore(page);
	assertFocusOwnCard(page);
	assertCorpusWords(page);
	assertBoardKeys(page);
};
