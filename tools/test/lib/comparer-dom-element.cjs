// tools/test/lib/comparer-dom-element.cjs

/**
 * ==============================================================================
 * MODULE: Elements of the Comparer's Test DOM
 * DESCRIPTION:
 * An element: its attributes, classes, dataset, inline style, boxes and focus.
 * comparer-dom-forms.cjs adds the form state, comparer-dom-markup.cjs the markup.
 * ==============================================================================
 */

'use strict';

const { Node } = require('./comparer-dom-nodes.cjs');
const { matchesSelector } = require('./comparer-dom-selectors.cjs');
const { Event } = require('./comparer-dom-events.cjs');

const HTML_NS = 'http://www.w3.org/1999/xhtml';
const SVG_NS = 'http://www.w3.org/2000/svg';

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
		if (name === 'id') this.ownerDocument.noteId(String(value), this);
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
}

module.exports = { Element, HTML_NS, SVG_NS };
