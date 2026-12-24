// tools/test/lib/comparer-dom.cjs

/**
 * ==============================================================================
 * MODULE: Small DOM for the Comparer's Tests
 * DESCRIPTION:
 * The part of the DOM the Comparer's page uses, written by hand so its real
 * scripts run under Node without a browser: a tree parsed from the page's own
 * markup, the selectors it queries, the events its controls listen to and the
 * state of its form elements.
 *
 * FEATURES & RATIONALE:
 * 1. Refuses what it does not implement: an unknown selector throws, so a test
 *    cannot pass because a query silently matched nothing.
 * 2. No layout: every box is empty unless a test sets `element.rect`.
 * 3. A click on a button, a checkbox or a radio does what a browser does (the
 *    default action, then its events); a disabled control does nothing.
 * ==============================================================================
 */

'use strict';

const VOID = new Set(
	'area base br col embed hr img input link meta source track wbr param'.split(' ')
);
const RAW = new Set(['script', 'style']);
const HTML_NS = 'http://www.w3.org/1999/xhtml';
const SVG_NS = 'http://www.w3.org/2000/svg';

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00a0' };
const decode = (text) =>
	text.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (whole, body) => {
		if (body[0] !== '#') return ENTITIES[body] === undefined ? whole : ENTITIES[body];
		const hex = body[1] === 'x' || body[1] === 'X';
		return String.fromCodePoint(parseInt(body.slice(hex ? 2 : 1), hex ? 16 : 10));
	});
const escapeText = (text) =>
	text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
const escapeAttr = (text) => escapeText(text).replace(/"/g, '&quot;');

// ========================
// ===== 1/ Events ========
// ========================

class Event {
	constructor(type, init) {
		const options = init || {};
		this.type = String(type);
		this.bubbles = Boolean(options.bubbles);
		this.cancelable = Boolean(options.cancelable);
		this.defaultPrevented = false;
		this.stopped = false;
		this.stoppedNow = false;
		this.target = null;
		this.currentTarget = null;
		this.timeStamp = 0;
		for (const key of Object.keys(options))
			if (!['bubbles', 'cancelable'].includes(key)) this[key] = options[key];
	}

	preventDefault() {
		this.defaultPrevented = true;
	}

	stopPropagation() {
		this.stopped = true;
	}

	stopImmediatePropagation() {
		this.stopped = true;
		this.stoppedNow = true;
	}

	composedPath() {
		const path = [];
		for (let node = this.target; node; node = node.parentNode) path.push(node);
		return path;
	}
}

class CustomEvent extends Event {
	constructor(type, init) {
		super(type, init);
		if (!init || !('detail' in init)) this.detail = null;
	}
}

class EventTarget {
	constructor() {
		this.listeners = new Map();
	}

	addEventListener(type, handler, options) {
		if (!handler) return;
		const capture = options === true || Boolean(options && options.capture);
		const once = Boolean(options && options.once);
		const list = this.listeners.get(type) || [];
		if (list.some((l) => l.handler === handler && l.capture === capture)) return;
		list.push({ handler, capture, once });
		this.listeners.set(type, list);
	}

	removeEventListener(type, handler, options) {
		const capture = options === true || Boolean(options && options.capture);
		const list = this.listeners.get(type);
		if (!list) return;
		const at = list.findIndex((l) => l.handler === handler && l.capture === capture);
		if (at >= 0) list.splice(at, 1);
	}

	invoke(event, capture) {
		event.currentTarget = this;
		for (const entry of (this.listeners.get(event.type) || []).slice()) {
			if (capture !== null && entry.capture !== capture) continue;
			if (entry.once) this.removeEventListener(event.type, entry.handler, entry.capture);
			if (typeof entry.handler === 'function') entry.handler.call(this, event);
			else entry.handler.handleEvent(event);
			if (event.stoppedNow) return;
		}
		const property = this[`on${event.type}`];
		if (capture !== true && typeof property === 'function') property.call(this, event);
	}

	dispatchEvent(event) {
		event.target = this;
		const path = [];
		for (let node = this.parentNode; node; node = node.parentNode) path.push(node);
		if (this.ownerDocument && this.isConnected && this.ownerDocument.defaultView)
			path.push(this.ownerDocument.defaultView);
		else if (this.defaultView) path.push(this.defaultView);
		for (let i = path.length - 1; i >= 0 && !event.stopped; i--) path[i].invoke(event, true);
		if (!event.stopped) this.invoke(event, null);
		if (event.bubbles)
			for (let i = 0; i < path.length && !event.stopped; i++) path[i].invoke(event, false);
		event.currentTarget = null;
		return !event.defaultPrevented;
	}
}

// ===========================
// ===== 2/ Selectors ========
// ===========================

const selectorCache = new Map();

/** Splits a selector list into complex selectors of [combinator, compound] pairs. */
function parseSelector(source) {
	const cached = selectorCache.get(source);
	if (cached) return cached;
	let at = 0;
	const fail = () => {
		throw new Error(`comparer-dom: unsupported selector ${source}`);
	};
	const space = () => {
		const start = at;
		while (/\s/.test(source[at] || '')) at++;
		return at > start;
	};
	const ident = () => {
		let out = '';
		while (at < source.length) {
			const c = source[at];
			if (c === '\\') {
				const hex = /^[0-9a-f]{1,6} ?/i.exec(source.slice(at + 1));
				if (hex) {
					out += String.fromCodePoint(parseInt(hex[0], 16));
					at += 1 + hex[0].length;
				} else {
					out += source[at + 1];
					at += 2;
				}
			} else if (/[\w\-\u0080-\uffff]/.test(c)) {
				out += c;
				at++;
			} else break;
		}
		return out || fail();
	};
	const compound = () => {
		const tests = [];
		for (;;) {
			const c = source[at];
			if (c === '*') {
				at++;
				tests.push(() => true);
			} else if (c === '#') {
				at++;
				const id = ident();
				tests.push((e) => e.getAttribute('id') === id);
			} else if (c === '.') {
				at++;
				const name = ident();
				tests.push((e) => e.classList.contains(name));
			} else if (c === '[') {
				at++;
				space();
				const name = ident();
				space();
				let op = '';
				if (source[at] !== ']') {
					op = source[at] === '=' ? '=' : source.slice(at, at + 2);
					at += op.length;
					space();
					let value;
					const quote = source[at];
					if (quote === '"' || quote === "'") {
						at++;
						value = '';
						while (at < source.length && source[at] !== quote) {
							if (source[at] === '\\') at++;
							value += source[at++];
						}
						at++;
					} else value = ident();
					space();
					const wanted = value;
					const compare = {
						'=': (v) => v === wanted,
						'*=': (v) => v.includes(wanted),
						'^=': (v) => v.startsWith(wanted),
						'$=': (v) => v.endsWith(wanted),
						'~=': (v) => v.split(/\s+/).includes(wanted)
					}[op];
					if (!compare) fail();
					tests.push((e) => e.hasAttribute(name) && compare(e.getAttribute(name)));
				} else tests.push((e) => e.hasAttribute(name));
				if (source[at] !== ']') fail();
				at++;
			} else if (c === ':') {
				at++;
				const name = ident();
				if (name === 'not') {
					if (source[at++] !== '(') fail();
					space();
					const inner = compound();
					space();
					if (source[at++] !== ')') fail();
					tests.push((e, scope) => !inner(e, scope));
				} else if (name === 'checked')
					tests.push((e) => (e.localName === 'option' ? e.selected : e.checked === true));
				else if (name === 'scope') tests.push((e, scope) => e === scope);
				else if (name === 'focus' || name === 'focus-visible')
					tests.push((e) => e.ownerDocument.activeElement === e);
				else if (name === 'disabled') tests.push((e) => e.disabled === true);
				else fail();
			} else if (/[a-z]/i.test(c || '')) {
				const tag = ident().toLowerCase();
				tests.push((e) => e.localName.toLowerCase() === tag);
			} else break;
		}
		if (tests.length === 0) fail();
		return (e, scope) => tests.every((test) => test(e, scope));
	};
	const list = [];
	for (;;) {
		space();
		const parts = [[null, compound()]];
		for (;;) {
			const spaced = space();
			const c = source[at];
			if (c === undefined || c === ',') break;
			if (c === '>' || c === '+' || c === '~') {
				at++;
				space();
				parts.push([c, compound()]);
			} else if (spaced) parts.push([' ', compound()]);
			else fail();
		}
		list.push(parts);
		if (source[at] !== ',') break;
		at++;
	}
	selectorCache.set(source, list);
	return list;
}

function matchesParts(element, parts, index, scope) {
	const [combinator, test] = parts[index];
	if (!test(element, scope)) return false;
	if (index === 0) return true;
	if (combinator === '>') {
		const parent = element.parentElement;
		return Boolean(parent) && matchesParts(parent, parts, index - 1, scope);
	}
	if (combinator === ' ') {
		for (let node = element.parentElement; node; node = node.parentElement)
			if (matchesParts(node, parts, index - 1, scope)) return true;
		return false;
	}
	for (let node = element.previousElementSibling; node; node = node.previousElementSibling) {
		if (matchesParts(node, parts, index - 1, scope)) return true;
		if (combinator === '+') return false;
	}
	return false;
}

const matchesSelector = (element, source, scope) =>
	parseSelector(source).some((parts) => matchesParts(element, parts, parts.length - 1, scope));

// ========================
// ===== 3/ Nodes =========
// ========================

class Node extends EventTarget {
	constructor(document) {
		super();
		this.ownerDocument = document;
		this.parentNode = null;
		this.childNodes = [];
	}

	get parentElement() {
		return this.parentNode && this.parentNode.nodeType === 1 ? this.parentNode : null;
	}

	get firstChild() {
		return this.childNodes[0] || null;
	}

	get lastChild() {
		return this.childNodes[this.childNodes.length - 1] || null;
	}

	get nextSibling() {
		if (!this.parentNode) return null;
		return this.parentNode.childNodes[this.parentNode.childNodes.indexOf(this) + 1] || null;
	}

	get previousSibling() {
		if (!this.parentNode) return null;
		return this.parentNode.childNodes[this.parentNode.childNodes.indexOf(this) - 1] || null;
	}

	get isConnected() {
		let node = this;
		while (node.parentNode) node = node.parentNode;
		return node.nodeType === 9;
	}

	contains(other) {
		for (let node = other; node; node = node.parentNode) if (node === this) return true;
		return false;
	}

	get textContent() {
		return this.childNodes.map((child) => (child.nodeType === 8 ? '' : child.textContent)).join('');
	}

	set textContent(value) {
		const text = value === null || value === undefined ? '' : String(value);
		for (const child of this.childNodes) child.parentNode = null;
		this.childNodes = [];
		if (text !== '') this.insert(new Text(this.ownerDocument, text), null);
	}

	/** Moves a node before a child (null: at the end), a fragment by its children. */
	insert(node, before) {
		if (node.nodeType === 11) {
			for (const child of node.childNodes.slice()) this.insert(child, before);
			return node;
		}
		if (node.contains(this)) throw new Error('comparer-dom: a node cannot hold its ancestor');
		if (node === before) return node;
		if (node.parentNode) node.remove();
		const at = before ? this.childNodes.indexOf(before) : this.childNodes.length;
		if (at < 0) throw new Error('comparer-dom: the reference node is not a child');
		this.childNodes.splice(at, 0, node);
		node.parentNode = this;
		if (this.ownerDocument.onInsert && node.isConnected) this.ownerDocument.onInsert(node);
		return node;
	}

	remove() {
		const parent = this.parentNode;
		if (!parent) return;
		const document = this.ownerDocument;
		if (document.focused && this.contains(document.focused)) document.focused = null;
		parent.childNodes.splice(parent.childNodes.indexOf(this), 1);
		this.parentNode = null;
	}

	toNode(value) {
		return value instanceof Node ? value : new Text(this.ownerDocument, String(value));
	}

	appendChild(node) {
		return this.insert(node, null);
	}

	insertBefore(node, before) {
		return this.insert(node, before || null);
	}

	removeChild(node) {
		if (node.parentNode !== this) throw new Error('comparer-dom: not a child');
		node.remove();
		return node;
	}

	replaceChild(node, old) {
		this.insert(node, old);
		if (node !== old) old.remove();
		return old;
	}

	append(...values) {
		for (const value of values) this.insert(this.toNode(value), null);
	}

	prepend(...values) {
		const first = this.firstChild;
		for (const value of values) this.insert(this.toNode(value), first);
	}

	before(...values) {
		if (!this.parentNode) return;
		for (const value of values) this.parentNode.insert(this.toNode(value), this);
	}

	after(...values) {
		if (!this.parentNode) return;
		const next = this.nextSibling;
		for (const value of values) this.parentNode.insert(this.toNode(value), next);
	}

	replaceWith(...values) {
		if (!this.parentNode) return;
		this.after(...values);
		this.remove();
	}

	replaceChildren(...values) {
		for (const child of this.childNodes.slice()) child.remove();
		this.append(...values);
	}

	get children() {
		return this.childNodes.filter((child) => child.nodeType === 1);
	}

	get childElementCount() {
		return this.children.length;
	}

	get firstElementChild() {
		return this.children[0] || null;
	}

	get lastElementChild() {
		const children = this.children;
		return children[children.length - 1] || null;
	}

	*descendants() {
		for (const child of this.childNodes) {
			if (child.nodeType !== 1) continue;
			yield child;
			yield* child.descendants();
		}
	}

	querySelectorAll(selector) {
		const out = [];
		for (const element of this.descendants())
			if (matchesSelector(element, selector, this)) out.push(element);
		return out;
	}

	querySelector(selector) {
		for (const element of this.descendants())
			if (matchesSelector(element, selector, this)) return element;
		return null;
	}

	getElementsByTagName(name) {
		return Array.from(this.descendants()).filter((e) => name === '*' || e.localName === name);
	}
}

class Text extends Node {
	constructor(document, data) {
		super(document);
		this.nodeType = 3;
		this.data = data;
	}

	get textContent() {
		return this.data;
	}

	set textContent(value) {
		this.data = String(value);
	}

	get nodeValue() {
		return this.data;
	}

	set nodeValue(value) {
		this.data = String(value);
	}

	cloneNode() {
		return new Text(this.ownerDocument, this.data);
	}
}

class Comment extends Text {
	constructor(document, data) {
		super(document, data);
		this.nodeType = 8;
	}

	cloneNode() {
		return new Comment(this.ownerDocument, this.data);
	}
}

class Fragment extends Node {
	constructor(document) {
		super(document);
		this.nodeType = 11;
	}
}

// ===========================
// ===== 4/ Elements =========
// ===========================

const camel = (name) => name.replace(/-([a-z])/g, (_, c) => c.toUpperCase());
const dashed = (name) => name.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`);

/** An element's inline style: properties by either spelling, kept on the object. */
function styleOf() {
	const values = new Map();
	const api = {
		setProperty: (name, value) => values.set(name, String(value)),
		getPropertyValue: (name) => values.get(name) || '',
		removeProperty: (name) => values.delete(name),
		get cssText() {
			return Array.from(values, ([k, v]) => `${k}: ${v};`).join(' ');
		}
	};
	const key = (name) => (name.startsWith('--') ? name : dashed(name));
	return new Proxy(api, {
		get: (target, name) =>
			name in target || typeof name !== 'string' ? target[name] : values.get(key(name)) || '',
		set: (target, name, value) => {
			values.set(key(name), String(value));
			return true;
		}
	});
}

class Element extends Node {
	constructor(document, localName, namespace) {
		super(document);
		this.nodeType = 1;
		this.localName = localName;
		this.namespaceURI = namespace || HTML_NS;
		this.attributeMap = new Map();
		this.style = styleOf();
		this.rect = null;
		this.scrollTop = 0;
		this.scrollLeft = 0;
		// What a test reads: the element was asked to scroll into view.
		this.scrolled = 0;
	}

	/** A table's header and bodies, its own children only. */
	get tHead() {
		return this.children.find((child) => child.localName === 'thead') || null;
	}

	get tBodies() {
		return this.children.filter((child) => child.localName === 'tbody');
	}

	get tagName() {
		return this.namespaceURI === HTML_NS ? this.localName.toUpperCase() : this.localName;
	}

	get nodeName() {
		return this.tagName;
	}

	getAttribute(name) {
		return this.attributeMap.has(name) ? this.attributeMap.get(name) : null;
	}

	setAttribute(name, value) {
		this.attributeMap.set(name, String(value));
		if (name === 'style')
			for (const part of String(value).split(';')) {
				const at = part.indexOf(':');
				if (at > 0) this.style.setProperty(part.slice(0, at).trim(), part.slice(at + 1).trim());
			}
	}

	setAttributeNS(namespace, name, value) {
		this.setAttribute(name, value);
	}

	hasAttribute(name) {
		return this.attributeMap.has(name);
	}

	removeAttribute(name) {
		this.attributeMap.delete(name);
	}

	toggleAttribute(name, force) {
		const on = force === undefined ? !this.hasAttribute(name) : Boolean(force);
		if (on) this.setAttribute(name, '');
		else this.removeAttribute(name);
		return on;
	}

	get attributes() {
		return Array.from(this.attributeMap, ([name, value]) => ({ name, value }));
	}

	get classList() {
		const read = () => (this.getAttribute('class') || '').split(/\s+/).filter(Boolean);
		const write = (names) => this.setAttribute('class', names.join(' '));
		const list = {
			contains: (name) => read().includes(name),
			add: (...names) => write(Array.from(new Set(read().concat(names)))),
			remove: (...names) => write(read().filter((name) => !names.includes(name))),
			toggle: (name, force) => {
				const on = force === undefined ? !list.contains(name) : Boolean(force);
				if (on) list.add(name);
				else list.remove(name);
				return on;
			},
			[Symbol.iterator]: () => read()[Symbol.iterator]()
		};
		return list;
	}

	get dataset() {
		const element = this;
		return new Proxy(
			{},
			{
				get: (_, key) => {
					if (typeof key !== 'string') return undefined;
					const value = element.getAttribute(`data-${dashed(key)}`);
					return value === null ? undefined : value;
				},
				set: (_, key, value) => {
					element.setAttribute(`data-${dashed(key)}`, value);
					return true;
				},
				has: (_, key) => element.hasAttribute(`data-${dashed(key)}`),
				deleteProperty: (_, key) => {
					element.removeAttribute(`data-${dashed(key)}`);
					return true;
				},
				ownKeys: () =>
					Array.from(element.attributeMap.keys())
						.filter((name) => name.startsWith('data-'))
						.map((name) => camel(name.slice(5))),
				getOwnPropertyDescriptor: (_, key) => ({
					enumerable: true,
					configurable: true,
					value: element.getAttribute(`data-${dashed(key)}`)
				})
			}
		);
	}

	matches(selector) {
		return matchesSelector(this, selector, this);
	}

	closest(selector) {
		for (let node = this; node && node.nodeType === 1; node = node.parentNode)
			if (matchesSelector(node, selector, this)) return node;
		return null;
	}

	get nextElementSibling() {
		let node = this.nextSibling;
		while (node && node.nodeType !== 1) node = node.nextSibling;
		return node;
	}

	get previousElementSibling() {
		let node = this.previousSibling;
		while (node && node.nodeType !== 1) node = node.previousSibling;
		return node;
	}

	cloneNode(deep) {
		const copy = new this.constructor(this.ownerDocument, this.localName, this.namespaceURI);
		for (const [name, value] of this.attributeMap) copy.setAttribute(name, value);
		if (deep) for (const child of this.childNodes) copy.appendChild(child.cloneNode(true));
		return copy;
	}

	get innerHTML() {
		return this.childNodes.map(serialize).join('');
	}

	set innerHTML(html) {
		this.replaceChildren();
		for (const node of parse(this.ownerDocument, String(html), this.namespaceURI))
			this.appendChild(node);
	}

	get outerHTML() {
		return serialize(this);
	}

	get innerText() {
		return this.textContent;
	}

	set innerText(value) {
		this.textContent = value;
	}

	insertAdjacentElement(where, element) {
		if (where === 'beforebegin') this.before(element);
		else if (where === 'afterbegin') this.prepend(element);
		else if (where === 'beforeend') this.append(element);
		else if (where === 'afterend') this.after(element);
		else throw new Error(`comparer-dom: no position ${where}`);
		return element;
	}

	/** Shown: connected, and neither it nor an ancestor is hidden. */
	get rendered() {
		if (!this.isConnected) return false;
		for (let node = this; node && node.nodeType === 1; node = node.parentNode)
			if (node.hasAttribute('hidden') || node.style.display === 'none') return false;
		return true;
	}

	getBoundingClientRect() {
		const box = { x: 0, y: 0, width: 0, height: 0, ...(this.rect || {}) };
		return {
			...box,
			left: box.x,
			top: box.y,
			right: box.x + box.width,
			bottom: box.y + box.height
		};
	}

	getClientRects() {
		return this.rendered ? [this.getBoundingClientRect()] : [];
	}

	get offsetWidth() {
		return this.getBoundingClientRect().width;
	}

	get offsetHeight() {
		return this.getBoundingClientRect().height;
	}

	get offsetParent() {
		return this.rendered ? this.parentElement : null;
	}

	/** A box's own width: `rect` when a test sets one, else the document's. */
	get clientWidth() {
		if (this.rect) return this.rect.width;
		return this.rendered ? this.ownerDocument.boxWidth : 0;
	}

	get clientHeight() {
		return this.getBoundingClientRect().height;
	}

	get scrollWidth() {
		return this.getBoundingClientRect().width;
	}

	get scrollHeight() {
		return this.getBoundingClientRect().height;
	}

	scrollIntoView() {
		this.scrolled++;
	}

	focus() {
		const document = this.ownerDocument;
		if (document.focused === this || this.disabled) return;
		const before = document.focused;
		if (before) before.blur();
		document.focused = this;
		this.dispatchEvent(new Event('focus'));
		this.dispatchEvent(new Event('focusin', { bubbles: true }));
	}

	blur() {
		const document = this.ownerDocument;
		if (document.focused !== this) return;
		document.focused = null;
		this.dispatchEvent(new Event('blur'));
		this.dispatchEvent(new Event('focusout', { bubbles: true }));
	}

	/** A reader's click: the default action of a control, then its events. */
	click(init) {
		if (this.disabled) return;
		const type = this.localName === 'input' ? this.type : '';
		const before = this.checked;
		if (type === 'checkbox') this.checked = !this.checked;
		if (type === 'radio') this.checked = true;
		const event = new Event('click', { bubbles: true, cancelable: true, button: 0, ...init });
		this.dispatchEvent(event);
		if (event.defaultPrevented) {
			if (type === 'checkbox' || type === 'radio') this.checked = before;
			return;
		}
		if ((type === 'checkbox' || type === 'radio') && this.checked !== before) {
			this.dispatchEvent(new Event('input', { bubbles: true }));
			this.dispatchEvent(new Event('change', { bubbles: true }));
		}
		if (this.localName === 'summary' && this.parentElement) {
			const details = this.parentElement;
			details.open = !details.open;
			details.dispatchEvent(new Event('toggle'));
		}
		if (this.localName === 'a' && this.hasAttribute('download'))
			this.ownerDocument.downloads.push({ name: this.getAttribute('download'), href: this.href });
	}

	select() {
		this.focus();
	}

	/**
	 * A canvas's 2D context: text measures by its length, and every other call
	 * is recorded in `element.drawn` for a test to read.
	 */
	getContext(kind) {
		if (this.localName !== 'canvas')
			throw new Error(`comparer-dom: ${this.localName} draws nothing`);
		if (kind !== '2d') return null;
		if (!this.drawn) this.drawn = [];
		const element = this;
		return new Proxy(
			{
				measureText: (text) => ({
					width: 6 * String(text).length,
					actualBoundingBoxAscent: 8,
					actualBoundingBoxDescent: 2,
					actualBoundingBoxLeft: 0,
					actualBoundingBoxRight: 6 * String(text).length
				})
			},
			{
				get: (target, name) =>
					name in target ? target[name] : (...args) => element.drawn.push([name, ...args]),
				set: (target, name, value) => {
					target[name] = value;
					return true;
				}
			}
		);
	}

	toBlob(callback, type) {
		setImmediate(() => callback(new Blob(['canvas'], { type: type || 'image/png' })));
	}

	setSelectionRange() {}

	setPointerCapture() {}

	releasePointerCapture() {}

	get isContentEditable() {
		return this.getAttribute('contenteditable') === 'true';
	}

	// ------ Form state ------

	get type() {
		const given = this.getAttribute('type');
		if (given !== null) return given;
		if (this.localName === 'input') return 'text';
		if (this.localName === 'button') return 'submit';
		if (this.localName === 'select') return 'select-one';
		return '';
	}

	set type(value) {
		this.setAttribute('type', value);
	}

	get options() {
		return Array.from(this.descendants()).filter((e) => e.localName === 'option');
	}

	get selectedOptions() {
		return this.options.filter((option) => option.selected);
	}

	get selectedIndex() {
		return this.options.findIndex((option) => option.selected);
	}

	set selectedIndex(index) {
		this.options.forEach((option, i) => (option.chosen = i === index));
		this.chosenNone = index < 0;
	}

	get selected() {
		const select = this.closest('select');
		if (!select) return Boolean(this.chosen);
		const options = select.options;
		const chosen = options.filter((option) => option.chosen);
		if (chosen.length > 0) return chosen[chosen.length - 1] === this;
		if (select.chosenNone) return false;
		const marked = options.filter((option) => option.hasAttribute('selected'));
		return (marked[marked.length - 1] || options[0]) === this;
	}

	set selected(value) {
		const select = this.closest('select');
		if (select && value) for (const option of select.options) option.chosen = false;
		this.chosen = Boolean(value);
	}

	get value() {
		if (this.localName === 'select') {
			const option = this.selectedOptions[0];
			return option ? option.value : '';
		}
		if (this.localName === 'option') {
			const value = this.getAttribute('value');
			return value === null ? this.textContent.trim() : value;
		}
		if (this.entered !== undefined) return this.entered;
		if (this.localName === 'textarea') return this.textContent;
		const value = this.getAttribute('value');
		if (value !== null) return value;
		if (this.type === 'checkbox' || this.type === 'radio') return 'on';
		if (this.type === 'range') return '50';
		return '';
	}

	set value(value) {
		const text = value === null || value === undefined ? '' : String(value);
		if (this.localName === 'select') {
			const options = this.options;
			const index = options.findIndex((option) => option.value === text);
			options.forEach((option, i) => (option.chosen = i === index));
			this.chosenNone = index < 0;
		} else if (this.localName === 'option' || this.localName === 'button')
			this.setAttribute('value', text);
		else if (this.type === 'number' && text.trim() !== '' && !Number.isFinite(Number(text)))
			this.entered = '';
		else if (this.type === 'checkbox' || this.type === 'radio') this.setAttribute('value', text);
		else this.entered = text;
	}

	get valueAsNumber() {
		return this.value === '' ? NaN : Number(this.value);
	}

	get checked() {
		return this.isChecked === undefined ? this.hasAttribute('checked') : this.isChecked;
	}

	set checked(value) {
		this.isChecked = Boolean(value);
		if (!this.isChecked || this.type !== 'radio') return;
		const name = this.getAttribute('name');
		if (!name) return;
		let root = this;
		while (root.parentNode && root.localName !== 'form') root = root.parentNode;
		for (const other of root.descendants())
			if (other !== this && other.type === 'radio' && other.getAttribute('name') === name)
				other.isChecked = false;
	}
}

const reflectText = {
	id: 'id',
	className: 'class',
	title: 'title',
	placeholder: 'placeholder',
	name: 'name',
	href: 'href',
	src: 'src',
	alt: 'alt',
	htmlFor: 'for',
	rel: 'rel',
	lang: 'lang',
	dir: 'dir',
	download: 'download',
	accept: 'accept',
	role: 'role',
	min: 'min',
	max: 'max',
	step: 'step',
	target: 'target',
	autocomplete: 'autocomplete'
};
for (const [property, attribute] of Object.entries(reflectText))
	Object.defineProperty(Element.prototype, property, {
		configurable: true,
		get() {
			return this.getAttribute(attribute) || '';
		},
		set(value) {
			this.setAttribute(attribute, value);
		}
	});
for (const [property, attribute] of Object.entries({
	hidden: 'hidden',
	disabled: 'disabled',
	open: 'open',
	multiple: 'multiple',
	required: 'required',
	readOnly: 'readonly',
	spellcheck: 'spellcheck',
	autofocus: 'autofocus',
	draggable: 'draggable'
}))
	Object.defineProperty(Element.prototype, property, {
		configurable: true,
		get() {
			return this.hasAttribute(attribute);
		},
		set(value) {
			this.toggleAttribute(attribute, Boolean(value));
		}
	});
for (const property of ['tabIndex', 'colSpan', 'rowSpan', 'maxLength'])
	Object.defineProperty(Element.prototype, property, {
		configurable: true,
		get() {
			const value = this.getAttribute(property.toLowerCase());
			return value === null
				? property === 'colSpan' || property === 'rowSpan'
					? 1
					: -1
				: Number(value);
		},
		set(value) {
			this.setAttribute(property.toLowerCase(), value);
		}
	});

// ====================================
// ===== 5/ Parsing and writing =======
// ====================================

/** Parses a markup string into nodes of a document. */
function parse(document, html, namespace) {
	const root = new Fragment(document);
	const stack = [root];
	const top = () => stack[stack.length - 1];
	const spaceOf = () => (top().nodeType === 1 ? top().namespaceURI : namespace || HTML_NS);
	const pattern =
		/<!--([\s\S]*?)-->|<![^>]*>|<\?[^>]*>|<\/([a-zA-Z][\w:-]*)\s*>|<([a-zA-Z][\w:-]*)((?:\s+[^\s"'>/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+))?)*)\s*(\/?)>/g;
	const attributes = /([^\s"'>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?/g;
	let at = 0;
	let match;
	const text = (to) => {
		if (to > at) top().appendChild(new Text(document, decode(html.slice(at, to))));
	};
	while ((match = pattern.exec(html))) {
		text(match.index);
		at = pattern.lastIndex;
		const [, comment, closing, opening, attributeText, selfClosing] = match;
		if (comment !== undefined) top().appendChild(new Comment(document, comment));
		else if (closing) {
			for (let i = stack.length - 1; i > 0; i--)
				if (stack[i].localName.toLowerCase() === closing.toLowerCase()) {
					stack.length = i;
					break;
				}
		} else if (opening) {
			const name = opening === 'svg' || spaceOf() === SVG_NS ? opening : opening.toLowerCase();
			const space = name === 'svg' ? SVG_NS : spaceOf();
			const element = new Element(document, name, space);
			let attribute;
			attributes.lastIndex = 0;
			while ((attribute = attributes.exec(attributeText || '')))
				element.setAttribute(
					attribute[1],
					decode(attribute[2] ?? attribute[3] ?? attribute[4] ?? '')
				);
			// The end tags HTML lets a list or a table leave out.
			const implied = {
				li: ['li'],
				option: ['option'],
				tr: ['tr'],
				td: ['td', 'th'],
				th: ['td', 'th']
			};
			if (implied[name] && implied[name].includes(top().localName)) stack.pop();
			top().appendChild(element);
			if (RAW.has(name)) {
				const end = html.indexOf(`</${name}`, at);
				const stop = end < 0 ? html.length : end;
				element.textContent = html.slice(at, stop);
				at = html.indexOf('>', stop) + 1 || html.length;
				pattern.lastIndex = at;
			} else if (!selfClosing && !VOID.has(name)) stack.push(element);
		}
	}
	text(html.length);
	const nodes = root.childNodes.slice();
	for (const node of nodes) node.remove();
	return nodes;
}

function serialize(node) {
	if (node.nodeType === 3) return escapeText(node.data);
	if (node.nodeType === 8) return `<!--${node.data}-->`;
	if (node.nodeType !== 1) return node.childNodes.map(serialize).join('');
	const attributes = node.attributes
		.map(({ name, value }) => ` ${name}="${escapeAttr(value)}"`)
		.join('');
	if (VOID.has(node.localName)) return `<${node.localName}${attributes}>`;
	return `<${node.localName}${attributes}>${node.innerHTML}</${node.localName}>`;
}

// ============================
// ===== 6/ Document ==========
// ============================

class Document extends Node {
	constructor() {
		super(null);
		this.ownerDocument = this;
		this.nodeType = 9;
		this.focused = null;
		this.defaultView = null;
		// The width every shown box has, 0 until a test lays the page out.
		this.boxWidth = 0;
		this.readyState = 'complete';
		this.downloads = [];
		// Told each node that joins the tree (a script's load).
		this.onInsert = null;
		this.documentElement = new Element(this, 'html');
		this.head = new Element(this, 'head');
		this.body = new Element(this, 'body');
		this.documentElement.append(this.head, this.body);
		this.childNodes.push(this.documentElement);
		this.documentElement.parentNode = this;
		this.fonts = Object.assign(new EventTarget(), {
			ready: Promise.resolve(),
			status: 'loaded',
			load: () => Promise.resolve([]),
			check: () => true
		});
	}

	get activeElement() {
		return this.focused || this.body;
	}

	createElement(name) {
		return new Element(this, name.toLowerCase(), HTML_NS);
	}

	createElementNS(namespace, name) {
		return new Element(this, name, namespace);
	}

	createTextNode(text) {
		return new Text(this, String(text));
	}

	createDocumentFragment() {
		return new Fragment(this);
	}

	getElementById(id) {
		for (const element of this.descendants()) if (element.getAttribute('id') === id) return element;
		return null;
	}

	elementFromPoint() {
		return this.pointed || null;
	}
}

module.exports = {
	Document,
	Element,
	Event,
	CustomEvent,
	EventTarget,
	parse,
	serialize,
	decode,
	HTML_NS,
	SVG_NS
};
