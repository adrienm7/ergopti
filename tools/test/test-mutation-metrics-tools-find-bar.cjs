// tools/test/test-mutation-metrics-tools-find-bar.cjs

/**
 * ==============================================================================
 * MODULE: Find in Page Test
 * DESCRIPTION:
 * The search over the words on screen: which words are marked and how the page
 * reads afterwards, the « i / n » counter, moving forwards and backwards, a new
 * query, a table redrawn under the marks, and closing the bar.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { createClassList } = require('./support/class-list.cjs');

// ============================================
// ======= 1/ The part of a DOM it uses =======
// ============================================

class Text {
	constructor(text) {
		this.textContent = text;
		this.parentNode = null;
	}
	get parentElement() {
		return this.parentNode;
	}
}

class Element {
	constructor(tag, id = '', children = []) {
		this.tagName = tag.toUpperCase();
		this.id = id;
		this.parentNode = null;
		this.childNodes = [];
		this.style = {};
		this.classList = createClassList();
		this.log = [];
		this.value = '';
		children.forEach((child) =>
			this.appendChild(typeof child === 'string' ? new Text(child) : child)
		);
	}
	get parentElement() {
		return this.parentNode;
	}
	set className(value) {
		this.classList = createClassList(value);
	}
	get textContent() {
		return this.childNodes.map((child) => child.textContent).join('');
	}
	set textContent(value) {
		this.childNodes = [];
		this.appendChild(new Text(value));
	}
	appendChild(child) {
		if (child.tagName === '#FRAGMENT') {
			child.childNodes.slice().forEach((part) => this.appendChild(part));
			return child;
		}
		child.parentNode = this;
		this.childNodes.push(child);
		return child;
	}
	replaceChild(next, old) {
		const parts = next.tagName === '#FRAGMENT' ? next.childNodes : [next];
		parts.forEach((part) => (part.parentNode = this));
		this.childNodes.splice(this.childNodes.indexOf(old), 1, ...parts);
		old.parentNode = null;
	}
	normalize() {
		const merged = [];
		for (const child of this.childNodes) {
			const last = merged[merged.length - 1];
			if (child instanceof Text && last instanceof Text) last.textContent += child.textContent;
			else if (!(child instanceof Text) || child.textContent) merged.push(child);
		}
		this.childNodes = merged;
	}
	closest(selector) {
		for (let node = this; node; node = node.parentNode) if (`#${node.id}` === selector) return node;
		return null;
	}
	focus() {
		this.log.push('focus');
	}
	select() {
		this.log.push('select');
	}
	scrollIntoView(options) {
		this.log.push(options);
	}
}

const descendants = (root) =>
	root.childNodes.flatMap((child) =>
		child instanceof Text ? [child] : [child, ...descendants(child)]
	);

/** The real module over a page with the find bar and `content`. */
function load(content, { bar = true, input = true, status = true } = {}) {
	const parts = {
		input: new Element('input', 'find_input', ['needle in the box']),
		status: new Element('output', 'find_status', [])
	};
	const findBar = new Element('search', 'find_bar', [
		new Element('label', '', ['needle label']),
		...(input ? [parts.input] : []),
		...(status ? [parts.status] : [])
	]);
	findBar.style.display = 'none';
	const body = new Element('body', '', [...content, ...(bar ? [findBar] : [])]);
	const document = {
		body,
		getElementById: (id) => descendants(body).find((node) => node.id === id) ?? null,
		createTextNode: (text) => new Text(text),
		createElement: (tag) => new Element(tag),
		createDocumentFragment: () => new Element('#fragment'),
		querySelectorAll(selector) {
			assert.equal(selector, 'mark.find-highlight');
			return descendants(body).filter(
				(node) => node.tagName === 'MARK' && node.classList.contains('find-highlight')
			);
		},
		contains: (node) => descendants(body).includes(node),
		createTreeWalker(root, what, filter) {
			assert.equal(what, 4, 'text nodes only');
			const nodes = descendants(root).filter(
				(node) => node instanceof Text && filter.acceptNode(node) === 1
			);
			return { nextNode: () => nodes.shift() ?? null };
		}
	};
	const context = vm.createContext({
		document,
		NodeFilter: { SHOW_TEXT: 4, FILTER_ACCEPT: 1, FILTER_REJECT: 2 },
		_t: (key) => `<${key}>`
	});
	vm.runInContext(fs.readFileSync(shared('ui', 'metrics_typing', 'find_bar.js'), 'utf8'), context);
	const marks = () => document.querySelectorAll('mark.find-highlight');
	return {
		body,
		findBar,
		...parts,
		marks,
		marked: () => marks().map((mark) => mark.textContent),
		current: () =>
			marks()
				.map((mark, index) => (mark.classList.contains('find-highlight-current') ? index : -1))
				.filter((index) => index >= 0),
		status_text: () => parts.status.textContent.replace(/\u202F/g, '_'),
		not_found: () => parts.status.classList.contains('find-not-found'),
		find(query, forward = true) {
			parts.input.value = query;
			context.find_in_page(forward);
		},
		show: () => context.show_find_bar(),
		search: () => context.find_in_page(true),
		close: () => context.close_find_bar()
	};
}

const paragraph = (...children) => new Element('p', '', children);

// ===================================================
// ======= 2/ Opening, finding and moving ============
// ===================================================

{
	const first = paragraph('Needle, then needle again');
	const second = paragraph('NEEDLE');
	const page = load([first, second]);
	page.show();
	assert.equal(page.findBar.style.display, 'flex');
	assert.deepEqual(page.input.log, ['focus', 'select'], 'typing replaces the old query');

	page.find('needle');
	assert.deepEqual(page.marked(), ['Needle', 'needle', 'NEEDLE'], 'any case, as written');
	assert.equal(first.textContent, 'Needle, then needle again', 'the sentence reads the same');
	assert.equal(page.status_text(), '1_/_3');
	assert.equal(page.status.textContent, '1\u202F/\u202F3');
	assert.equal(page.not_found(), false);
	assert.deepEqual(page.current(), [0]);
	assert.deepEqual(JSON.parse(JSON.stringify(page.marks()[0].log)), [
		{ behavior: 'smooth', block: 'center', inline: 'nearest' }
	]);
	const scanned = page.marks()[0];

	page.find('NEEDLE');
	assert.equal(page.marks()[0], scanned, 'the same query does not scan again');
	assert.equal(page.status_text(), '2_/_3');
	assert.deepEqual(page.current(), [1]);
	page.find('needle');
	page.find('needle');
	assert.equal(page.status_text(), '1_/_3', 'after the last comes the first');
	page.find('needle', false);
	assert.equal(page.status_text(), '3_/_3', 'before the first comes the last');
	page.find('needle', false);
	assert.equal(page.status_text(), '2_/_3');
	assert.deepEqual(page.current(), [1]);

	page.find('again');
	assert.deepEqual(page.marked(), ['again'], 'a new query drops the old marks');
	assert.equal(page.status_text(), '1_/_1');
	assert.deepEqual(
		first.childNodes.map((node) => node.textContent),
		['Needle, then needle ', 'again'],
		'the text a removed mark split is one piece again'
	);

	page.close();
	assert.equal(page.findBar.style.display, 'none');
	assert.deepEqual(page.marked(), []);
	assert.equal(page.status_text(), '');
	assert.equal(first.childNodes.length, 1);
	assert.equal(first.textContent, 'Needle, then needle again');
	page.find('again');
	assert.equal(page.status_text(), '1_/_1', 'the same query scans again after closing');
}

// A first search backwards starts from the last match.
{
	const page = load([paragraph('a b a b a')]);
	page.find('a', false);
	assert.equal(page.status_text(), '3_/_3');
	assert.deepEqual(page.current(), [2]);
}

// Matches do not overlap, and may end or start the text.
{
	const text = paragraph('aaaaa');
	const page = load([text]);
	page.find('aa');
	assert.deepEqual(page.marked(), ['aa', 'aa']);
	assert.deepEqual(
		text.childNodes.map((node) => node.textContent),
		['aa', 'aa', 'a'],
		'no empty piece between or before the marks'
	);
	page.find('aaaaa');
	assert.deepEqual(
		text.childNodes.map((node) => node.textContent),
		['aaaaa'],
		'a match of the whole text leaves nothing around it'
	);
}

// ===================================================
// ======= 3/ Nothing found, nothing typed ===========
// ===================================================

{
	const text = paragraph('nothing to see');
	const page = load([text]);
	page.find('zebra');
	assert.equal(page.status_text(), '<ui_typing.not_found>');
	assert.equal(page.not_found(), true);
	page.find('zebra', false);
	assert.equal(page.status_text(), '<ui_typing.not_found>');

	// A card drawn after an empty search is found by the same query.
	page.body.appendChild(paragraph('a zebra and a zebra'));
	page.find('zebra', false);
	assert.equal(page.status_text(), '2_/_2');
	assert.equal(page.not_found(), false);
	assert.deepEqual(page.current(), [1]);

	page.find('');
	assert.deepEqual(page.marked(), [], 'an emptied field removes the marks');
	assert.equal(page.status_text(), '');
	page.find('zebra');
	assert.equal(page.status_text(), '1_/_2', 'and the next search starts over');

	page.find('nowhere');
	assert.equal(page.not_found(), true);
	page.find('');
	assert.equal(page.not_found(), false, 'no red on an empty field');
	page.find('nowhere');
	page.close();
	assert.equal(page.not_found(), false, 'nor on a closed bar');
}

// A word that does not match is left alone, so a selection on it survives.
{
	const other = paragraph('left alone');
	const page = load([other, paragraph('found')]);
	const node = other.childNodes[0];
	page.find('found');
	assert.equal(other.childNodes[0], node);
}

// ===================================================
// ======= 4/ A table redrawn under the marks ========
// ===================================================

{
	const table = paragraph('key one');
	const page = load([table, paragraph('key two')]);
	page.find('key');
	table.textContent = 'key redrawn';
	page.find('key');
	assert.deepEqual(page.marked(), ['key', 'key'], 'the new rows are marked');
	assert.equal(page.status_text(), '1_/_2', 'from the first match');
	assert.deepEqual(page.current(), [0]);

	table.textContent = 'key again';
	page.find('key', false);
	assert.equal(page.status_text(), '2_/_2', 'from the last when going back');

	// Only the match on screen is checked: a redraw elsewhere is kept.
	page.find('key');
	assert.equal(page.status_text(), '1_/_2');
}
{
	const table = paragraph('gone');
	const page = load([table]);
	page.find('gone');
	table.textContent = 'something else';
	page.find('gone');
	assert.equal(page.status_text(), '<ui_typing.not_found>', 'the word left the table');
	assert.equal(page.not_found(), true);
	table.textContent = 'gone and back';
	page.find('gone');
	assert.equal(page.status_text(), '1_/_1');
}

// Only a later match is redrawn: the next one asked for must be on the page.
{
	const first = paragraph('one key');
	const second = paragraph('two key');
	const page = load([first, second]);
	page.find('key');
	page.body.replaceChild(paragraph('new key'), second);
	page.find('key');
	assert.deepEqual(page.current(), [1], 'the redrawn match is highlighted');
	assert.equal(page.status_text(), '2_/_2');
}

// ===================================================
// ======= 5/ What is never marked ===================
// ===================================================

{
	const hidden = ['script', 'style', 'textarea', 'canvas'].map(
		(tag) => new Element(tag, '', ['needle'])
	);
	const modal = new Element('div', 'app_modal', [paragraph('needle in the filter')]);
	const shown = new Element('div', 'card', [paragraph('needle shown')]);
	const page = load([...hidden, modal, shown]);
	page.find('needle');
	assert.deepEqual(page.marked(), ['needle']);
	assert.equal(page.marks()[0].closest('#card'), shown);
	assert.equal(page.status_text(), '1_/_1', 'the find bar never counts itself');
}

// ===================================================
// ======= 6/ Letters that grow in lower case ========
// ===================================================

{
	const text = paragraph('İo İstanbul');
	const page = load([text]);
	page.find('stan');
	assert.deepEqual(page.marked(), ['stan'], 'the mark sits on the letters typed');
	assert.equal(text.textContent, 'İo İstanbul');
	page.find('i\u0307s');
	assert.deepEqual(page.marked(), ['İs']);
	page.find('o i');
	assert.deepEqual(page.marked(), ['o İ']);
	page.find('l');
	assert.deepEqual(page.marked(), ['l'], 'the last letter of the text');
	assert.equal(text.textContent, 'İo İstanbul');
}

// ===================================================
// ======= 7/ A page without part of the bar =========
// ===================================================

{
	const none = load([paragraph('word')], { bar: false });
	none.show();
	none.close();
	const noInput = load([], { input: false });
	noInput.show();
	assert.equal(noInput.findBar.style.display, 'flex');
	const noStatus = load([paragraph('word')], { status: false });
	noStatus.find('word');
	assert.deepEqual(noStatus.current(), [0]);
}

// The same word asked again moves the highlight without redrawing its mark, even
// when it is the only one: a selection made on it survives.
{
	const page = load([paragraph('one needle')]);
	page.find('needle');
	const mark = page.marks()[0];
	page.find('needle');
	assert.equal(page.marks()[0], mark);
	assert.deepEqual(page.current(), [0]);
}

// Only the match asked for next was redrawn, among three: it is the one shown.
{
	const middle = paragraph('two key');
	const page = load([paragraph('one key'), middle, paragraph('three key')]);
	page.find('key');
	page.body.replaceChild(paragraph('new key'), middle);
	page.find('key');
	assert.deepEqual(page.current(), [1]);
	assert.equal(page.status_text(), '2_/_3');
}

// A bar without its field searches for nothing.
{
	const page = load([paragraph('mutated words')], { input: false });
	page.search();
	assert.deepEqual(page.marked(), []);
	assert.equal(page.status_text(), '');
}

console.log('[OK] find in page: marks, counter, redraws and closing.');
