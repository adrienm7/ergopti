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

const {
	Document: BaseDocument
} = require('../ui-pages/support/mutation-user-workflows-document.cjs');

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

// The tree, attributes and classes are those of the workflow editor's document;
// its element class is not exported, so it is read off one of its elements.
const BaseElement = Object.getPrototypeOf(new BaseDocument('').createElement('div')).constructor;

class Element extends BaseElement {
	constructor(tag, document) {
		super(tag, document);
		this.isChecked = false;
		this.scrollWidth = 0;
		this.clientWidth = 0;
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

	/** A radio answers its value attribute, every other control as usual. */
	get value() {
		if (this.type === 'radio' && this.getAttribute('value') !== null)
			return this.getAttribute('value');
		return super.value;
	}

	set value(value) {
		super.value = value;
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

	querySelectorAll(selector) {
		return this.descendants.filter(compile(selector));
	}

	closest(selector) {
		const matches = compile(selector);
		for (let at = this; at; at = at.parentNode) if (matches(at)) return at;
		return null;
	}

	contains(node) {
		return node === this || this.descendants.includes(node);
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

class Document extends BaseDocument {
	constructor(html) {
		super('');
		// Read again with this document's own elements.
		this.root = new Element('#document', this);
		this.parse(html);
		this.body = this.root.descendants.find((node) => node.tag === 'body') || null;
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
