// tools/test/analyzer-formats/dom.cjs

/**
 * ==============================================================================
 * MODULE: Small Page for the Layout Analysis Widgets
 * DESCRIPTION:
 * The part of the DOM the analysis page's widgets use, so their tests can drive
 * them as a user does: build, click, type, read what is shown.
 *
 * FEATURES & RATIONALE:
 * 1. Events bubble through parentNode up to the document, and stopPropagation
 *    and preventDefault behave as in a browser.
 * 2. Selectors cover tags, #id, .class, [attr], [attr="value"], descendants and
 *    comma lists; an unsupported selector throws rather than match nothing.
 * ==============================================================================
 */

'use strict';

const camel = (name) => name.replace(/-([a-z])/g, (_, letter) => letter.toUpperCase());

class Text {
	constructor(text) {
		this.nodeType = 3;
		this.data = String(text);
		this.parentNode = null;
	}
	get textContent() {
		return this.data;
	}
	set textContent(value) {
		this.data = String(value);
	}
}

class Style {
	setProperty(name, value) {
		this[name] = value;
	}
	getPropertyValue(name) {
		return this[name] ?? '';
	}
	removeProperty(name) {
		delete this[name];
	}
}

/** Splits one compound selector (`a.b[c="d"]`) into its tests. */
function compound(selector) {
	const tests = [];
	let rest = selector;
	const take = (pattern, test) => {
		const found = pattern.exec(rest);
		if (!found) return false;
		rest = rest.slice(found[0].length);
		tests.push(test(found));
		return true;
	};
	take(
		/^(\*|[a-zA-Z][\w-]*)/,
		([, tag]) =>
			(node) =>
				tag === '*' || node.localName === tag.toLowerCase()
	);
	while (rest) {
		const ok =
			take(
				/^\.([\w-]+)/,
				([, name]) =>
					(node) =>
						node.classList.contains(name)
			) ||
			take(
				/^#([\w-]+)/,
				([, id]) =>
					(node) =>
						node.id === id
			) ||
			take(/^\[([\w-]+)(?:=(?:"([^"]*)"|([\w-]+)))?\]/, ([, name, quoted, bare]) => (node) => {
				const value = node.getAttribute(name);
				const wanted = quoted ?? bare;
				return wanted === undefined ? value !== null : value === wanted;
			});
		if (!ok) throw new Error(`unsupported selector ${selector}`);
	}
	return (node) => tests.every((test) => test(node));
}

/** A predicate for a selector list of descendant chains. */
function selectorTest(selector) {
	const chains = selector.split(',').map((chain) => chain.trim().split(/\s+/).map(compound));
	return (node) =>
		chains.some((chain) => {
			if (!chain[chain.length - 1](node)) return false;
			let at = chain.length - 2;
			for (let up = node.parentNode; at >= 0 && up && up.nodeType === 1; up = up.parentNode)
				if (chain[at](up)) at -= 1;
			return at < 0;
		});
}

class Element {
	constructor(document, tag, namespace) {
		this.nodeType = 1;
		this.ownerDocument = document;
		this.namespaceURI = namespace || 'http://www.w3.org/1999/xhtml';
		this.localName = namespace ? tag : tag.toLowerCase();
		this.tagName = namespace ? tag : tag.toUpperCase();
		this.nodeName = this.tagName;
		this.parentNode = null;
		this.childNodes = [];
		this.attributes = new Map();
		this.listeners = new Map();
		this.style = new Style();
		const element = this;
		const names = () => (element.getAttribute('class') || '').split(/\s+/).filter(Boolean);
		this.classList = {
			contains: (name) => names().includes(name),
			add: (...added) =>
				element.setAttribute('class', [...new Set([...names(), ...added])].join(' ')),
			remove: (...gone) =>
				element.setAttribute(
					'class',
					names()
						.filter((n) => !gone.includes(n))
						.join(' ')
				),
			toggle: (name, force) => {
				const on = force ?? !names().includes(name);
				if (on) element.classList.add(name);
				else element.classList.remove(name);
				return on;
			}
		};
		this.dataset = new Proxy(
			{},
			{
				get: (_, key) =>
					element.attributes.get(`data-${key.replace(/[A-Z]/g, (l) => `-${l.toLowerCase()}`)}`),
				set: (_, key, value) => {
					element.setAttribute(
						`data-${key.replace(/[A-Z]/g, (l) => `-${l.toLowerCase()}`)}`,
						value
					);
					return true;
				},
				ownKeys: () =>
					[...element.attributes.keys()]
						.filter((name) => name.startsWith('data-'))
						.map((name) => camel(name.slice(5))),
				getOwnPropertyDescriptor: () => ({ enumerable: true, configurable: true })
			}
		);
	}

	// Attributes and the properties reflecting them.
	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}
	getAttribute(name) {
		return this.attributes.has(name) ? this.attributes.get(name) : null;
	}
	hasAttribute(name) {
		return this.attributes.has(name);
	}
	removeAttribute(name) {
		this.attributes.delete(name);
	}
	toggleAttribute(name, force) {
		const on = force ?? !this.hasAttribute(name);
		if (on) this.setAttribute(name, '');
		else this.removeAttribute(name);
		return on;
	}
	get className() {
		return this.getAttribute('class') || '';
	}
	set className(value) {
		this.setAttribute('class', value);
	}

	// The tree.
	get children() {
		return this.childNodes.filter((node) => node.nodeType === 1);
	}
	get firstChild() {
		return this.childNodes[0] || null;
	}
	get firstElementChild() {
		return this.children[0] || null;
	}
	get lastChild() {
		return this.childNodes[this.childNodes.length - 1] || null;
	}
	get lastElementChild() {
		return this.children[this.children.length - 1] || null;
	}
	sibling(step) {
		const list = this.parentNode ? this.parentNode.children : [];
		const at = list.indexOf(this);
		return at < 0 ? null : list[at + step] || null;
	}
	get nextElementSibling() {
		return this.sibling(1);
	}
	get previousElementSibling() {
		return this.sibling(-1);
	}
	get isConnected() {
		let node = this;
		while (node.parentNode && node !== this.ownerDocument.documentElement) node = node.parentNode;
		return node === this.ownerDocument.documentElement;
	}
	adopt(item) {
		const node = typeof item === 'object' && item !== null ? item : new Text(item);
		if (node.parentNode) node.parentNode.removeChild(node);
		node.parentNode = this;
		return node;
	}
	append(...items) {
		for (const item of items) this.childNodes.push(this.adopt(item));
	}
	appendChild(node) {
		this.append(node);
		return node;
	}
	prepend(...items) {
		this.childNodes.unshift(...items.map((item) => this.adopt(item)));
	}
	insertBefore(node, before) {
		const added = this.adopt(node);
		const at = before ? this.childNodes.indexOf(before) : -1;
		this.childNodes.splice(at < 0 ? this.childNodes.length : at, 0, added);
		return node;
	}
	removeChild(node) {
		const at = this.childNodes.indexOf(node);
		if (at < 0) throw new Error('removeChild: not a child');
		this.childNodes.splice(at, 1);
		node.parentNode = null;
		return node;
	}
	replaceChildren(...items) {
		for (const node of this.childNodes) node.parentNode = null;
		this.childNodes = [];
		this.append(...items);
	}
	remove() {
		if (this.parentNode) this.parentNode.removeChild(this);
	}
	after(...items) {
		const parent = this.parentNode;
		const next = parent.childNodes[parent.childNodes.indexOf(this) + 1] || null;
		for (const item of items) parent.insertBefore(parent.adopt(item), next);
	}
	before(...items) {
		for (const item of items) this.parentNode.insertBefore(this.parentNode.adopt(item), this);
	}
	replaceWith(...items) {
		this.after(...items);
		this.remove();
	}
	contains(node) {
		for (let at = node; at; at = at.parentNode) if (at === this) return true;
		return false;
	}
	get textContent() {
		return this.childNodes.map((node) => node.textContent).join('');
	}
	set textContent(value) {
		this.replaceChildren();
		if (value !== '' && value !== null && value !== undefined) this.append(String(value));
	}

	// Queries.
	descendants() {
		return this.children.flatMap((child) => [child, ...child.descendants()]);
	}
	querySelectorAll(selector) {
		return this.descendants().filter(selectorTest(selector));
	}
	querySelector(selector) {
		return this.querySelectorAll(selector)[0] || null;
	}
	matches(selector) {
		return selectorTest(selector)(this);
	}
	closest(selector) {
		const test = selectorTest(selector);
		for (let node = this; node && node.nodeType === 1; node = node.parentNode)
			if (test(node)) return node;
		return null;
	}

	// Events.
	addEventListener(type, listener) {
		if (!this.listeners.has(type)) this.listeners.set(type, []);
		this.listeners.get(type).push(listener);
	}
	removeEventListener(type, listener) {
		const list = this.listeners.get(type) || [];
		if (list.includes(listener)) list.splice(list.indexOf(listener), 1);
	}
	dispatchEvent(event) {
		return dispatch(this, event);
	}
	/** Dispatches a bubbling event of a type with extra fields; returns it. */
	fire(type, fields) {
		const event = makeEvent(type, fields);
		dispatch(this, event);
		return event;
	}
	click() {
		if (this.disabled) return;
		if (this.localName === 'input' && this.type === 'checkbox') {
			this.checked = !this.checked;
			this.fire('click');
			this.fire('input');
			this.fire('change');
		} else this.fire('click');
	}
	focus() {
		this.ownerDocument.activeElement = this;
	}
	blur() {
		if (this.ownerDocument.activeElement === this)
			this.ownerDocument.activeElement = this.ownerDocument.body;
	}
	getBoundingClientRect() {
		return this.rect || { top: 0, left: 0, right: 0, bottom: 0, width: 0, height: 0, x: 0, y: 0 };
	}
	scrollIntoView() {}
}

// Properties that reflect an attribute of the same name.
for (const [property, attribute] of [
	['id', 'id'],
	['type', 'type'],
	['title', 'title'],
	['name', 'name'],
	['href', 'href'],
	['src', 'src'],
	['htmlFor', 'for'],
	['placeholder', 'placeholder'],
	['lang', 'lang'],
	['dir', 'dir']
])
	Object.defineProperty(Element.prototype, property, {
		get() {
			return this.getAttribute(attribute) || '';
		},
		set(value) {
			this.setAttribute(attribute, value);
		}
	});
for (const name of ['hidden', 'disabled', 'open'])
	Object.defineProperty(Element.prototype, name, {
		get() {
			return this.hasAttribute(name);
		},
		set(value) {
			this.toggleAttribute(name, Boolean(value));
		}
	});

/** An event with the fields a listener reads. */
function makeEvent(type, fields = {}) {
	return {
		type,
		bubbles: true,
		defaultPrevented: false,
		stopped: false,
		preventDefault() {
			this.defaultPrevented = true;
		},
		stopPropagation() {
			this.stopped = true;
		},
		...fields
	};
}

/** Calls the listeners from the target up to the document. */
function dispatch(target, event) {
	if (!('stopped' in event)) Object.assign(event, makeEvent(event.type, { ...event }));
	event.target = target;
	for (let node = target; node && !event.stopped; node = node.parentNode) {
		event.currentTarget = node;
		for (const listener of [...(node.listeners.get(event.type) || [])]) listener(event);
		const inline = node[`on${event.type}`];
		if (typeof inline === 'function') inline(event);
		if (!event.bubbles) break;
	}
	return !event.defaultPrevented;
}

/**
 * A fresh empty page.
 * @returns {object} A document with documentElement, head, body and activeElement.
 */
function createDocument() {
	const document = {
		nodeType: 9,
		parentNode: null,
		listeners: new Map(),
		addEventListener: Element.prototype.addEventListener,
		removeEventListener: Element.prototype.removeEventListener,
		dispatchEvent(event) {
			return dispatch(this, event);
		},
		createElement: (tag) => new Element(document, tag),
		createElementNS: (namespace, tag) => new Element(document, tag, namespace),
		createTextNode: (text) => new Text(text),
		createDocumentFragment: () => new Element(document, 'fragment'),
		querySelectorAll: (selector) =>
			[document.documentElement, ...document.documentElement.descendants()].filter(
				selectorTest(selector)
			),
		querySelector: (selector) => document.querySelectorAll(selector)[0] || null,
		getElementById: (id) => document.querySelectorAll('*').find((n) => n.id === id) || null,
		contains: (node) => document.documentElement.contains(node)
	};
	document.documentElement = new Element(document, 'html');
	document.head = new Element(document, 'head');
	document.body = new Element(document, 'body');
	document.documentElement.append(document.head, document.body);
	document.documentElement.parentNode = document;
	document.activeElement = document.body;
	return document;
}

module.exports = { createDocument, makeEvent };
