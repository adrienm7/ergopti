// tools/test/mutation/tools/site-seo/html.test.js

/**
 * ==============================================================================
 * MODULE: Prerendered HTML Reader Mutation Suite
 * DESCRIPTION:
 * Pins the tokenizer and tree builder: entities, escaping, attribute forms,
 * comments, raw text, void elements, recovery and the text readers, as exact
 * trees and strings.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	decodeEntities,
	escapeHtml,
	findAll,
	findFirst,
	isHidden,
	parseHtml,
	textContent
} from '../../../../site-seo/lib/html.js';

/**
 * A tree without parent links: strings are text, arrays are [tag, attrs, ...children].
 * @param {object} node A parsed node.
 * @returns {unknown}
 */
function shape(node) {
	if (node.type === 'text') return node.text;
	return [node.tag, node.attrs, ...node.children.map(shape)];
}

/**
 * The children of a parsed document, as shapes.
 * @param {string} html The source.
 * @returns {unknown[]}
 */
const tree = (html) => parseHtml(html).children.map(shape);

test('every named entity and both numeric forms decode', () => {
	const named = [
		['amp', '&'],
		['lt', '<'],
		['gt', '>'],
		['quot', '"'],
		['apos', "'"],
		['nbsp', '\u00a0'],
		['rsquo', '\u2019'],
		['lsquo', '\u2018'],
		['rdquo', '\u201d'],
		['ldquo', '\u201c'],
		['laquo', '\u00ab'],
		['raquo', '\u00bb'],
		['hellip', '\u2026'],
		['mdash', '\u2014'],
		['ndash', '\u2013'],
		['copy', '\u00a9'],
		['eacute', '\u00e9'],
		['egrave', '\u00e8'],
		['agrave', '\u00e0'],
		['ccedil', '\u00e7']
	];
	for (const [name, value] of named) {
		assert.equal(decodeEntities(`a&${name};b`), `a${value}b`, name);
		assert.equal(decodeEntities(`&${name.toUpperCase()};`), value, name);
	}
	assert.equal(decodeEntities('&#65;&#x41;&#X4a;&#233;'), 'AAJé');
	assert.equal(decodeEntities('&#x10ffff;'), '\u{10ffff}');
	assert.equal(decodeEntities('&#1114111;'), '\u{10ffff}');
	for (const kept of [
		'&#x110000;',
		'&#1114112;',
		'&nope;',
		'&;',
		'& amp;',
		'&amp',
		'&#;',
		'&#xg;',
		'&1a;'
	])
		assert.equal(decodeEntities(kept), kept);
	assert.equal(decodeEntities(`&#${'9'.repeat(400)};`), `&#${'9'.repeat(400)};`);
	assert.equal(decodeEntities('&amp;lt;'), '&lt;');
});

test('escapeHtml escapes the four specials, every time', () => {
	assert.equal(escapeHtml('a&&<<>>""\''), "a&amp;&amp;&lt;&lt;&gt;&gt;&quot;&quot;'");
	assert.equal(escapeHtml(5), '5');
});

test('elements, attributes and text build a tree with parents', () => {
	const root = parseHtml(
		`<Div ID="a" class='b &amp; c' data-x=d&lt;e hidden ID="z">t &amp; u<p>v</p></DIV>w`
	);
	assert.deepEqual(shape(root), [
		'#root',
		{},
		['div', { id: 'a', class: 'b & c', 'data-x': 'd<e', hidden: '' }, 't & u', ['p', {}, 'v']],
		'w'
	]);
	assert.equal(root.type, 'root');
	assert.equal(root.parent, null);
	const [div, tail] = root.children;
	assert.equal(div.type, 'element');
	assert.equal(div.parent, root);
	assert.equal(tail.parent, root);
	assert.equal(div.children[0].parent, div);
	assert.equal(div.children[1].parent, div);
	assert.equal(root.children.length, 2);
});

test('attribute spacing, quoting and empty values', () => {
	assert.deepEqual(tree('<a b = "1"\n c= \'2\' d =3 e="" f=\'\' g></a>'), [
		['a', { b: '1', c: '2', d: '3', e: '', f: '', g: '' }]
	]);
	assert.deepEqual(tree('<a x="<>\'" y=\'"\'></a>'), [['a', { x: "<>'", y: '"' }]]);
});

test('comments, doctype and instructions are dropped', () => {
	assert.deepEqual(tree('<!DOCTYPE html><?xml v?>a<!-- <b> > -->c'), ['a', 'c']);
	assert.deepEqual(tree('a<!-->x-->b'), ['a', 'b']);
	assert.deepEqual(tree('a<!-- open'), ['a']);
	assert.deepEqual(tree('a<!x'), ['a']);
	assert.deepEqual(tree('a<?x'), ['a']);
	assert.deepEqual(tree('<!-->a'), []);
	assert.deepEqual(tree('<!--x-->y'), ['y']);
});

test('void and self-closing elements take no children', () => {
	const voids = 'area base br col embed hr img input link meta param source track wbr'.split(' ');
	for (const tag of voids) assert.deepEqual(tree(`<${tag}>x`), [[tag, {}], 'x'], tag);
	assert.deepEqual(tree('<x />y<z/>w'), [['x', {}], 'y', ['z', {}], 'w']);
	assert.deepEqual(tree('<IMG a=1 >y'), [['img', { a: '1' }], 'y']);
});

test('end tags recover like a browser', () => {
	assert.deepEqual(tree('<a><b><c>x</a>y'), [['a', {}, ['b', {}, ['c', {}, 'x']]], 'y']);
	assert.deepEqual(tree('<a></zz>x</a >y'), [['a', {}, 'x'], 'y']);
	// The nearest open ancestor closes, not the first
	assert.deepEqual(tree('<a><a>x</a>y</a>z'), [['a', {}, ['a', {}, 'x'], 'y'], 'z']);
	assert.deepEqual(tree('<A:b-1></a:B-1>t'), [['a:b-1', {}], 't']);
	// An end tag naming the root itself closes nothing
	assert.deepEqual(tree('<p></p></p>x'), [['p', {}], 'x']);
});

test('a lone < is text', () => {
	assert.deepEqual(tree('1 < 2'), ['1 ', '<', ' 2']);
	assert.deepEqual(tree('< <b>x'), ['<', ' ', ['b', {}, 'x']]);
	assert.deepEqual(tree('<'), ['<']);
	assert.deepEqual(tree('</ a>'), ['<', '/ a>']);
	assert.deepEqual(tree('<a b="x>'), ['<', 'a b="x>']);
	assert.deepEqual(tree('< a>'), ['<', ' a>']);
});

test('raw text elements keep their content', () => {
	assert.deepEqual(tree('<script a=1>if (a<b) "&amp;<p>"</SCRIPT >z'), [
		['script', { a: '1' }, 'if (a<b) "&amp;<p>"'],
		'z'
	]);
	assert.deepEqual(tree('<style>&gt;<b></style>'), [['style', {}, '&gt;<b>']]);
	assert.deepEqual(tree('<title>a &amp; <b></title>'), [['title', {}, 'a & <b>']]);
	assert.deepEqual(tree('<textarea>&lt;<b></textarea>'), [['textarea', {}, '<<b>']]);
	assert.deepEqual(tree('<script></script>x'), [['script', {}], 'x']);
	assert.deepEqual(tree('<script>a<b>'), [['script', {}, 'a<b>']]);
	assert.deepEqual(tree('<script>a</script'), [['script', {}, 'a']]);
	const root = parseHtml('<title>t</title>');
	assert.equal(root.children[0].children[0].parent, root.children[0]);
	assert.equal(root.children[0].children[0].type, 'text');
});

test('a tag longer than the end-tag window is not an end tag', () => {
	const long = `a${'b'.repeat(250)}`;
	assert.deepEqual(tree(`<x></${long}>`)[0].slice(2), ['<', `/${long}>`]);
});

test('findAll walks elements in document order, findFirst takes the first', () => {
	const root = parseHtml('<a><b id="1">t<c></c></b></a><b id="2"></b>');
	assert.deepEqual(
		findAll(root).map((node) => node.tag),
		['a', 'b', 'c', 'b']
	);
	assert.deepEqual(
		findAll(root, (node) => node.tag === 'b').map((node) => node.attrs.id),
		['1', '2']
	);
	assert.equal(findFirst(root, 'b').attrs.id, '1');
	assert.equal(findFirst(root, 'zz'), null);
});

test('textContent joins, collapses and can skip what is not read', () => {
	const root = parseHtml('<div>  a\n\t b <i>c</i><i></i>d  </div>');
	assert.equal(textContent(root), 'a b c d');
	assert.equal(textContent({ type: 'text', text: '  x \n y ' }), 'x y');
	for (const tag of ['script', 'style', 'template', 'noscript', 'svg', 'head']) {
		const hidden = parseHtml(`<p>a<${tag}>no</${tag}>b</p>`);
		assert.equal(textContent(hidden, { visibleOnly: true }), 'a b', tag);
		assert.equal(textContent(hidden), 'a no b', tag);
		assert.equal(textContent(hidden, {}), 'a no b', tag);
	}
	const marked = parseHtml(
		'<p><i hidden>h</i><i aria-hidden="true">g</i><i aria-hidden="false">f</i></p>'
	);
	assert.equal(textContent(marked, { visibleOnly: true }), 'f');
	assert.equal(textContent(marked), 'h g f');
});

test('isHidden reads hidden and aria-hidden', () => {
	assert.equal(isHidden({ attrs: {} }), false);
	assert.equal(isHidden({ attrs: { hidden: '' } }), true);
	assert.equal(isHidden({ attrs: { 'aria-hidden': 'true' } }), true);
	assert.equal(isHidden({ attrs: { 'aria-hidden': 'false' } }), false);
});

test('an empty raw element holds no text node', () => {
	const [script] = parseHtml('<script></script>').children;
	assert.deepEqual(script.children, []);
});
