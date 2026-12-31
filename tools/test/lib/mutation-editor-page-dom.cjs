// tools/test/lib/mutation-editor-page-dom.cjs

/**
 * ==============================================================================
 * MODULE: Small Page Tree
 * DESCRIPTION:
 * The part of the DOM the personal hotstring editor uses, so that its real
 * scripts run whole in a vm context and a test reads what the user would see:
 * nodes, the HTML they are written from, the selectors the page asks for, the
 * focus and events that travel from the window to the target and back.
 *
 * FEATURES & RATIONALE:
 * 1. A disabled or inert element cannot take the focus, as in a browser.
 * 2. An inline on… attribute runs as the page's own code, through `run`.
 * ==============================================================================
 */

'use strict';

const { matches } = require('./mutation-editor-page-selectors.cjs');
const { parseInto, serialize } = require('./mutation-editor-page-html.cjs');

const FOCUSABLE_TAGS = new Set(['BUTTON', 'INPUT', 'SELECT', 'TEXTAREA', 'SUMMARY', 'A']);

/** A node of the tree. */
class Node {
	constructor(doc) {
		this.ownerDocument = doc;
		this.parentNode = null;
		this.childNodes = [];
	}
	get parentElement() {
		return this.parentNode && this.parentNode.nodeType === 1 ? this.parentNode : null;
	}
	get firstChild() {
		return this.childNodes[0] || null;
	}
	get previousSibling() {
		if (!this.parentNode) return null;
		return this.parentNode.childNodes[this.parentNode.childNodes.indexOf(this) - 1] || null;
	}
	get nextSibling() {
		if (!this.parentNode) return null;
		return this.parentNode.childNodes[this.parentNode.childNodes.indexOf(this) + 1] || null;
	}
	get isConnected() {
		let node = this;
		while (node.parentNode) node = node.parentNode;
		return node === this.ownerDocument;
	}
	contains(other) {
		for (let node = other; node; node = node.parentNode) if (node === this) return true;
		return false;
	}
	/** Puts a node (or a fragment's children) before `ref`, or last. */
	insertBefore(node, ref) {
		if (node.nodeType === 11) {
			[...node.childNodes].forEach((child) => this.insertBefore(child, ref));
			return node;
		}
		if (node.parentNode) node.parentNode.removeChild(node);
		const at = ref ? this.childNodes.indexOf(ref) : this.childNodes.length;
		if (at < 0) throw new Error('insertBefore: the reference is not a child');
		this.childNodes.splice(at, 0, node);
		node.parentNode = this;
		return node;
	}
	appendChild(node) {
		return this.insertBefore(node, null);
	}
	removeChild(node) {
		const at = this.childNodes.indexOf(node);
		if (at < 0) throw new Error('removeChild: not a child');
		this.childNodes.splice(at, 1);
		node.parentNode = null;
		this.ownerDocument.forgetFocusIn(node);
		return node;
	}
	remove() {
		if (this.parentNode) this.parentNode.removeChild(this);
	}
	toNode(value) {
		return typeof value === 'string' ? this.ownerDocument.createTextNode(value) : value;
	}
	append(...nodes) {
		nodes.forEach((node) => this.appendChild(this.toNode(node)));
	}
	prepend(...nodes) {
		const first = this.firstChild;
		nodes.forEach((node) => this.insertBefore(this.toNode(node), first));
	}
	replaceChildren(...nodes) {
		[...this.childNodes].forEach((child) => this.removeChild(child));
		this.append(...nodes);
	}
	get textContent() {
		return this.childNodes.map((child) => child.textContent).join('');
	}
	set textContent(value) {
		this.replaceChildren();
		if (value !== '' && value !== null) this.appendChild(this.ownerDocument.createTextNode(value));
	}
}

/** A text node. */
class Text extends Node {
	constructor(doc, data) {
		super(doc);
		this.nodeType = 3;
		this.data = String(data);
	}
	get textContent() {
		return this.data;
	}
	set textContent(value) {
		this.data = String(value);
	}
	get length() {
		return this.data.length;
	}
}

/** Nodes waiting to be inserted together. */
class Fragment extends Node {
	constructor(doc) {
		super(doc);
		this.nodeType = 11;
	}
}

/** Reflects a boolean attribute as a property. */
const flag = (name) => ({
	get() {
		return this.hasAttribute(name);
	},
	set(on) {
		if (on) this.setAttribute(name, '');
		else this.removeAttribute(name);
	}
});

/** Reflects a text attribute as a property. */
const text = (name, attribute = name) => ({
	get() {
		return this.getAttribute(attribute) || '';
	},
	set(value) {
		this.setAttribute(attribute, value);
	}
});

/** An element. */
class Element extends Node {
	constructor(doc, tag) {
		super(doc);
		this.nodeType = 1;
		this.tagName = tag.toUpperCase();
		this.attributes = new Map();
		this.listeners = [];
		this.style = Object.create({
			setProperty(name, value) {
				this[name] = value;
			}
		});
		this.offsetHeight = 20;
		this.offsetWidth = 100;
		this.clientHeight = 0;
		this.scrollTop = 0;
	}
	getAttribute(name) {
		return this.attributes.get(name) ?? null;
	}
	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}
	hasAttribute(name) {
		return this.getAttribute(name) !== null;
	}
	removeAttribute(name) {
		this.attributes.delete(name);
	}
	get classList() {
		const list = () => (this.getAttribute('class') || '').split(/\s+/).filter(Boolean);
		const save = (names) => this.setAttribute('class', names.join(' '));
		return {
			contains: (name) => list().includes(name),
			add: (...names) => save([...new Set([...list(), ...names])]),
			remove: (...names) => save(list().filter((n) => !names.includes(n))),
			toggle: (name, force) => {
				const on = force === undefined ? !list().includes(name) : !!force;
				save(on ? [...new Set([...list(), name])] : list().filter((n) => n !== name));
				return on;
			}
		};
	}
	get dataset() {
		const attribute = (key) => 'data-' + key.replace(/[A-Z]/g, (c) => '-' + c.toLowerCase());
		return new Proxy(
			{},
			{
				get: (_, key) =>
					this.hasAttribute(attribute(key)) ? this.getAttribute(attribute(key)) : undefined,
				set: (_, key, value) => (this.setAttribute(attribute(key), value), true)
			}
		);
	}
	get children() {
		return this.childNodes.filter((child) => child.nodeType === 1);
	}
	get options() {
		return this.querySelectorAll('option');
	}
	get value() {
		if (this.tagName === 'SELECT') {
			const options = this.options;
			const chosen =
				options.find((o) => o === this.picked) ||
				(this.picked === null
					? null
					: options.find((o) => o.hasAttribute('selected')) || options[0]);
			return chosen ? chosen.value : '';
		}
		if (this.tagName === 'OPTION') return this.getAttribute('value') ?? this.textContent;
		if (this.typed !== undefined) return this.typed;
		return this.getAttribute('value') || '';
	}
	set value(next) {
		if (this.tagName === 'SELECT')
			this.picked = this.options.find((o) => o.value === String(next)) || null;
		else if (this.tagName === 'OPTION') this.setAttribute('value', next);
		else this.typed = next === null ? '' : String(next);
	}
	get checked() {
		return this.ticked === undefined ? this.hasAttribute('checked') : this.ticked;
	}
	set checked(on) {
		this.ticked = !!on;
		if (this.tagName === 'INPUT' && this.getAttribute('type') === 'radio' && on)
			this.ownerDocument
				.querySelectorAll(`input[name="${this.getAttribute('name')}"]`)
				.forEach((other) => other !== this && (other.ticked = false));
	}
	get isContentEditable() {
		for (let node = this; node && node.nodeType === 1; node = node.parentNode) {
			const own = node.getAttribute('contenteditable');
			if (own !== null) return own === 'true' || own === '';
		}
		return false;
	}
	get innerHTML() {
		return this.childNodes.map(serialize).join('');
	}
	set innerHTML(html) {
		this.replaceChildren();
		parseInto(this, String(html));
	}
	insertAdjacentHTML(position, html) {
		if (position !== 'beforeend') throw new Error('insertAdjacentHTML: ' + position);
		parseInto(this, html);
	}
	matches(selector) {
		return matches(this, selector);
	}
	closest(selector) {
		for (let node = this; node && node.nodeType === 1; node = node.parentNode)
			if (matches(node, selector)) return node;
		return null;
	}
	querySelectorAll(selector) {
		const found = [];
		const walk = (node) =>
			node.childNodes.forEach((child) => {
				if (child.nodeType !== 1) return;
				if (matches(child, selector)) found.push(child);
				walk(child);
			});
		walk(this);
		return found;
	}
	querySelector(selector) {
		return this.querySelectorAll(selector)[0] || null;
	}
	addEventListener(type, fn, options) {
		const capture = options === true || !!(options && options.capture);
		if (this.listeners.some((l) => l.type === type && l.fn === fn && l.capture === capture)) return;
		this.listeners.push({ type, fn, capture, once: !!(options && options.once) });
	}
	removeEventListener(type, fn, options) {
		const capture = options === true || !!(options && options.capture);
		this.listeners = this.listeners.filter(
			(l) => !(l.type === type && l.fn === fn && l.capture === capture)
		);
	}
	dispatchEvent(event) {
		return this.ownerDocument.dispatch(this, event);
	}
	canFocus() {
		const focusable =
			FOCUSABLE_TAGS.has(this.tagName) ||
			this.getAttribute('contenteditable') === 'true' ||
			this.hasAttribute('tabindex');
		if (!focusable || this.disabled || !this.isConnected) return false;
		for (let node = this; node && node.nodeType === 1; node = node.parentNode)
			if (node.inert) return false;
		return true;
	}
	focus() {
		if (this.canFocus()) this.ownerDocument.moveFocus(this);
	}
	blur() {
		if (this.ownerDocument.activeElement === this) this.ownerDocument.moveFocus(null);
	}
	click(detail = 0) {
		if (this.disabled) return true;
		const kind = this.tagName === 'INPUT' ? this.getAttribute('type') : '';
		const box = kind === 'checkbox' || (kind === 'radio' && !this.checked);
		if (box) this.checked = !this.checked;
		const event = { type: 'click', detail, clientX: 0, clientY: 0 };
		const done = this.dispatchEvent(event);
		if (box) this.dispatchEvent({ type: 'change' });
		return done;
	}
	getBoundingClientRect() {
		return { left: 10, top: 20, right: 30, bottom: 40, width: 20, height: 20 };
	}
}

Object.defineProperties(Element.prototype, {
	hidden: flag('hidden'),
	disabled: flag('disabled'),
	inert: flag('inert'),
	open: flag('open'),
	id: text('id'),
	className: text('className', 'class'),
	title: text('title'),
	type: text('type'),
	name: text('name'),
	htmlFor: text('htmlFor', 'for'),
	contentEditable: text('contentEditable', 'contenteditable')
});

module.exports = { Node, Text, Element, Fragment };
