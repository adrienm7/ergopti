// tools/test/ui-pages/support/mutation-prompt-editor-page.cjs

/**
 * ==============================================================================
 * MODULE: Prompt Editor Page Double
 * DESCRIPTION:
 * A small DOM with live text, ranges and selection that runs the real prompt
 * editor script outside a browser, for the mutation-grade page tests.
 *
 * FEATURES & RATIONALE:
 * 1. Real sources: host_bridge.js and prompt_editor/script.js run unchanged in a
 *    vm context; the element ids come from the real index.html.
 * 2. Ranges follow the DOM standard where the script depends on it: insertNode
 *    splits a text node, deleteContents moves the live selection, an empty
 *    selection refuses getRangeAt, and events bubble until stopPropagation.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { createClassList } = require('../../support/class-list.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const UI = shared('ui');

/** Shared members of every node. */
class Node {
	constructor(nodeType) {
		this.nodeType = nodeType;
		this.parentNode = null;
		this.childNodes = [];
		this.listeners = {};
	}
	get parentElement() {
		return this.parentNode && this.parentNode.nodeType === 1 ? this.parentNode : null;
	}
	get previousSibling() {
		if (!this.parentNode) return null;
		return this.parentNode.childNodes[this.index() - 1] || null;
	}
	get nextSibling() {
		if (!this.parentNode) return null;
		return this.parentNode.childNodes[this.index() + 1] || null;
	}
	get textContent() {
		return this.childNodes.map((child) => child.textContent).join('');
	}
	set textContent(value) {
		this.childNodes.forEach((child) => (child.parentNode = null));
		this.childNodes = [];
		if (String(value) !== '') this.appendChild(new Text(String(value)));
	}
	index() {
		return this.parentNode.childNodes.indexOf(this);
	}
	contains(other) {
		for (let node = other; node; node = node.parentNode) if (node === this) return true;
		return false;
	}
	insertBefore(child, reference) {
		if (child.nodeType === 11) {
			for (const node of [...child.childNodes]) this.insertBefore(node, reference);
			return child;
		}
		if (child.parentNode) child.parentNode.removeChild(child);
		const at = reference ? this.childNodes.indexOf(reference) : this.childNodes.length;
		this.childNodes.splice(at, 0, child);
		child.parentNode = this;
		return child;
	}
	appendChild(child) {
		return this.insertBefore(child, null);
	}
	removeChild(child) {
		const at = this.childNodes.indexOf(child);
		if (at < 0) throw new Error('NotFoundError: not a child');
		this.childNodes.splice(at, 1);
		child.parentNode = null;
		return child;
	}
	addEventListener(type, handler) {
		(this.listeners[type] = this.listeners[type] || []).push(handler);
	}
}

/** A text node. */
class Text extends Node {
	constructor(data) {
		super(3);
		this.data = data;
	}
	get textContent() {
		return this.data;
	}
	set textContent(value) {
		this.data = String(value);
	}
}

/** An element with classes, attributes, data and inline style. */
class Element extends Node {
	constructor(tag, doc) {
		super(1);
		this.doc = doc;
		this.tagName = tag.toUpperCase();
		this.attributes = {};
		this.dataset = {};
		this.style = {};
		this.classList = createClassList();
		this.value = '';
		this.id = '';
		this.focusCount = 0;
	}
	get className() {
		return this.classList.value;
	}
	set className(value) {
		this.classList = createClassList(value);
	}
	get innerHTML() {
		const escape = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;');
		return this.childNodes
			.map((node) => {
				if (node.nodeType === 3) return escape(node.data);
				const tag = node.tagName.toLowerCase();
				return `<${tag}>${node.innerHTML}</${tag}>`;
			})
			.join('');
	}
	set innerHTML(value) {
		this.textContent = value;
	}
	setAttribute(name, value) {
		this.attributes[name] = String(value);
	}
	getAttribute(name) {
		return name in this.attributes ? this.attributes[name] : null;
	}
	removeAttribute(name) {
		delete this.attributes[name];
	}
	focus() {
		this.focusCount++;
	}
}

/** Offsets of a boundary: characters in a text node, children elsewhere. */
const lengthOf = (node) => (node.nodeType === 3 ? node.data.length : node.childNodes.length);

/** A range; collapse and setStartAfter behave as the DOM standard says. */
class Range {
	constructor(doc) {
		this.doc = doc;
		this.startContainer = this.endContainer = doc;
		this.startOffset = this.endOffset = 0;
		this.rect = { left: 0, bottom: 0 };
	}
	get collapsed() {
		return this.startContainer === this.endContainer && this.startOffset === this.endOffset;
	}
	get commonAncestorContainer() {
		let node = this.startContainer;
		while (!node.contains(this.endContainer)) node = node.parentNode;
		return node;
	}
	check(node, offset) {
		if (offset < 0 || offset > lengthOf(node)) throw new Error('IndexSizeError: bad offset');
	}
	setStart(node, offset) {
		this.check(node, offset);
		const keepEnd = this.endContainer === node && this.endOffset >= offset;
		this.startContainer = node;
		this.startOffset = offset;
		if (!keepEnd) this.collapse(true);
	}
	setEnd(node, offset) {
		this.check(node, offset);
		this.endContainer = node;
		this.endOffset = offset;
	}
	setStartAfter(node) {
		this.startContainer = node.parentNode;
		this.startOffset = node.index() + 1;
		// A fresh range lies before every node of the editor, so its end follows.
		if (this.endContainer === this.doc) this.collapse(true);
	}
	collapse(toStart) {
		if (toStart) {
			this.endContainer = this.startContainer;
			this.endOffset = this.startOffset;
		} else {
			this.startContainer = this.endContainer;
			this.startOffset = this.endOffset;
		}
	}
	deleteContents() {
		if (this.collapsed) return;
		const node = this.startContainer;
		if (node !== this.endContainer) throw new Error('This double deletes inside one node only');
		const start = this.startOffset;
		const end = this.endOffset;
		if (node.nodeType === 3) node.data = node.data.slice(0, start) + node.data.slice(end);
		else for (const child of node.childNodes.slice(start, end)) node.removeChild(child);
		const live = this.doc.selection.range;
		if (live && live !== this) {
			for (const side of ['start', 'end']) {
				if (live[side + 'Container'] !== node) continue;
				const offset = live[side + 'Offset'];
				if (offset > start) live[side + 'Offset'] = offset >= end ? offset - (end - start) : start;
			}
		}
		this.collapse(true);
	}
	insertNode(node) {
		const wasCollapsed = this.collapsed;
		let parent = this.startContainer;
		let reference;
		if (parent.nodeType === 3) {
			const head = parent;
			const tail = new Text(head.data.slice(this.startOffset));
			head.data = head.data.slice(0, this.startOffset);
			parent = head.parentNode;
			parent.insertBefore(tail, head.nextSibling);
			reference = tail;
		} else reference = parent.childNodes[this.startOffset] || null;
		const count = node.nodeType === 11 ? node.childNodes.length : 1;
		const at = reference ? reference.index() : parent.childNodes.length;
		parent.insertBefore(node, reference);
		if (wasCollapsed) {
			// The standard leaves the start where it was and ends after the insertion.
			if (this.startContainer.nodeType !== 3) this.startOffset = at;
			this.endContainer = parent;
			this.endOffset = at + count;
		}
	}
	getBoundingClientRect() {
		return this.rect;
	}
}

/** The document, its body and the one selection. */
class Document extends Node {
	constructor() {
		super(9);
		this.title = '';
		this.body = new Element('body', this);
		this.appendChild(this.body);
		const doc = this;
		this.selection = {
			range: null,
			get rangeCount() {
				return this.range ? 1 : 0;
			},
			get isCollapsed() {
				return this.range ? this.range.collapsed : true;
			},
			getRangeAt(index) {
				if (index !== 0 || !this.range) throw new Error('IndexSizeError: no range');
				return this.range;
			},
			removeAllRanges() {
				this.range = null;
			},
			addRange(range) {
				if (!this.range) this.range = range;
			}
		};
		this.createElement = (tag) => new Element(tag, doc);
		this.createTextNode = (data) => new Text(String(data));
		this.createDocumentFragment = () => new Node(11);
		this.createRange = () => new Range(doc);
	}
	find(predicate, node = this, found = []) {
		for (const child of node.childNodes) {
			if (child.nodeType === 1 && predicate(child)) found.push(child);
			this.find(predicate, child, found);
		}
		return found;
	}
	getElementById(id) {
		return this.find((element) => element.id === id)[0] || null;
	}
	querySelectorAll(selector) {
		if (!selector.startsWith('.')) return [];
		return this.find((element) => element.classList.contains(selector.slice(1)));
	}
}

/** Dispatches an event that bubbles up to the document. */
function fire(target, type, init = {}) {
	const event = {
		type,
		target,
		defaultPrevented: false,
		stopped: false,
		preventDefault() {
			this.defaultPrevented = true;
		},
		stopPropagation() {
			this.stopped = true;
		},
		...init
	};
	for (let node = target; node && !event.stopped; node = node.parentNode) {
		for (const handler of node.listeners[type] || []) handler(event);
	}
	return event;
}

/** The elements of the loaded page and the gestures a test makes on them. */
function editorTools(document) {
	const byId = (id) => document.getElementById(id);
	const editor = byId('e-out');
	const popup = byId('ac-popup');
	const placeholder = byId('e-out-ph');

	/** A readable form of one node: plain strings for text, markers otherwise. */
	const describe = (node) => {
		if (node.nodeType === 3) return node.data;
		if (node.classList.contains('token-chip')) return `[${node.dataset.token}]`;
		return `<${node.tagName.toLowerCase()}>`;
	};
	const contents = (node = editor) => Array.from(node.childNodes, describe);

	const text = (data) => document.createTextNode(data);
	const element = (tag, ...children) => {
		const created = document.createElement(tag);
		children.forEach((child) => created.appendChild(child));
		return created;
	};

	/** Replaces the editor's children. */
	const fill = (...children) => {
		editor.textContent = '';
		children.forEach((child) => editor.appendChild(child));
		return children;
	};

	/** Puts the selection at a boundary, or over two. */
	const select = (node, offset, endOffset = offset, endNode = node) => {
		const range = document.createRange();
		range.startContainer = node;
		range.startOffset = offset;
		range.endContainer = endNode;
		range.endOffset = endOffset;
		document.selection.range = range;
		return range;
	};

	/** The caret as [container, offset]; fails on a missing or open selection. */
	const caret = () => {
		const range = document.selection.getRangeAt(0);
		if (!range.collapsed) throw new Error('The selection is not collapsed');
		return [range.startContainer, range.startOffset];
	};

	/** Text in the editor with the caret at its end, as after typing it. */
	const type = (data) => {
		const [node] = fill(text(data));
		select(node, data.length);
		return node;
	};
	return {
		editor,
		popup,
		placeholder,
		byId,
		contents,
		text,
		element,
		fill,
		select,
		caret,
		fire,
		type
	};
}

/**
 * Loads the page: index.html's ids, the host bridge and the editor script.
 * @returns {object} The context, its elements and the helpers of a test.
 */
function loadPage() {
	const document = new Document();
	const html = fs.readFileSync(path.join(UI, 'prompt_editor/index.html'), 'utf8');
	for (const match of html.matchAll(/<(\w+)[^>]*?\sid="([^"]+)"/g)) {
		const element = document.createElement(match[1]);
		element.id = match[2];
		document.body.appendChild(element);
	}
	const messages = [];
	const alerts = [];
	const timers = [];
	const sandbox = withMutant({
		console,
		document,
		alert: (text) => alerts.push(text),
		setTimeout: (run, delay) => timers.push({ run, delay }),
		getSelection: () => document.selection,
		webkit: {
			messageHandlers: {
				prompt_bridge: {
					postMessage: (message) => messages.push(JSON.parse(JSON.stringify(message)))
				}
			}
		}
	});
	sandbox.window = sandbox;
	const context = vm.createContext(sandbox);
	for (const file of ['host_bridge.js', 'prompt_editor/script.js']) {
		const filename = path.join(UI, file);
		vm.runInContext(fs.readFileSync(filename, 'utf8'), context, { filename });
	}

	const tools = editorTools(document);
	const { popup } = tools;

	return {
		context,
		document,
		messages,
		alerts,
		timers,
		...tools,
		options: () => Array.from(popup.childNodes, (option) => option.textContent),
		active: () =>
			Array.from(popup.childNodes).findIndex((option) => option.classList.contains('active')),
		open: () => popup.classList.contains('on')
	};
}

module.exports = { loadPage };
