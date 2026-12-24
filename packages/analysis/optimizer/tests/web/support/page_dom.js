// packages/analysis/optimizer/tests/web/support/page_dom.js

/**
 * ==============================================================================
 * MODULE: Page DOM
 * DESCRIPTION:
 * The part of a browser's document the Optimiser page and the shared scripts
 * around it use, so their tests run the real page in Node without a browser:
 * parsed markup, the selectors those scripts write, form fields with their own
 * value rules, focus, and events that bubble.
 *
 * FEATURES & RATIONALE:
 * 1. A browser's answers, not convenient ones: a select refuses a value it does
 *    not list, a number field drops a text that is no number, radio buttons of
 *    one name exclude each other, a disabled or hidden button takes no click or
 *    focus. A script that relies on the opposite must fail here too.
 * 2. No silent gap: a selector or a markup this file does not know throws.
 * 3. Layout is what the test says: every box is `document.boxWidth` wide, and
 *    each scrollIntoView and focus call is recorded.
 * ==============================================================================
 */

'use strict';

const { Target } = require('./dom_events.js');
const { FieldNode } = require('./dom_fields.js');
const { matches } = require('./dom_selectors.js');

const VOID_TAGS = new Set(['input', 'br', 'hr', 'img', 'meta', 'link', 'col', 'path', 'circle']);
const BOOLEAN_ATTRIBUTES = ['hidden', 'disabled', 'open', 'multiple', 'readonly', 'required'];
// Properties a browser reflects in the attribute of the same name.
const TEXT_ATTRIBUTES = [
	'id',
	'title',
	'name',
	'type',
	'placeholder',
	'scope',
	'min',
	'max',
	'step'
];
const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', nbsp: '\u00a0', '#039': "'", '#39': "'" };

const decode = (text) =>
	text.replace(/&(#?\w+);/g, (whole, name) => {
		if (!(name in ENTITIES)) throw new Error(`page_dom: unknown entity ${whole}`);
		return ENTITIES[name];
	});
const kebab = (name) => name.replace(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`);

// ============================
// ======= 1/ Nodes ===========
// ============================

class Text {
	constructor(text) {
		this.nodeType = 3;
		this.textContent = String(text);
		this.parentElement = null;
	}

	cloneNode() {
		return new Text(this.textContent);
	}
}

class ClassList {
	constructor(node) {
		this.node = node;
	}

	get names() {
		return (this.node.getAttribute('class') || '').split(/\s+/).filter(Boolean);
	}

	contains(name) {
		return this.names.includes(name);
	}

	add(...names) {
		this.node.setAttribute('class', [...new Set([...this.names, ...names])].join(' '));
	}

	remove(...names) {
		this.node.setAttribute('class', this.names.filter((n) => !names.includes(n)).join(' '));
	}

	toggle(name, force) {
		const on = force === undefined ? !this.contains(name) : Boolean(force);
		if (on) this.add(name);
		else this.remove(name);
		return on;
	}
}

class Element extends FieldNode {
	constructor(document, tag, svg) {
		super();
		this.nodeType = 1;
		this.ownerDocument = document;
		this.localName = svg ? tag : tag.toLowerCase();
		this.tagName = svg ? tag : tag.toUpperCase();
		this.childNodes = [];
		this.parentElement = null;
		this.attributes = new Map();
		this.classList = new ClassList(this);
		this.style = {
			setProperty(name, value) {
				this[name] = String(value);
			},
			getPropertyValue(name) {
				return this[name] || '';
			},
			removeProperty(name) {
				delete this[name];
			}
		};
		this.dataset = new Proxy(this, {
			get: (node, name) =>
				typeof name === 'string'
					? (node.getAttribute(`data-${kebab(name)}`) ?? undefined)
					: undefined,
			set: (node, name, value) => {
				node.setAttribute(`data-${kebab(name)}`, value);
				return true;
			},
			has: (node, name) => node.hasAttribute(`data-${kebab(name)}`),
			deleteProperty: (node, name) => {
				node.removeAttribute(`data-${kebab(name)}`);
				return true;
			}
		});
		this.scrollTop = 0;
		this.scrollHeight = 0;
	}

	get eventParent() {
		if (this.parentElement) return this.parentElement;
		return this === this.ownerDocument.documentElement ? this.ownerDocument : null;
	}

	// Attributes

	getAttribute(name) {
		return this.attributes.has(name) ? this.attributes.get(name) : null;
	}

	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}

	hasAttribute(name) {
		return this.attributes.has(name);
	}

	removeAttribute(name) {
		this.attributes.delete(name);
	}

	get className() {
		return this.getAttribute('class') || '';
	}

	set className(value) {
		this.setAttribute('class', value);
	}

	get htmlFor() {
		return this.getAttribute('for') || '';
	}

	set htmlFor(value) {
		this.setAttribute('for', value);
	}

	get tabIndex() {
		if (this.hasAttribute('tabindex')) return Number(this.getAttribute('tabindex'));
		return ['button', 'input', 'select', 'textarea'].includes(this.localName) ? 0 : -1;
	}

	set tabIndex(value) {
		this.setAttribute('tabindex', value);
	}

	// Tree

	get children() {
		return this.childNodes.filter((node) => node.nodeType === 1);
	}

	get firstChild() {
		return this.childNodes[0] || null;
	}

	get firstElementChild() {
		return this.children[0] || null;
	}

	get lastElementChild() {
		return this.children[this.children.length - 1] || null;
	}

	get isConnected() {
		return this.ownerDocument.documentElement.contains(this);
	}

	contains(node) {
		for (let up = node; up; up = up.parentElement) if (up === this) return true;
		return false;
	}

	/** Puts nodes (or strings) at an index, taken from where they were. */
	place(index, items) {
		const nodes = items.map((item) =>
			item !== null && typeof item === 'object' ? item : new Text(item)
		);
		let at = index;
		for (const node of nodes) {
			if (node.contains && node.contains(this)) throw new Error('page_dom: a node inside itself');
			if (node.parentElement) {
				const from = node.parentElement.childNodes.indexOf(node);
				if (node.parentElement === this && from < at) at -= 1;
				node.remove();
			}
			this.childNodes.splice(at, 0, node);
			at += 1;
			node.parentElement = this;
		}
	}

	append(...items) {
		this.place(this.childNodes.length, items);
	}

	prepend(...items) {
		this.place(0, items);
	}

	appendChild(node) {
		this.append(node);
		return node;
	}

	insertBefore(node, before) {
		this.place(before ? this.childNodes.indexOf(before) : this.childNodes.length, [node]);
		return node;
	}

	replaceChildren(...items) {
		for (const node of this.childNodes) node.parentElement = null;
		this.childNodes = [];
		this.append(...items);
	}

	after(...items) {
		const parent = this.parentElement;
		parent.place(parent.childNodes.indexOf(this) + 1, items);
	}

	replaceWith(...items) {
		const parent = this.parentElement;
		const at = parent.childNodes.indexOf(this);
		this.remove();
		parent.place(at, items);
	}

	remove() {
		if (!this.parentElement) return;
		const siblings = this.parentElement.childNodes;
		siblings.splice(siblings.indexOf(this), 1);
		this.parentElement = null;
		if (this.contains(this.ownerDocument.focused)) this.ownerDocument.focused = null;
	}

	cloneNode(deep) {
		const copy = new Element(this.ownerDocument, this.localName, this.localName === this.tagName);
		for (const [name, value] of this.attributes) copy.setAttribute(name, value);
		if (deep) copy.append(...this.childNodes.map((node) => node.cloneNode(true)));
		return copy;
	}

	get textContent() {
		return this.childNodes.map((node) => node.textContent).join('');
	}

	set textContent(value) {
		this.replaceChildren(...(value === null || value === '' ? [] : [String(value)]));
	}

	set innerHTML(markup) {
		this.replaceChildren(...parse(this.ownerDocument, String(markup)));
	}

	insertAdjacentHTML(position, markup) {
		const nodes = parse(this.ownerDocument, String(markup));
		if (position === 'afterbegin') this.prepend(...nodes);
		else if (position === 'beforeend') this.append(...nodes);
		else throw new Error(`page_dom: unsupported position ${position}`);
	}

	// Selectors

	*descendants() {
		for (const child of this.children) {
			yield child;
			yield* child.descendants();
		}
	}

	matches(selector) {
		return matches(this, selector);
	}

	closest(selector) {
		for (let up = this; up; up = up.parentElement) if (up.matches(selector)) return up;
		return null;
	}

	querySelectorAll(selector) {
		return [...this.descendants()].filter((node) => matches(node, selector, this));
	}

	/** The first element below with an id: what most of a page's lookups ask. */
	byId(id) {
		for (const node of this.childNodes) {
			if (node.nodeType !== 1) continue;
			const found = node.attributes.get('id') === id ? node : node.byId(id);
			if (found) return found;
		}
		return null;
	}

	querySelector(selector) {
		if (/^#[\w-]+$/.test(selector)) return this.byId(selector.slice(1));
		for (const node of this.descendants()) if (matches(node, selector, this)) return node;
		return null;
	}
}

for (const name of BOOLEAN_ATTRIBUTES)
	Object.defineProperty(Element.prototype, name, {
		get() {
			return this.hasAttribute(name);
		},
		set(on) {
			if (on) this.setAttribute(name, '');
			else this.removeAttribute(name);
		}
	});
for (const name of TEXT_ATTRIBUTES)
	Object.defineProperty(Element.prototype, name, {
		get() {
			return this.getAttribute(name) || '';
		},
		set(value) {
			this.setAttribute(name, value);
		}
	});

// ============================
// ======= 2/ Markup ==========
// ============================

const TOKEN =
	/<!--[\s\S]*?-->|<!doctype[^>]*>|<(\/?)([a-zA-Z][\w-]*)((?:\s+[\w:-]+(?:="[^"]*")?)*)\s*(\/?)>/gi;
const ATTRIBUTE = /([\w:-]+)(?:="([^"]*)")?/g;

/** Parses a fragment whose elements are all closed; anything else is refused. */
function parse(document, markup) {
	const top = new Element(document, 'template');
	let open = top;
	let at = 0;
	const text = (until) => {
		if (until > at) open.append(decode(markup.slice(at, until)));
	};
	for (const m of markup.matchAll(TOKEN)) {
		text(m.index);
		at = m.index + m[0].length;
		const [, closing, name, attributes, closed] = m;
		if (!name) continue;
		if (closing) {
			if (open.localName.toLowerCase() !== name.toLowerCase())
				throw new Error(`page_dom: </${name}> closes <${open.localName}>`);
			open = open.parentElement;
			continue;
		}
		const inSvg = name === 'svg' || Boolean(open.closest('svg'));
		const node = new Element(document, name, inSvg);
		for (const [, attribute, value] of attributes.matchAll(ATTRIBUTE))
			node.setAttribute(attribute, decode(value || ''));
		open.append(node);
		if (!closed && !VOID_TAGS.has(name.toLowerCase())) open = node;
	}
	text(markup.length);
	if (open !== top) throw new Error(`page_dom: <${open.localName}> is not closed`);
	const nodes = top.childNodes.slice();
	for (const node of nodes) node.parentElement = null;
	return nodes;
}

// ============================
// ======= 3/ Document ========
// ============================

class Document extends Target {
	constructor() {
		super();
		this.nodeType = 9;
		this.readyState = 'complete';
		this.currentScript = null;
		this.boxWidth = 1000;
		this.focused = null;
		this.focusCalls = [];
		this.scrollCalls = [];
		this.documentElement = new Element(this, 'html');
		this.documentElement.lang = 'en';
		this.head = new Element(this, 'head');
		this.body = new Element(this, 'body');
		this.documentElement.append(this.head, this.body);
		this.eventParent = null;
	}

	get activeElement() {
		return this.focused || this.body;
	}

	createElement(tag) {
		return new Element(this, tag);
	}

	createElementNS(namespace, tag) {
		const node = new Element(this, tag, true);
		node.namespaceURI = namespace;
		return node;
	}

	createTextNode(text) {
		return new Text(text);
	}

	getElementById(id) {
		return this.documentElement.querySelector(`#${id}`);
	}

	querySelector(selector) {
		return this.documentElement.querySelector(selector);
	}

	querySelectorAll(selector) {
		return this.documentElement.querySelectorAll(selector);
	}
}

module.exports = { Document };
