// tools/test/lib/mutation-editor-tools-selection.cjs

/**
 * ==============================================================================
 * MODULE: Caret and Selection for the Editor's Test DOM
 * DESCRIPTION:
 * The Range and Selection the hotstring editor's rich fields use, over the small
 * DOM of comparer-dom.cjs: a caret in a text or element node, insertion and
 * deletion inside one node. A range that spans two nodes is refused, so a test
 * cannot pass on a deletion this file does not really do.
 * ==============================================================================
 */

'use strict';

const lengthOf = (node) => (node.nodeType === 3 ? node.data.length : node.childNodes.length);
const indexOf = (node) => node.parentNode.childNodes.indexOf(node);

/** A range of the test DOM. */
class Range {
	constructor(document) {
		this.document = document;
		this.startContainer = this.endContainer = document;
		this.startOffset = this.endOffset = 0;
	}

	get collapsed() {
		return this.startContainer === this.endContainer && this.startOffset === this.endOffset;
	}

	get commonAncestorContainer() {
		for (let node = this.startContainer; node; node = node.parentNode)
			if (node.contains(this.endContainer)) return node;
		return null;
	}

	setStart(node, offset) {
		if (offset > lengthOf(node)) throw new Error('IndexSizeError: offset beyond the node');
		this.startContainer = node;
		this.startOffset = offset;
		if (this.endContainer === this.document) this.setEnd(node, offset);
	}

	setEnd(node, offset) {
		if (offset > lengthOf(node)) throw new Error('IndexSizeError: offset beyond the node');
		this.endContainer = node;
		this.endOffset = offset;
	}

	setStartBefore(node) {
		this.setStart(node.parentNode, indexOf(node));
	}

	setStartAfter(node) {
		this.setStart(node.parentNode, indexOf(node) + 1);
	}

	collapse(toStart) {
		if (toStart) this.setEnd(this.startContainer, this.startOffset);
		else {
			this.startContainer = this.endContainer;
			this.startOffset = this.endOffset;
		}
	}

	selectNodeContents(node) {
		this.startContainer = this.endContainer = node;
		this.startOffset = 0;
		this.endOffset = lengthOf(node);
	}

	deleteContents() {
		if (this.collapsed) return;
		const node = this.startContainer;
		if (node !== this.endContainer) throw new Error('test range: it spans two nodes');
		if (node.nodeType === 3)
			node.data = node.data.slice(0, this.startOffset) + node.data.slice(this.endOffset);
		else
			for (const child of node.childNodes.slice(this.startOffset, this.endOffset)) child.remove();
		this.collapse(true);
	}

	insertNode(added) {
		const wasCollapsed = this.collapsed;
		let parent = this.startContainer;
		let before;
		if (parent.nodeType === 3) {
			const rest = this.document.createTextNode(parent.data.slice(this.startOffset));
			parent.data = parent.data.slice(0, this.startOffset);
			parent.parentNode.insertBefore(rest, parent.nextSibling);
			before = rest;
			parent = rest.parentNode;
		} else before = parent.childNodes[this.startOffset] || null;
		const last = added.nodeType === 11 ? added.lastChild : added;
		parent.insertBefore(added, before);
		// As in a browser, a caret grows around what is inserted at it.
		if (wasCollapsed && last) this.setEnd(last.parentNode, indexOf(last) + 1);
	}

	getBoundingClientRect() {
		return { left: 10, top: 20, right: 12, bottom: 36, width: 2, height: 16 };
	}

	toString() {
		if (this.startContainer !== this.endContainer || this.startContainer.nodeType !== 3) return '';
		return this.startContainer.data.slice(this.startOffset, this.endOffset);
	}
}

/** The one selection of a page. */
class Selection {
	constructor() {
		this.range = null;
	}

	get rangeCount() {
		return this.range ? 1 : 0;
	}

	get isCollapsed() {
		return !this.range || this.range.collapsed;
	}

	get focusNode() {
		return this.range ? this.range.endContainer : null;
	}

	get focusOffset() {
		return this.range ? this.range.endOffset : 0;
	}

	getRangeAt() {
		if (!this.range) throw new Error('IndexSizeError: no range');
		return this.range;
	}

	removeAllRanges() {
		this.range = null;
	}

	addRange(range) {
		this.range = range;
	}

	toString() {
		return this.range ? this.range.toString() : '';
	}
}

module.exports = { Range, Selection };
