// tools/test/lib/comparer-dom-nodes.cjs

/**
 * ==============================================================================
 * MODULE: Nodes of the Comparer's Test DOM
 * DESCRIPTION:
 * The tree: insertion, removal, traversal, queries and the text, comment and
 * fragment nodes.
 * ==============================================================================
 */

'use strict';

const util = require('node:util');
const { EventTarget } = require('./comparer-dom-events.cjs');
const { matchesSelector } = require('./comparer-dom-selectors.cjs');

class Node extends EventTarget {
	/** A failed assertion names a node in one line: printing its tree exhausts memory. */
	[util.inspect.custom]() {
		const id = this.getAttribute && this.getAttribute('id');
		return `<${this.localName || this.constructor.name}${id ? ` id=${id}` : ''}>`;
	}

	constructor(document) {
		super();
		// Kept out of sight: an assertion's diff writes every enumerable property
		// and ignores the line above, and a link to the tree writes the page.
		const link = (value) => ({ value, writable: true, enumerable: false });
		Object.defineProperties(this, {
			ownerDocument: link(document),
			parentNode: link(null),
			childNodes: link([])
		});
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

	getRootNode() {
		let node = this;
		while (node.parentNode) node = node.parentNode;
		return node;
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

module.exports = { Node, Text, Comment, Fragment };
