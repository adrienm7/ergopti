// tools/test/support/action-picker-dom.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker DOM
 * DESCRIPTION:
 * The elements the picker page runs over outside a browser: a tree with
 * classes, attributes, a few selectors, focus that leaves a removed node, and
 * events that bubble to the document.
 * ==============================================================================
 */

'use strict';

const VOID_TAGS = new Set(['meta', 'link', 'input', 'br', 'img']);

// ============================================================
// 1/ Elements
// ============================================================

/** Whether an element matches one simple selector: tag, .class and [name="v"]. */
function matches(element, selector) {
	const parts = selector.match(/^([a-z0-9]*)((?:\.[\w-]+)*)((?:\[[\w-]+="[^"]*"\])*)$/);
	if (!parts) return false;
	const [, tag, classes, attributes] = parts;
	if (!tag && !classes && !attributes) return false;
	if (tag && element.tagName.toLowerCase() !== tag) return false;
	for (const name of classes.split('.').filter(Boolean))
		if (!element.classList.contains(name)) return false;
	for (const [, name, value] of attributes.matchAll(/\[([\w-]+)="([^"]*)"\]/g)) {
		const actual = name.startsWith('data-')
			? element.dataset[name.slice(5)]
			: element.attributes[name];
		if (actual !== value) return false;
	}
	return true;
}

/** A DOM element with just what the page script touches. */
class FakeElement {
	constructor(tag, id, document) {
		this.tagName = tag.toUpperCase();
		this.id = id || '';
		this.ownerDocument = document;
		this.parent = null;
		this.children = [];
		this.listeners = {};
		this.attributes = {};
		this.dataset = {};
		this.style = {};
		this.hidden = false;
		this.value = '';
		this.placeholder = '';
		this.title = '';
		this.type_ = '';
		this.scrolls = [];
		this._text = '';
		this._classes = new Set();
		this.classList = {
			add: (name) => this._classes.add(name),
			remove: (name) => this._classes.delete(name),
			contains: (name) => this._classes.has(name)
		};
	}
	set className(value) {
		this._classes = new Set(String(value).split(/\s+/).filter(Boolean));
	}
	get className() {
		return [...this._classes].join(' ');
	}
	set textContent(value) {
		this.children = [];
		this._text = String(value);
	}
	get textContent() {
		return this._text + this.children.map((child) => child.textContent).join('');
	}
	set innerHTML(value) {
		if (value !== '') throw new Error('the page only empties elements');
		this.replaceChildren();
		this._text = '';
	}
	appendChild(child) {
		child.parent = this;
		this.children.push(child);
		return child;
	}
	append(...children) {
		for (const child of children) this.appendChild(child);
	}
	replaceChildren() {
		const document = this.ownerDocument;
		if (this.children.some((child) => child.contains(document.activeElement)))
			document.activeElement = document.body;
		this.children = [];
	}
	remove() {
		this.parent.children = this.parent.children.filter((child) => child !== this);
		this.parent = null;
	}
	contains(node) {
		return node === this || this.children.some((child) => child.contains(node));
	}
	findAll(predicate) {
		return this.children.flatMap((child) =>
			(predicate(child) ? [child] : []).concat(child.findAll(predicate))
		);
	}
	querySelectorAll(selector) {
		return this.findAll((node) => matches(node, selector));
	}
	querySelector(selector) {
		return this.querySelectorAll(selector)[0] || null;
	}
	closest(selector) {
		for (let node = this; node; node = node.parent) if (matches(node, selector)) return node;
		return null;
	}
	addEventListener(type, run) {
		(this.listeners[type] = this.listeners[type] || []).push(run);
	}
	setAttribute(name, value) {
		this.attributes[name] = String(value);
	}
	getAttribute(name) {
		return name in this.attributes ? this.attributes[name] : null;
	}
	scrollIntoView(options) {
		this.scrolls.push(JSON.stringify(options));
	}
	focus() {
		if (this.ownerDocument.activeElement === this) return;
		this.ownerDocument.activeElement = this;
		this.ownerDocument.focused.push(this);
		this.dispatch('focus', {});
	}
	select() {
		this.selectionStart = 0;
		this.selectionEnd = this.value.length;
	}
	/** Simulates typing: the value, with the caret after it. */
	type(value) {
		this.value = value;
		this.selectionStart = value.length;
		this.selectionEnd = value.length;
	}
	/** Runs the listeners here and, for a user's event, up to the document. */
	dispatch(type, event) {
		if (!event.target) event.target = this;
		for (const run of this.listeners[type] || []) run(event);
		if (type === 'focus') return;
		if (this.parent) this.parent.dispatch(type, event);
		else this.ownerDocument.dispatch(type, event);
	}
	click() {
		if (this.onclickCode) this.ownerDocument.run(this.onclickCode);
		this.dispatch('click', {});
	}
}

// ============================================================
// 2/ The document of index.html
// ============================================================

/** The page's elements, nested, hidden and classed as its markup declares. */
class FakeDocument {
	constructor(html) {
		this.listeners = {};
		this.byId = {};
		this.title = '';
		// Every element that took the focus, in order: what a screen reader reads.
		this.focused = [];
		this.body = new FakeElement('body', '', this);
		this.activeElement = this.body;
		const markup = html.slice(html.indexOf('<body>') + 6).replace(/<!--[\s\S]*?-->/g, '');
		let parent = this.body;
		for (const [, closing, tag, source] of markup.matchAll(
			/<(\/?)([a-z0-9]+)((?:[^>"]|"[^"]*")*)>/g
		)) {
			if (tag === 'body' || tag === 'html' || tag === 'script') continue;
			if (closing) {
				parent = parent.parent;
				continue;
			}
			const element = this.fromMarkup(tag, source);
			parent.appendChild(element);
			if (!VOID_TAGS.has(tag)) parent = element;
		}
	}
	fromMarkup(tag, source) {
		const element = new FakeElement(tag, '', this);
		for (const [, name, value] of source.matchAll(/([\w-]+)(?:="([^"]*)")?/g)) {
			if (name === 'id') {
				element.id = value;
				this.byId[value] = element;
			} else if (name === 'class') element.className = value;
			else if (name === 'hidden') element.hidden = true;
			else if (name === 'onclick') element.onclickCode = value;
			else element.setAttribute(name, value || '');
		}
		return element;
	}
	run(code) {
		require('node:vm').runInContext(code, this.context);
	}
	createElement(tag) {
		return new FakeElement(tag, '', this);
	}
	getElementById(id) {
		return this.byId[id] || null;
	}
	addEventListener(type, run) {
		(this.listeners[type] = this.listeners[type] || []).push(run);
	}
	dispatch(type, event) {
		for (const run of this.listeners[type] || []) run(event);
	}
}

module.exports = { FakeElement, FakeDocument };
