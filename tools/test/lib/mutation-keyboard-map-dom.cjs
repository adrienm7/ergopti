// tools/test/lib/mutation-keyboard-map-dom.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Document
 * DESCRIPTION:
 * A small document for « My keyboard » outside a browser: it parses the real
 * markup and keeps the browser rules the page leans on: bubbling events, focus,
 * radio groups, the selectors it asks for and the matrix of a translated group.
 * ==============================================================================
 */

'use strict';

const VOID_TAGS = new Set(['meta', 'link', 'input', 'img', 'br']);
const FOCUSABLE_TAGS = new Set(['button', 'input', 'select']);
const COMPOUND = /^([a-z][\w-]*)?((?:[#.][\w-]+|\[[\w-]+(?:="[^"]*")?\]|:checked)*)$/;
const PART = /([#.])([\w-]+)|\[([\w-]+)(?:="([^"]*)")?\]|(:checked)/g;

// ===================================
// ===================================
// ======= 1/ Selectors ==============
// ===================================
// ===================================

/** One compound selector as a predicate; one it does not know is refused. */
function compound(selector) {
	const found = COMPOUND.exec(selector);
	if (!found || selector === '') throw new Error(`SyntaxError: ${selector}`);
	const [, tag, rest] = found;
	const parts = [...rest.matchAll(PART)];
	return (node) =>
		(!tag || node.tag === tag) &&
		parts.every(([, sign, name, attribute, value, checked]) => {
			if (checked) return node.checked === true;
			if (attribute)
				return value === undefined
					? node.attributes.has(attribute)
					: node.getAttribute(attribute) === value;
			return sign === '#' ? node.id === name : node.classList.contains(name);
		});
}

/** A selector with descendant combinators. */
function compile(selector) {
	const steps = selector
		.trim()
		.split(/\s+(?![^[]*\])/)
		.map(compound);
	const last = steps.pop();
	return (node) => {
		if (!last(node)) return false;
		let at = node.parentNode;
		for (let index = steps.length - 1; index >= 0; index -= 1) {
			while (at && !steps[index](at)) at = at.parentNode;
			if (!at) return false;
			at = at.parentNode;
		}
		return true;
	};
}

// =================================
// =================================
// ======= 2/ Elements =============
// =================================
// =================================

class Element {
	constructor(tag, document) {
		this.tag = tag;
		this.ownerDocument = document;
		this.attributes = new Map();
		this.childNodes = [];
		this.parentNode = null;
		this.listeners = {};
		this.typed = '';
		this.isChecked = false;
		this.selected = 0;
		this.scrollWidth = 0;
		this.clientWidth = 0;
	}

	get children() {
		return this.childNodes.filter((node) => node instanceof Element);
	}

	get descendants() {
		return this.children.flatMap((child) => [child, ...child.descendants]);
	}

	get isConnected() {
		let at = this;
		while (at.parentNode) at = at.parentNode;
		return at === this.ownerDocument.root;
	}

	getAttribute(name) {
		return this.attributes.has(name) ? this.attributes.get(name) : null;
	}

	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}

	get id() {
		return this.getAttribute('id') || '';
	}

	set id(value) {
		this.setAttribute('id', value);
	}

	get className() {
		return this.getAttribute('class') || '';
	}

	get classList() {
		return { contains: (name) => this.className.split(/\s+/).includes(name) };
	}

	get hidden() {
		return this.attributes.has('hidden');
	}

	set hidden(on) {
		if (on) this.setAttribute('hidden', '');
		else this.attributes.delete('hidden');
	}

	get type() {
		return this.getAttribute('type') || '';
	}

	get name() {
		return this.getAttribute('name') || '';
	}

	get checked() {
		return this.isChecked;
	}

	set checked(on) {
		this.isChecked = Boolean(on);
		if (!on || this.type !== 'radio') return;
		for (const other of this.ownerDocument.root.descendants)
			if (other !== this && other.type === 'radio' && other.name === this.name)
				other.isChecked = false;
	}

	get value() {
		if (this.tag === 'option') return this.getAttribute('value') ?? this.textContent;
		if (this.tag === 'select') return this.children[this.selected]?.value ?? '';
		return this.getAttribute('value') !== null && this.type === 'radio'
			? this.getAttribute('value')
			: this.typed;
	}

	set value(value) {
		if (this.tag === 'select')
			this.selected = this.children.findIndex((option) => option.value === String(value));
		else this.typed = String(value);
	}

	get dataset() {
		return new Proxy(this, {
			get: (node, key) =>
				node.attributes.get(`data-${key.replace(/[A-Z]/g, (c) => `-${c.toLowerCase()}`)}`)
		});
	}

	get transform() {
		const [e, f] = /translate\(([-\d.]+)[ ,]([-\d.]+)\)/
			.exec(this.getAttribute('transform'))
			.slice(1)
			.map(Number);
		return { baseVal: { consolidate: () => ({ matrix: { e, f } }) } };
	}

	get textContent() {
		return this.childNodes
			.map((node) => (node instanceof Element ? node.textContent : node))
			.join('');
	}

	set textContent(value) {
		this.replaceChildren(String(value));
	}

	detach(node) {
		if (node instanceof Element && node.parentNode)
			node.parentNode.childNodes = node.parentNode.childNodes.filter((other) => other !== node);
		if (node instanceof Element) node.parentNode = null;
	}

	/** A node, or its text as the browser would add it. */
	adopt(node) {
		if (!(node instanceof Element)) return String(node);
		this.detach(node);
		node.parentNode = this;
		return node;
	}

	append(...nodes) {
		for (const node of nodes) this.childNodes.push(this.adopt(node));
	}

	insertBefore(node, before) {
		const child = this.adopt(node);
		const at = before === null ? this.childNodes.length : this.childNodes.indexOf(before);
		if (at < 0) throw new Error('insertBefore: not a child');
		this.childNodes.splice(at, 0, child);
		return node;
	}

	remove() {
		this.detach(this);
	}

	replaceChildren(...nodes) {
		for (const child of this.children) child.parentNode = null;
		this.childNodes = [];
		this.append(...nodes);
	}

	querySelectorAll(selector) {
		return this.descendants.filter(compile(selector));
	}

	querySelector(selector) {
		return this.querySelectorAll(selector)[0] || null;
	}

	closest(selector) {
		const matches = compile(selector);
		for (let at = this; at; at = at.parentNode) if (matches(at)) return at;
		return null;
	}

	contains(node) {
		return node === this || this.descendants.includes(node);
	}

	addEventListener(type, listener) {
		(this.listeners[type] = this.listeners[type] || []).push(listener);
	}

	focus() {
		if (!FOCUSABLE_TAGS.has(this.tag) && !this.attributes.has('tabindex')) return;
		for (let at = this; at; at = at.parentNode) if (at.hidden) return;
		if (this.isConnected) this.ownerDocument.focused = this;
	}
}

// =================================
// =================================
// ======= 3/ Document =============
// =================================
// =================================

class Document {
	constructor(html) {
		this.root = new Element('#document', this);
		this.body = null;
		this.listeners = {};
		this.focused = null;
		this.parse(html);
	}

	parse(html) {
		const stack = [this.root];
		for (const [, close, tag, attributes, text] of html.matchAll(
			/<!--[^]*?-->|<!doctype[^>]*>|<(\/?)([a-z][a-z0-9]*)([^>]*)>|([^<]+)/g
		)) {
			const parent = stack[stack.length - 1];
			if (text !== undefined) {
				if (text.trim() !== '') parent.append(text.trim());
			} else if (close) {
				if (stack.pop().tag !== tag) throw new Error(`unbalanced </${tag}>`);
			} else if (tag) {
				const node = this.createElement(tag);
				for (const [, name, value] of attributes.matchAll(/([\w-]+)(?:="([^"]*)")?/g))
					node.setAttribute(name, value ?? '');
				parent.append(node);
				if (tag === 'body') this.body = node;
				if (!VOID_TAGS.has(tag)) stack.push(node);
			}
		}
	}

	/** As in a browser, the body holds the focus when no control does. */
	get activeElement() {
		return this.focused && this.focused.isConnected ? this.focused : this.body;
	}

	createElement(tag) {
		return new Element(tag, this);
	}

	createElementNS(namespace, tag) {
		if (namespace !== 'http://www.w3.org/2000/svg')
			throw new Error(`createElementNS: ${namespace} draws nothing`);
		const node = new Element(tag, this);
		node.namespaceURI = namespace;
		return node;
	}

	getElementById(id) {
		return this.root.descendants.find((node) => node.id === id) || null;
	}

	querySelectorAll(selector) {
		return this.root.querySelectorAll(selector);
	}

	querySelector(selector) {
		return this.root.querySelector(selector);
	}

	addEventListener(type, listener) {
		(this.listeners[type] = this.listeners[type] || []).push(listener);
	}
}

/** Dispatches a bubbling event, then lets the document hear it. */
function dispatch(target, type, init = {}) {
	const event = { type, target, ...init };
	for (let at = target; at; at = at.parentNode)
		for (const listener of at.listeners?.[type] || []) listener.call(at, event);
	for (const listener of target.ownerDocument?.listeners[type] || [])
		listener.call(target.ownerDocument, event);
	return event;
}

/** Numbers in a drawing, to three decimals, so that float noise is not a difference. */
const tidy = (text) =>
	String(text).replace(/-?\d+\.\d+(?:e-?\d+)?/g, (n) => String(Math.round(n * 1000) / 1000));

module.exports = { Document, Element, dispatch, tidy };
