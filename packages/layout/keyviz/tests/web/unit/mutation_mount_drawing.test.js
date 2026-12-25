// packages/layout/keyviz/tests/web/unit/mutation_mount_drawing.test.js

/**
 * How a mounted board is drawn again: only the keys that changed, the whole
 * board when the page altered it, always the same picture as a drawing from
 * nothing; and how texts are measured, in the page's own font.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { getGeometry, mountKeyviz, renderSvg, textEms } from '../../../src/web/index.js';
import { renderActionLegend, wordEms } from '../../../src/common/action_legend.js';
import {
	AZERTY,
	buttonOf,
	keyOf,
	openPage,
	send,
	settled,
	assertOther,
	assertSame
} from './mutation_dom.js';

const ISO = getGeometry('iso');

/** A board in a page, inside an element of the page. */
function mounted(t, config = {}, outer = {}) {
	const document = openPage(t);
	const container = document.createElement('div');
	for (const [name, value] of Object.entries(outer)) container.setAttribute(name, value);
	document.body.append(container);
	const board = mountKeyviz(container, { model: AZERTY, geometry: ISO, ...config });
	const root = board.element;
	const host = root.querySelector('.keyviz-board');
	return { document, board, root, host, svg: () => host.firstElementChild };
}

/** Markup as the page's parser writes it back. */
function parsed(markup) {
	const host = document.createElement('div');
	host.innerHTML = markup;
	return host.innerHTML;
}

/** Which keys two lists of elements do not share. */
const replaced = (before, after) =>
	after
		.filter((node, i) => node !== before[i] && node.hasAttribute('data-key-id'))
		.map((node) => node.getAttribute('data-key-id'));

/** What mounting this page's state from nothing draws. */
function fresh(config) {
	const { element } = mountKeyviz(document.createElement('div'), {
		model: AZERTY,
		geometry: ISO,
		...config
	});
	return element.querySelector('.keyviz-board').innerHTML.replace(/keyviz-\d+/g, 'keyviz-N');
}
const markup = (host) => host.innerHTML.replace(/keyviz-\d+/g, 'keyviz-N');

// ============================
// ===== Partial drawings =====
// ============================

test('an update draws again only the keys it changes', (t) => {
	const { board, host, svg } = mounted(t);
	const first = svg();
	const before = first.children;
	board.update({});
	assertSame(svg(), first);
	assert.deepEqual(replaced(before, svg().children), []);
	const options = { keys: { KeyQ: { caption: 'one' }, KeyW: { caption: 'two' } } };
	board.update({ options });
	assertSame(svg(), first);
	assert.deepEqual(replaced(before, svg().children), ['KeyQ', 'KeyW']);
	assert.equal(markup(host), fresh({ options }));
});

test('another frame draws the whole board', (t) => {
	const { board, host, svg } = mounted(t);
	const first = svg();
	const options = { name: 'Other' };
	board.update({ options });
	assertOther(svg(), first);
	assert.match(svg().getAttribute('aria-label'), /Other/);
	assert.equal(markup(host), fresh({ options }));
	const second = svg();
	const fewer = { ...options, keys: { KeyT: { hidden: true } } };
	board.update({ options: fewer });
	assertOther(svg(), second);
	assertSame(keyOf(host, 'KeyT'), null);
	assert.equal(markup(host), fresh({ options: fewer }));
});

for (const [change, alter] of [
	['a class', (key) => key.classList.add('page-mark')],
	['a text', (key) => (key.querySelector('text').firstChild.data = 'changed')],
	['an element', (key) => key.append(document.createElement('i'))]
])
	for (const delivered of [false, true])
		test(`a key the page altered (${change}, ${delivered ? 'before' : 'in'} this turn) is drawn again`, async (t) => {
			const { board, root, host, svg } = mounted(t);
			const before = markup(host);
			const nodes = svg().children;
			alter(keyOf(root, 'KeyW'));
			alter(keyOf(root, 'KeyQ'));
			assert.notEqual(markup(host), before);
			if (delivered) await settled();
			board.update({});
			assert.equal(markup(host), before);
			assert.deepEqual(replaced(nodes, svg().children), ['KeyQ', 'KeyW']);
			const settledNodes = svg().children;
			board.update({});
			assert.deepEqual(replaced(settledNodes, svg().children), [], 'and once only');
		});

test('a board the page altered outside its keys is drawn whole', async (t) => {
	const { board, host, svg } = mounted(t);
	const before = markup(host);
	for (const alter of [
		() => svg().setAttribute('aria-label', 'page'),
		() => svg().append(document.createElementNS(svg().namespaceURI, 'g')),
		() => host.replaceChildren(),
		() => (svg().querySelector('desc').firstChild.data = 'page')
	]) {
		alter();
		assert.notEqual(markup(host), before);
		await settled();
		board.update({});
		assert.equal(markup(host), before);
	}
});

test('a text changed then taken out of the board draws it whole', async (t) => {
	const { board, root, host } = mounted(t);
	const before = markup(host);
	const text = keyOf(root, 'KeyQ').querySelector('text').firstChild;
	text.data = 'changed';
	text.remove();
	await settled();
	board.update({});
	assert.equal(markup(host), before);
});

test('a board inside a key of another drawing is still drawn whole when it lost its shape', (t) => {
	const { board, host, svg } = mounted(t, {}, { 'data-key-id': 'outer' });
	const before = markup(host);
	host.replaceChildren();
	board.update({});
	assert.equal(markup(host), before);
	svg().append(document.createElementNS(svg().namespaceURI, 'g'));
	board.update({});
	assert.equal(markup(host), before);
	const options = { keys: { KeyT: { hidden: true } } };
	keyOf(host, 'KeyE').remove();
	board.update({ options });
	assert.equal(markup(host), fresh({ options }));
});

test('a drawing gives the focus back to the key that had it, and to no other', (t) => {
	const { document, board, root } = mounted(t);
	const keys = (caption) => ({ options: { keys: { KeyQ: { caption } } } });
	board.update({ focusKey: 'KeyQ' });
	assertSame(document.activeElement, document.body, 'the page had the focus');
	buttonOf(root, 'KeyQ').focus();
	const pressed = buttonOf(root, 'KeyQ');
	board.update(keys('new'));
	assertOther(buttonOf(root, 'KeyQ'), pressed);
	assertSame(document.activeElement, buttonOf(root, 'KeyQ'));
	assert.equal(root.querySelector('.keyviz-magnifier').hidden, false);
});

test('a focused key the drawing kept shows its magnifier again', (t) => {
	const { document, board, root } = mounted(t, { magnifier: false });
	const button = buttonOf(root, 'Backquote');
	button.focus();
	assert.equal(root.querySelector('.keyviz-magnifier').hidden, true);
	board.update({ magnifier: true });
	assertSame(document.activeElement, button);
	assert.equal(root.querySelector('.keyviz-magnifier').hidden, false);
});

// ====================
// ===== Measures =====
// ====================

// The ink of a text in 100 px: as unlike above and below, and as unlike by text, as real glyphs.
const INK = { ascent: 61, descent: 13 };
// A mark's ink is short and all above the middle: its bottom is above it too.
const MARK_INK = { ascent: 70, descent: -50 };
const MARKS = ['^', '¨'];
const inkOf = (text) => (MARKS.includes(text) ? MARK_INK : INK);
/** A font whose letters are all this wide, in hundredths of an em. */
const fontOf =
	(letter) =>
	({ text, baseline }) => ({
		ascent: inkOf(text).ascent + text.codePointAt(0) / 50 + (baseline === 'middle' ? 0 : 30),
		descent: inkOf(text).descent,
		width: letter * text.length
	});
const FAMILY = '"Page Font", sans-serif';

/** The board the renderer draws when it is given the ink and widths of this font. */
function expected(board, root, letter) {
	const font = fontOf(letter);
	const wide = (estimate) => (text) => Math.max(estimate(text), (letter * text.length) / 100);
	const svg = root.querySelector('svg');
	return parsed(
		renderSvg(board.view(), {
			id: svg.querySelector('desc').id.slice(0, -'-instructions'.length),
			look: root.dataset.look,
			focusId: 'Backquote',
			ink(text) {
				const { ascent, descent, width } = font({ text, baseline: 'middle' });
				return {
					centre: (ascent - descent) / 200,
					height: (ascent + descent) / 100,
					width: width / 100
				};
			},
			width: ({ kind, text }) => (kind === 'caption' ? wide(textEms)(text) : null),
			actionLegend: (action, box, unit, sign) =>
				renderActionLegend(action, box, unit, sign, wide(wordEms))
		})
	);
}

const WORDS = {
	keys: {
		KeyT: { action: { sign: '✂', words: 'Cut the line' } },
		Space: { caption: 'A long caption for a space bar' },
		KeyY: { caption: 'wide' }
	}
};

for (const look of ['contrast', 'classic'])
	for (const [font, letter] of [
		['wide', 140],
		['narrow', 10]
	])
		test(`the ${look} look places and fits texts on the ink of a ${font} font`, (t) => {
			const document = openPage(t);
			document.measure = fontOf(letter);
			document.computed = (_, name) => (name === '--keyviz-font' ? ` ${FAMILY} ` : '');
			const board = mountKeyviz(document.createElement('div'), {
				model: AZERTY,
				geometry: ISO,
				look,
				options: WORDS
			});
			const root = board.element;
			const marks = root.querySelectorAll('.keyviz-stack-mark').map((mark) => mark.textContent);
			assert.deepEqual(
				marks,
				look === 'classic' ? ['^', '¨'] : [],
				'the marks are told by their ink'
			);
			assert.equal(root.querySelector('.keyviz-board').innerHTML, expected(board, root, letter));
			const asked = document.measured;
			assert.ok(asked.every(({ baseline }) => baseline === 'middle'));
			const fonts = new Set(asked.map(({ font: used }) => used));
			const words = `600 100px ${FAMILY}`;
			const pairs = `500 100px ${FAMILY}`;
			assert.deepEqual([...fonts].sort(), look === 'classic' ? [pairs, words] : [words]);
		});

test('the font is the one of the root, and a text is measured once in each', (t) => {
	const document = openPage(t);
	let family = 'First';
	document.measure = fontOf(140);
	document.computed = (element, name) =>
		name === '--keyviz-font' && element.className === 'keyviz-root' ? family : '';
	const board = mountKeyviz(document.createElement('div'), {
		model: AZERTY,
		geometry: ISO,
		options: WORDS
	});
	const asked = document.measured.map(({ font, text }) => `${font} ${text}`);
	assert.ok(asked.includes('600 100px First wide'));
	assert.equal(new Set(asked).size, asked.length, 'no text is measured twice');
	board.update({});
	assert.equal(document.measured.length, asked.length);
	family = 'Second';
	board.update({});
	assert.equal(document.measured.length, asked.length * 2);
	assert.equal(document.measured.at(-1).font, '600 100px Second');
});

test('texts are measured again when a font has loaded, the focus kept', (t) => {
	const { document, board, root, host } = mounted(t, { options: WORDS });
	document.measure = fontOf(140);
	board.update({});
	const fallback = host.innerHTML;
	send(document.fonts, 'loadingdone');
	assert.notEqual(host.innerHTML, fallback);
	assert.equal(host.innerHTML, expected(board, root, 140));
	assertSame(document.activeElement, document.body, 'the page keeps the focus');
	buttonOf(root, 'Backquote').focus();
	send(document.fonts, 'loadingdone');
	assertSame(document.activeElement, buttonOf(root, 'Backquote'));
});

test('a font that loads under a press waits for the click', async (t) => {
	const { document, root, host } = mounted(t, { options: WORDS });
	const before = host.innerHTML;
	document.measure = fontOf(140);
	send(buttonOf(root, 'KeyQ'), 'pointerdown', { button: 0 });
	send(document.fonts, 'loadingdone');
	assert.equal(host.innerHTML, before);
	send(document, 'pointerup');
	await settled();
	assert.notEqual(host.innerHTML, before);
});
