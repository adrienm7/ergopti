// tools/test/test-mutation-site-lib-dom.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — Headings And Keys In Text
 * DESCRIPTION:
 * make-ids.js names the headings of a page; wrapKbdWithPunctuation.js keeps a
 * key and its punctuation on one line. Both run on a small DOM written here.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from './support/site-lib-loader.mjs';

const { makeIds } = await load('js/make-ids.js');
const { wrapKbdWithPunctuation } = await load('js/wrapKbdWithPunctuation.js');

/** The ids given to headings written as [tag, text, id?]. */
function ids(...written) {
	const headings = written.map(([tag, innerText, id = '']) => ({ tag, innerText, id }));
	makeIds({
		querySelectorAll(selector) {
			const tags = selector.split(',').map((tag) => tag.trim());
			return headings.filter((heading) => tags.includes(heading.tag));
		}
	});
	return headings.map((heading) => heading.id);
}

test('every heading level gets an id', () => {
	const tags = ['h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'h7'];
	assert.deepEqual(ids(...tags.map((tag) => [tag, tag])), tags);
	assert.deepEqual(ids(['p', 'text']), ['']);
});

test('an id is the text in lower case, plain letters and single hyphens', () => {
	const one = (text) => ids(['h1', text])[0];
	assert.equal(one('  Hello World  '), 'hello-world');
	assert.equal(one('a \t b'), 'a-b');
	assert.equal(one('ê é è à ù ê é è à ù'), 'e-e-e-a-u-e-e-e-a-u');
	assert.equal(one('A, b! (c) 42'), 'a-b-c-42');
	assert.equal(one('a - b -- c'), 'a-b-c');
	assert.equal(one('- ! a b ! -'), 'a-b');
});

test('a repeated id is numbered, an id already written is kept', () => {
	assert.deepEqual(ids(['h1', 'A'], ['h2', 'a'], ['h3', 'A']), ['a', 'a-1', 'a-2']);
	assert.deepEqual(ids(['h1', 'x', 'Kept Id'], ['h2', 'x', 'Kept Id']), ['Kept Id', 'Kept Id-1']);
});

const TEXT = 3;
const ELEMENT = 1;
globalThis.Node = { TEXT_NODE: TEXT, ELEMENT_NODE: ELEMENT };

/** A node of the small DOM. */
class Fake {
	constructor(nodeType, tag, value = null) {
		Object.assign(this, { nodeType, tag, nodeValue: value, childNodes: [], parentNode: null });
		this.className = '';
		if (nodeType === ELEMENT)
			this.classList = { contains: (name) => this.className.split(' ').includes(name) };
	}
	get firstChild() {
		return this.childNodes[0] ?? null;
	}
	sibling(step) {
		const list = this.parentNode?.childNodes;
		return list?.[list.indexOf(this) + step] ?? null;
	}
	get previousSibling() {
		return this.sibling(-1);
	}
	get nextSibling() {
		return this.sibling(1);
	}
	get textContent() {
		return this.nodeType === ELEMENT
			? this.childNodes.map((c) => c.textContent).join('')
			: this.nodeValue;
	}
	remove() {
		this.parentNode?.removeChild(this);
	}
	removeChild(child) {
		this.childNodes.splice(this.childNodes.indexOf(child), 1);
		child.parentNode = null;
	}
	appendChild(child) {
		child.remove();
		child.parentNode = this;
		this.childNodes.push(child);
	}
	insertBefore(child, before) {
		child.remove();
		child.parentNode = this;
		this.childNodes.splice(this.childNodes.indexOf(before), 0, child);
	}
	/** Every element below, in document order, matching `tag` or `tag.class`. */
	querySelectorAll(selector) {
		const wanted = selector.split(',').map((part) => part.trim().split('.'));
		const below = (node) => node.childNodes.flatMap((child) => [child, ...below(child)]);
		return below(this).filter((node) =>
			wanted.some(
				([tag, name]) => node.tag === tag && (!name || node.className.split(' ').includes(name))
			)
		);
	}
}

const text = (value) => new Fake(TEXT, '#text', value);
const element = (tag, ...children) => {
	const [name, className = ''] = tag.split('.');
	const node = new Fake(ELEMENT, name);
	node.className = className;
	for (const child of children) node.appendChild(typeof child === 'string' ? text(child) : child);
	return node;
};
globalThis.document = { createElement: (tag) => element(tag), createTextNode: text };

/** A tree as nested lists: a text is a string, an element [tag, ...children]. */
const tree = (node) =>
	node.nodeType === TEXT
		? node.nodeValue
		: [node.tag + (node.className && `.${node.className}`), ...node.childNodes.map(tree)];

/** The children of a paragraph after wrapping. */
function wrapped(...children) {
	const p = element('p', ...children);
	wrapKbdWithPunctuation(p);
	return tree(p).slice(1);
}

const kbd = () => element('kbd', 'K');
const K = ['kbd', 'K'];
const span = (...children) => ['span.nowrap', ...children];

test('keys, keyboard outputs and kbd-non are wrapped, other samples not', () => {
	for (const tag of ['kbd', 'samp.kbd-output', 'kbd-non'])
		assert.deepEqual(wrapped(element(tag, 'K'), '.'), [span([tag, 'K'], '.')], tag);
	assert.deepEqual(wrapped(element('samp', 'K'), '.'), [['samp', 'K'], '.']);
});

test('an opening parenthesis comes with the key', () => {
	assert.deepEqual(wrapped('see (', kbd()), ['see ', span('(', K)]);
	assert.deepEqual(wrapped('( ', kbd()), [span('( ', K)]);
	assert.deepEqual(wrapped('(', kbd(), ')'), [span('(', K), ')']);
	assert.deepEqual(wrapped('(x', kbd()), ['(x', K]);
});

test('the punctuation that follows comes with the key', () => {
	for (const mark of ['.', ',', ';', ':', '!', '?', '…', ')'])
		assert.deepEqual(wrapped(kbd(), `${mark} then`), [span(K, mark), ' then'], mark);
	assert.deepEqual(wrapped(kbd(), ' ?!) x'), [span(K, ' ?!)'), ' x']);
	assert.deepEqual(wrapped(kbd(), '.'), [span(K, '.')]);
	assert.deepEqual(wrapped(kbd(), 'a.'), [K, 'a.']);
	assert.deepEqual(wrapped('a ', kbd(), ' b'), ['a ', K, ' b']);
});

test('an element holding one mark comes whole', () => {
	for (const mark of ['.', ' !', '…', ')'])
		assert.deepEqual(wrapped(kbd(), element('em', mark)), [span(K, ['em', mark])], mark);
});

test('the marks that open a following element are taken from it', () => {
	assert.deepEqual(wrapped(kbd(), element('em', '.x')), [span(K, '.'), ['em', 'x']]);
	assert.deepEqual(wrapped(kbd(), element('em', ' .. ')), [span(K, ' ..'), ['em', ' ']]);
	assert.deepEqual(wrapped(kbd(), element('em', '..')), [span(K, '..'), ['em']]);
});

test('an element that does not start with a mark stays as it is', () => {
	for (const content of [['a.'], [], [element('b', '.x')]]) {
		const written = tree(element('em', ...content));
		const rebuilt = element('em', ...content);
		assert.deepEqual(wrapped(kbd(), rebuilt), [K, written]);
	}
});

test('an element before the key and a comment after it are not text', () => {
	assert.deepEqual(wrapped(element('b', '('), kbd()), [['b', '('], K]);
	const comment = new Fake(8, '#comment', '.');
	const p = element('p', kbd(), comment);
	wrapKbdWithPunctuation(p);
	assert.equal(p.childNodes[0].tag, 'kbd');
	const before = new Fake(8, '#comment', '(');
	const q = element('p', before, kbd());
	wrapKbdWithPunctuation(q);
	assert.equal(q.childNodes[1].tag, 'kbd');
});

test('a key already wrapped, or without a parent, is left alone', () => {
	assert.deepEqual(wrapped(element('span.nowrap', kbd(), '.')), [span(K, '.')]);
	const p = element('p', kbd(), '.');
	wrapKbdWithPunctuation(p);
	wrapKbdWithPunctuation(p);
	assert.deepEqual(tree(p), ['p', span(K, '.')]);
	const orphan = kbd();
	wrapKbdWithPunctuation({ querySelectorAll: () => [null, orphan] });
	assert.equal(orphan.parentNode, null);
});

test('a key directly under a fragment, which has no classes, is wrapped', () => {
	const fragment = element('fragment', kbd(), '.');
	delete fragment.classList;
	wrapKbdWithPunctuation(fragment);
	assert.deepEqual(tree(fragment), ['fragment', span(K, '.')]);
});

test('without a root the whole document is read', () => {
	const body = element('body', kbd(), '.');
	const previous = globalThis.document;
	globalThis.document = { ...previous, querySelectorAll: (s) => body.querySelectorAll(s) };
	wrapKbdWithPunctuation();
	globalThis.document = previous;
	assert.deepEqual(tree(body), ['body', span(K, '.')]);
});

await run('test-mutation-site-lib-dom');
