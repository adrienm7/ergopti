// tools/test/lib/mutation-editor-page-range.cjs

/**
 * ==============================================================================
 * MODULE: Small Page Tree — Range and Selection
 * DESCRIPTION:
 * The caret of the rich fields: a range between two points of the tree, which
 * deletes and inserts as the DOM does (inserting into a text splits it), and the
 * one selection of the page.
 * ==============================================================================
 */

'use strict';

const indexOf = (node) => node.parentNode.childNodes.indexOf(node);
const lengthOf = (node) => (node.nodeType === 3 ? node.data.length : node.childNodes.length);

/** A range between two points of the tree. */
class Range {
	constructor(doc) {
		this.doc = doc;
		this.startContainer = this.endContainer = doc.body;
		this.startOffset = this.endOffset = 0;
	}
	get collapsed() {
		return this.startContainer === this.endContainer && this.startOffset === this.endOffset;
	}
	get commonAncestorContainer() {
		for (let node = this.startContainer; ; node = node.parentNode)
			if (node.contains(this.endContainer)) return node;
	}
	check(node, offset) {
		if (offset < 0 || offset > lengthOf(node))
			throw new RangeError(`range offset ${offset} outside 0..${lengthOf(node)}`);
	}
	setStart(node, offset) {
		this.check(node, offset);
		this.startContainer = node;
		this.startOffset = offset;
	}
	setEnd(node, offset) {
		this.check(node, offset);
		this.endContainer = node;
		this.endOffset = offset;
	}
	setStartAfter(node) {
		this.setStart(node.parentNode, indexOf(node) + 1);
	}
	setStartBefore(node) {
		this.setStart(node.parentNode, indexOf(node));
	}
	collapse(toStart) {
		if (toStart) [this.endContainer, this.endOffset] = [this.startContainer, this.startOffset];
		else [this.startContainer, this.startOffset] = [this.endContainer, this.endOffset];
	}
	selectNodeContents(node) {
		this.setStart(node, 0);
		this.setEnd(node, lengthOf(node));
	}
	/** Deletes what the range covers inside one container. */
	deleteContents() {
		if (this.collapsed) return;
		if (this.startContainer !== this.endContainer) {
			// Every child of one element: what a selection of a whole field covers.
			throw new Error('deleteContents across containers is not modeled');
		}
		const node = this.startContainer;
		if (node.nodeType === 3)
			node.data = node.data.slice(0, this.startOffset) + node.data.slice(this.endOffset);
		else
			node.childNodes
				.slice(this.startOffset, this.endOffset)
				.forEach((child) => node.removeChild(child));
		this.shiftSelection(node);
		this.collapse(true);
	}
	/** The caret follows a deletion before it, as a browser's live range does. */
	shiftSelection(node) {
		const caret = this.doc.selection.range;
		if (!caret || caret === this) return;
		const { startOffset: from, endOffset: to } = this;
		const moved = (offset) => (offset > to ? offset - (to - from) : Math.min(offset, from));
		if (caret.startContainer === node) caret.startOffset = moved(caret.startOffset);
		if (caret.endContainer === node) caret.endOffset = moved(caret.endOffset);
	}
	/** Inserts a node or a fragment at the start point; the range then covers it. */
	insertNode(node) {
		const wasCollapsed = this.collapsed;
		let parent = this.startContainer;
		let ref;
		if (parent.nodeType === 3) {
			const rest = this.doc.createTextNode(parent.data.slice(this.startOffset));
			parent.data = parent.data.slice(0, this.startOffset);
			parent.parentNode.insertBefore(rest, parent.nextSibling);
			ref = rest;
			parent = parent.parentNode;
		} else ref = parent.childNodes[this.startOffset] || null;
		parent.insertBefore(node, ref);
		if (!wasCollapsed) return;
		this.endContainer = parent;
		this.endOffset = ref ? indexOf(ref) : parent.childNodes.length;
	}
	getBoundingClientRect() {
		return { left: 100, top: 200, right: 101, bottom: 216 };
	}
	toString() {
		if (this.collapsed) return '';
		const node = this.startContainer;
		if (node === this.endContainer && node.nodeType === 3)
			return node.data.slice(this.startOffset, this.endOffset);
		return node.textContent;
	}
}

/** The one selection of a page. */
class Selection {
	constructor(doc) {
		this.doc = doc;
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
	getRangeAt(index) {
		if (index !== 0 || !this.range) throw new Error('no range at ' + index);
		return this.range;
	}
	removeAllRanges() {
		this.range = null;
	}
	addRange(range) {
		if (!this.range) this.range = range;
	}
	toString() {
		return this.range ? this.range.toString() : '';
	}
}

module.exports = { Range, Selection };
