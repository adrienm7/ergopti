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
const camel = (name) => name.replace(/-([a-z])/g, (_, letter) => letter.toUpperCase());
const kebab = (name) => name.replace(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`);

// ============================
// ======= 1/ Selectors =======
// ============================

const SIMPLE =
	/^(?:([\w*-]+)|#([\w-]+)|\.([\w-]+)|\[([\w-]+)(?:(\*?=)"((?:\\.|[^"\\])*)")?\]|:(checked)|:not\(([^()]+)\))/;

/** One compound selector (`button.lo-link[data-open="editor"]`) as a list of tests. */
function compound(text) {
	// A browser refuses an empty selector; without a test it would match every node.
	if (!text) throw new Error('page_dom: an empty selector');
	const tests = [];
	let rest = text;
	while (rest) {
		const m = SIMPLE.exec(rest);
		if (!m) throw new Error(`page_dom: unsupported selector ${text}`);
		const [whole, tag, id, cls, attr, operator, raw, checked, not] = m;
		const value = raw === undefined ? undefined : raw.replace(/\\(.)/g, '$1');
		if (tag) tests.push((node) => tag === '*' || node.localName === tag.toLowerCase());
		else if (id) tests.push((node) => node.getAttribute('id') === id);
		else if (cls) tests.push((node) => node.classList.contains(cls));
		else if (checked) tests.push((node) => node.checked === true);
		else if (not) {
			const inner = compound(not);
			tests.push((node) => !inner(node));
		} else if (operator === undefined) tests.push((node) => node.hasAttribute(attr));
		else if (operator === '=') tests.push((node) => node.getAttribute(attr) === value);
		else tests.push((node) => (node.getAttribute(attr) || '').includes(value));
		rest = rest.slice(whole.length);
	}
	return (node) => tests.every((test) => test(node));
}

/** One complex selector as its steps, last first: a test and whether its parent must match next. */
function steps(text) {
	const out = [];
	let child = false;
	for (const part of text.trim().split(/\s+(?![^[]*\])/)) {
		if (part === '>') {
			child = true;
			continue;
		}
		const test = part === ':scope' ? (node, scope) => node === scope : compound(part);
		out.unshift({ test, child: false });
		if (child) out[0].child = true;
		child = false;
	}
	return out;
}

const compiled = new Map();
/** Whether a node matches a selector list, read from `scope` (:scope). */
function matches(node, selector, scope) {
	if (!compiled.has(selector)) compiled.set(selector, selector.split(/,(?![^[]*\])/).map(steps));
	const from = (at, chain, i) => {
		if (!chain[i].test(at, scope)) return false;
		if (i === chain.length - 1) return true;
		if (chain[i].child) return Boolean(at.parentElement) && from(at.parentElement, chain, i + 1);
		for (let up = at.parentElement; up; up = up.parentElement)
			if (from(up, chain, i + 1)) return true;
		return false;
	};
	return compiled.get(selector).some((chain) => from(node, chain, 0));
}

// ============================
// ======= 2/ Events ==========
// ============================

/** What hears events: elements, the document and the window. */
class Target {
	constructor() {
		Object.defineProperty(this, 'heard', { value: new Map() });
	}

	addEventListener(type, listener) {
		if (typeof listener !== 'function') throw new TypeError(`page_dom: no listener for ${type}`);
		if (!this.heard.has(type)) this.heard.set(type, new Set());
		this.heard.get(type).add(listener);
	}

	removeEventListener(type, listener) {
		if (this.heard.has(type)) this.heard.get(type).delete(listener);
	}

	/** Runs the listeners from the target up; returns false once default is prevented. */
	dispatchEvent(event) {
		event.target = this;
		event.defaultPrevented = false;
		let stopped = false;
		event.preventDefault = () => {
			event.defaultPrevented = true;
		};
		event.stopPropagation = () => {
			stopped = true;
		};
		for (let node = this; node && !stopped; node = event.bubbles ? node.eventParent : null) {
			event.currentTarget = node;
			for (const listener of [...(node.heard.get(event.type) || [])]) listener.call(node, event);
		}
		return !event.defaultPrevented;
	}
}

// ============================
// ======= 3/ Nodes ===========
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

class Element extends Target {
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

	// Fields

	get options() {
		if (this.localName !== 'select') return undefined;
		return this.querySelectorAll('option');
	}

	get value() {
		if (this.localName === 'select') {
			const chosen = this.chosenOption();
			return chosen ? chosen.value : '';
		}
		if (this.localName === 'option') return this.getAttribute('value') ?? this.textContent;
		if (this.localName === 'progress' || this.localName === 'meter')
			return Number(this.getAttribute('value') || 0);
		if (this.localName === 'output') return this.textContent;
		if (this.typed !== undefined) return this.typed;
		if (this.localName === 'textarea') return this.textContent;
		const written = this.getAttribute('value');
		if (written !== null) return written;
		return this.type === 'checkbox' || this.type === 'radio' ? 'on' : '';
	}

	set value(value) {
		if (this.localName === 'select') {
			this.picked = this.options.find((option) => option.value === String(value)) || 'none';
			this.refusedOptions = undefined;
		} else if (this.localName === 'output') this.textContent = value;
		else if (this.localName === 'progress' || this.localName === 'meter') {
			if (!Number.isFinite(Number(value))) throw new TypeError(`page_dom: value ${value}`);
			this.setAttribute('value', value);
		} else if (['option', 'button', 'li'].includes(this.localName))
			this.setAttribute('value', value);
		else if (this.type === 'checkbox' || this.type === 'radio') this.setAttribute('value', value);
		else this.typed = this.clean(String(value));
	}

	/** A field's value as its type keeps it. */
	clean(text) {
		if (this.type !== 'number' && this.type !== 'range') return text;
		const valid = /^-?\d*\.?\d+(e[-+]?\d+)?$/i.test(text);
		if (this.type === 'number') return valid ? text : '';
		const low = Number(this.getAttribute('min') || 0);
		const high = Number(this.getAttribute('max') || 100);
		const asked = valid ? Number(text) : (low + high) / 2;
		return String(Math.max(low, Math.min(high, asked)));
	}

	/** The option a select shows: the one chosen, else its first. */
	chosenOption() {
		const options = this.options;
		if (this.picked === 'none') return options.length === 0 ? null : this.resetOption(options);
		if (options.includes(this.picked)) return this.picked;
		return options.find((option) => option.hasAttribute('selected')) || options[0] || null;
	}

	/** A value no option had leaves nothing chosen while the same options stay. */
	resetOption(options) {
		if (this.refusedOptions === undefined) this.refusedOptions = options;
		const same =
			options.length === this.refusedOptions.length &&
			options.every((option, i) => option === this.refusedOptions[i]);
		if (same) return null;
		this.picked = undefined;
		this.refusedOptions = undefined;
		return options[0];
	}

	get checked() {
		if (this.localName !== 'input') return undefined;
		return this.ticked === undefined ? this.hasAttribute('checked') : this.ticked;
	}

	set checked(on) {
		this.ticked = Boolean(on);
		if (!this.ticked || this.type !== 'radio') return;
		let top = this;
		while (top.parentElement) top = top.parentElement;
		for (const node of top.descendants())
			if (node !== this && node.type === 'radio' && node.name === this.name) node.ticked = false;
	}

	// Focus, clicks and boxes

	/** Whether the node or one above it is hidden or a disabled field. */
	get reachable() {
		if (this.disabled) return false;
		for (let up = this; up; up = up.parentElement) if (up.hidden) return false;
		return this.isConnected;
	}

	focus(options) {
		if (!this.reachable) return;
		this.ownerDocument.focused = this;
		this.ownerDocument.focusCalls.push({ id: this.id, options });
	}

	blur() {
		if (this.ownerDocument.focused === this) this.ownerDocument.focused = null;
	}

	click() {
		if (this.disabled) return;
		const box = this.localName === 'input' && (this.type === 'checkbox' || this.type === 'radio');
		const before = this.checked;
		if (box) this.checked = this.type === 'radio' ? true : !before;
		this.dispatchEvent({ type: 'click', bubbles: true });
		if (box && this.checked !== before) this.dispatchEvent({ type: 'change', bubbles: true });
	}

	scrollIntoView(options) {
		this.ownerDocument.scrollCalls.push({ node: this, options });
	}

	get clientWidth() {
		return this.reachableBox ? this.ownerDocument.boxWidth : 0;
	}

	get reachableBox() {
		for (let up = this; up; up = up.parentElement) if (up.hidden) return false;
		return this.isConnected;
	}

	getBoundingClientRect() {
		const width = this.clientWidth;
		return { left: 0, top: 0, right: width, bottom: 0, x: 0, y: 0, width, height: 0 };
	}

	/** A canvas measures a text as half an em a character, at the font size it is given. */
	getContext(kind) {
		if (this.localName !== 'canvas' || kind !== '2d')
			throw new Error(`page_dom: no ${kind} context`);
		return {
			font: '10px sans-serif',
			measureText(text) {
				const size = Number(/([\d.]+)px/.exec(this.font)[1]);
				const width = (Array.from(text).length * size) / 2;
				return {
					width,
					actualBoundingBoxLeft: 0,
					actualBoundingBoxRight: width,
					actualBoundingBoxAscent: size * 0.7,
					actualBoundingBoxDescent: 0
				};
			}
		};
	}

	getClientRects() {
		return this.reachableBox ? [this.getBoundingClientRect()] : [];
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
// ======= 4/ Markup ==========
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
// ======= 5/ Document ========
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

module.exports = { Document, Target, camel };
