// tools/test/web-layout-editor-mutation/test-mutation-keyboard-map-marks.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Marks And Routes Behavior
 * DESCRIPTION:
 * What « My keyboard » draws over keyviz's keys (marks.js: the mark of each
 * kind, the warning, the numbers, the links and their arrows) and the exact way
 * a link takes between two keys (routes.js).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { modules, ORIGIN } = require('../lib/mutation-keyboard-map-page.cjs');
const { Document, tidy } = require('../lib/mutation-keyboard-map-dom.cjs');

const document = new Document('<html><body></body></html>');
const load = modules({ document });
const marks = load('KeyboardMapMarks');
const routes = load('KeyboardMapRoutes');
const plain = (value) => JSON.parse(JSON.stringify(value));
const KINDS = ['layer', 'remap', 'press', 'repeat', 'combination', 'shortcut'];

const geometryOf = (keys, family = 'row_staggered') => ({ family, keys });
const key = (id, x, y, more) => ({ id, x, y, ...more });

/** A drawn board holding one translated group per key. */
function boardOf(geometry) {
	const board = document.createElement('div');
	const svg = document.createElement('svg');
	svg.setAttribute('class', 'keyviz');
	for (const each of geometry.keys) {
		const group = document.createElement('g');
		group.setAttribute('data-key-id', each.id);
		const at = [ORIGIN.x + 3 + each.x * 60, ORIGIN.y + 3 + each.y * 60];
		group.setAttribute('transform', `translate(${at[0]} ${at[1]})`);
		svg.append(group);
	}
	board.append(svg);
	return board;
}

const draw = (board, geometry, what) =>
	marks.draw(board, geometry, { marks: new Map(), numbers: new Map(), warned: [], ...what });
const group = (board, id) => board.querySelector(`[data-key-id="${id}"]`);
const attributes = (node) =>
	Object.fromEntries([...node.attributes].map(([name, value]) => [name, tidy(value)]));
const tree = (node) => ({
	tag: node.tag,
	...attributes(node),
	...(node.children.length
		? { inside: node.children.map(tree) }
		: node.textContent
			? { text: node.textContent }
			: {})
});

test('every kind has a mark of its own shape, hidden from screen readers', () => {
	const shapes = KINDS.map((kind) => {
		const mark = marks.mark(kind);
		assert.deepEqual(attributes(mark), {
			viewBox: '0 0 12 12',
			class: `km-mark km-${kind}`,
			'aria-hidden': 'true'
		});
		assert.equal(mark.tag, 'svg');
		assert.equal(mark.children.length, 1);
		return mark.children[0].getAttribute('d');
	});
	for (const shape of shapes) assert.match(shape, /^M\d/);
	assert.equal(new Set(shapes).size, KINDS.length);
});

test('the marks of a key sit side by side under its label, centered', () => {
	const geometry = geometryOf([key('a', 0, 0), key('b', 1, 0, { w: 2 }), key('c', 3, 0)]);
	const board = boardOf(geometry);
	draw(board, geometry, {
		marks: new Map([
			['a', ['layer', 'press']],
			['b', ['shortcut']],
			['c', []],
			['z', ['remap']]
		])
	});
	const [drawn] = group(board, 'a').children;
	assert.equal(drawn.getAttribute('class'), 'km-over km-marks');
	assert.equal(drawn.getAttribute('aria-hidden'), 'true');
	assert.deepEqual(
		drawn.children.map(attributes).map((node) => [node.class, node.transform]),
		[
			['km-layer', 'translate(13.5 36) scale(1)'],
			['km-press', 'translate(28.5 36) scale(1)']
		]
	);
	assert.equal(
		drawn.children[0].getAttribute('d'),
		marks.mark('layer').children[0].getAttribute('d')
	);
	assert.equal(
		attributes(group(board, 'b').children[0].children[0]).transform,
		'translate(51 36) scale(1)'
	);
	assert.equal(group(board, 'c').children.length, 0, 'no kind, no mark');
});

test('a key with a conflict wears an exclamation in its top right corner', () => {
	const geometry = geometryOf([key('a', 0, 0)]);
	const board = boardOf(geometry);
	draw(board, geometry, { warned: ['a', 'z'] });
	assert.deepEqual(tree(group(board, 'a').children[0]), {
		tag: 'g',
		class: 'km-over km-warning',
		'aria-hidden': 'true',
		inside: [
			{ tag: 'path', d: 'M43.2 1.2l9 16.2h-18z' },
			{ tag: 'text', x: '43.2', y: '15.456', 'font-size': '12', 'text-anchor': 'middle', text: '!' }
		]
	});
});

test('the numbers of a key lie over the board, at its place', () => {
	const geometry = geometryOf([key('a', 0, 0), key('b', 1, 0)]);
	const board = boardOf(geometry);
	draw(board, geometry, {
		numbers: new Map([
			['b', [1, 2]],
			['z', [3]]
		])
	});
	const root = board.querySelector('svg.keyviz');
	assert.equal(root.children.length, 3, 'the numbers are added to the board, not to the key');
	const drawn = root.children[2];
	assert.equal(drawn.getAttribute('class'), 'km-over km-numbers');
	assert.equal(drawn.getAttribute('transform'), group(board, 'b').getAttribute('transform'));
	assert.deepEqual(drawn.children.map(tree), [
		{ tag: 'circle', cx: '18', cy: '40.8', r: '8.4' },
		{
			tag: 'text',
			x: '18',
			y: '40.8',
			'font-size': '11.4',
			'text-anchor': 'middle',
			'dominant-baseline': 'central',
			text: '1'
		},
		{ tag: 'circle', cx: '36', cy: '40.8', r: '8.4' },
		{
			tag: 'text',
			x: '36',
			y: '40.8',
			'font-size': '11.4',
			'text-anchor': 'middle',
			'dominant-baseline': 'central',
			text: '2'
		}
	]);
});

test('a key too narrow for all its numbers says that more follow', () => {
	const shown = (numbers, w) => {
		const geometry = geometryOf([key('a', 0, 0, { w })]);
		const board = boardOf(geometry);
		draw(board, geometry, { numbers: new Map([['a', numbers]]) });
		const drawn = board.querySelector('.km-numbers');
		return drawn
			.querySelectorAll('text')
			.map((node) => [node.textContent, tidy(node.getAttribute('x'))]);
	};
	assert.deepEqual(shown([1, 2, 3], 1), [
		['1', '9'],
		['2', '27'],
		['3', '45']
	]);
	assert.deepEqual(shown([1, 2, 3, 4], 1), [
		['1', '9'],
		['2', '27'],
		['…', '45']
	]);
	assert.deepEqual(shown([4], 0.3), [['4', '6']]);
	assert.deepEqual(shown([4, 5], 0.3), [['…', '6']], 'even the narrowest key holds one');
});

test('an ordered link ends in an arrow, another has none', () => {
	const geometry = geometryOf([key('a', 0, 0), key('b', 2, 2)], 'split_columnar');
	const board = boardOf(geometry);
	const way = 'M40 149.8L160 269.8';
	marks.link(board, geometry, [{ codes: ['a', 'b'], ordered: true }]);
	const root = board.querySelector('svg.keyviz');
	assert.equal(root.children.length, 3);
	assert.deepEqual(tree(root.children[2]), {
		tag: 'g',
		class: 'km-over km-links',
		'aria-hidden': 'true',
		inside: [
			{
				tag: 'g',
				inside: [
					{ tag: 'path', class: 'km-halo', d: way },
					{ tag: 'path', class: 'km-line', d: way },
					{ tag: 'path', class: 'km-head', d: 'M160 269.8L150.213 266.928L157.128 260.013z' }
				]
			}
		]
	});
	marks.link(board, geometry, [{ codes: ['a', 'b'], ordered: false }]);
	assert.equal(root.querySelectorAll('.km-links').length, 1, 'in place of the ones before');
	assert.deepEqual(
		root
			.querySelector('.km-links')
			.querySelectorAll('path')
			.map((node) => node.getAttribute('class')),
		['km-halo', 'km-line', 'km-gap']
	);
});

test('the arrow of a link along a row points the way of its last stretch', () => {
	const geometry = geometryOf([key('a', 0, 0), key('b', 2, 0)]);
	const board = boardOf(geometry);
	marks.link(board, geometry, [{ codes: ['a', 'b'], ordered: true }]);
	assert.equal(
		tidy(board.querySelector('.km-line').getAttribute('d')),
		'M40 149.8L40 160L160 160L160 149.8'
	);
	assert.equal(
		tidy(board.querySelector('.km-head').getAttribute('d')),
		'M160 149.8L164.89 158.751L155.11 158.751z'
	);
});

test('links lie under the numbers, and none is drawn for a key the board lacks', () => {
	const geometry = geometryOf(
		[key('r', 1, 1, { r: 10 }), key('a', 1, 1), key('b', 2, 1)],
		'split_columnar'
	);
	const board = boardOf(geometry);
	// A turned key's place says nothing of where the key units start.
	group(board, 'r').setAttribute('transform', 'translate(500 500)');
	draw(board, geometry, { numbers: new Map([['a', [1]]]) });
	const root = board.querySelector('svg.keyviz');
	marks.link(board, geometry, [
		{ codes: ['a', 'nowhere'], ordered: true },
		{ codes: ['a', 'b'], ordered: false }
	]);
	assert.deepEqual(
		root.children.map((node) => node.getAttribute('class')),
		[null, null, null, 'km-over km-links', 'km-over km-numbers']
	);
	assert.equal(root.querySelector('.km-links').children.length, 1);
	assert.equal(
		tidy(root.querySelector('.km-line').getAttribute('d')),
		'M100 209.8L160 209.8',
		'the places are read from an unturned key'
	);
	marks.link(board, geometry, [{ codes: ['a', 'nowhere'], ordered: true }]);
	assert.equal(root.querySelector('.km-links'), null);
});

// ====================================
// The way of a link (routes.js).

const KEYS = [
	key('e', 0, 2, { w: 1.75 }),
	key('f', 1.75, 2),
	key('a', 0, 0),
	key('b', 2, 0),
	key('tall', 4, 0, { h: 2 }),
	key('c', 0.25, 1),
	key('d', 1.25, 1),
	key('g', 2.25, 1, { w: 1.5 }),
	key('low', 3, 3),
	key('below', 0.5, 2),
	key('turned', 5, 0, { r: 5 })
];
const route = (codes, index, family) =>
	plain(routes.route(geometryOf(KEYS, family), codes, index)).map(({ x, y }) => [
		Number(tidy(x)),
		Number(tidy(y))
	]);
const along = (under, bottom = 0.83) => [
	[0.5, 0.83],
	[0.5, under],
	[2.5, under],
	[2.5, bottom]
];

test('a key the keyboard lacks gives no link', () => {
	const geometry = geometryOf(KEYS);
	assert.equal(routes.route(geometry, ['a', 'nowhere'], 0), null);
	assert.equal(routes.route(geometry, ['nowhere', 'a'], 0), null);
});

test('keys of one row are linked under it, each link in its own lane', () => {
	assert.deepEqual(route(['a', 'b'], 0), along(1));
	assert.deepEqual(route(['a', 'b'], 1), along(1.09));
	assert.deepEqual(route(['a', 'b'], 2), along(0.91));
	assert.deepEqual(route(['a', 'b'], 3), along(1.18));
	assert.deepEqual(route(['a', 'b'], 4), along(0.82));
	const tall = route(['a', 'tall'], 0);
	assert.deepEqual(tall, [
		[0.5, 0.83],
		[0.5, 2],
		[4.5, 2],
		[4.5, 1.83]
	]);
});

const DOWN = [
	[0.5, 0.83],
	[0.5, 1.09],
	[2.25, 1.09],
	[2.25, 2.09],
	[2.75, 2.09],
	[2.75, 3.09],
	[3.5, 3.09],
	[3.5, 3.17]
];

test('a wide key is left from its middle', () => {
	assert.deepEqual(route(['e', 'f'], 0), [
		[0.875, 2.83],
		[0.875, 3],
		[2.25, 3],
		[2.25, 2.83]
	]);
});

test('a key lower down is reached through the gaps of the rows between', () => {
	assert.deepEqual(route(['a', 'low'], 1), DOWN);
	assert.deepEqual(route(['low', 'a'], 1), [...DOWN].reverse());
});

test('a link between neighboring rows crosses none', () => {
	assert.deepEqual(route(['a', 'c'], 0), [
		[0.5, 0.83],
		[0.5, 1],
		[0.75, 1],
		[0.75, 1.17]
	]);
});

test('between two gaps as near, the left one is taken', () => {
	assert.deepEqual(route(['a', 'below'], 0), [
		[0.5, 0.83],
		[0.5, 1],
		[0.25, 1],
		[0.25, 2],
		[1, 2],
		[1, 2.17]
	]);
});

test('a curved or split keyboard links its keys straight', () => {
	const straight = [
		[0.5, 0.83],
		[3.5, 3.83]
	];
	assert.deepEqual(route(['a', 'low'], 1, 'split_columnar'), straight);
	assert.deepEqual(route(['turned', 'a'], 1), [
		[5.5, 0.83],
		[0.5, 0.83]
	]);
	assert.deepEqual(route(['a', 'turned'], 1), [
		[0.5, 0.83],
		[5.5, 0.83]
	]);
});
