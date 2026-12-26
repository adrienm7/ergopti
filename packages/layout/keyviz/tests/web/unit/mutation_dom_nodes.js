// packages/layout/keyviz/tests/web/unit/mutation_dom_nodes.js

/**
 * ==============================================================================
 * MODULE: DOM For Mount Tests
 * DESCRIPTION:
 * The part of the browser that src/web/ uses, for Node tests: this package has
 * no dependency and no DOM library is installed. It follows the DOM standard
 * where the board depends on it, and knows nothing of keyviz.
 *
 * FEATURES & RATIONALE:
 * 1. The page is an input: a test says where elements are (document.layout),
 *    their computed styles (document.computed) and what a font measures
 *    (document.measure). Nothing here decides an answer for the board.
 * 2. An exception thrown by a listener leaves dispatchEvent, so that a test
 *    sees it; a browser would only report it.
 * 3. Mutation records are queued as the standard says (a class written again
 *    with the same value is a record), and delivered in a microtask.
 * ==============================================================================
 */

const HTML_NS = 'http://www.w3.org/1999/xhtml';
const SVG_NS = 'http://www.w3.org/2000/svg';

/** An empty name is refused, as by createElement and setAttribute. */
function checkName(name) {
	if (!/^[A-Za-z_][\w:.-]*$/.test(name))
		throw new Error(`InvalidCharacterError: the name « ${name} »`);
}

// ================================
// ================================
// ======= 1/ Event Targets =======
// ================================
// ================================

/** An event, with whatever a test says of the pointer or the key. */
class FakeEvent {
	constructor(type, init = {}) {
		Object.assign(this, { bubbles: true, cancelable: true, ...init, type });
		this.defaultPrevented = false;
		this.stopped = false;
	}

	preventDefault() {
		if (this.cancelable) this.defaultPrevented = true;
	}

	stopPropagation() {
		this.stopped = true;
	}
}

/** What listens to events: a node, the document, its fonts. */
class Target {
	constructor() {
		this.listeners = [];
		this.parentNode = null;
	}

	addEventListener(type, listener, capture = false) {
		const same = (item) =>
			item.type === type && item.listener === listener && item.capture === capture;
		if (!this.listeners.some(same)) this.listeners.push({ type, listener, capture });
	}

	removeEventListener(type, listener, capture = false) {
		this.listeners = this.listeners.filter(
			(item) => !(item.type === type && item.listener === listener && item.capture === capture)
		);
	}

	dispatchEvent(event) {
		event.target = this;
		const above = [];
		for (let node = this.parentNode; node; node = node.parentNode) above.push(node);
		const run = (node, capture) => {
			if (event.stopped) return;
			for (const item of [...node.listeners])
				if (item.type === event.type && item.capture === capture) item.listener.call(node, event);
		};
		for (const node of [...above].reverse()) run(node, true);
		run(this, true);
		run(this, false);
		if (event.bubbles) for (const node of above) run(node, false);
		return !event.defaultPrevented;
	}
}

// ============================
// ============================
// ======= 2/ Mutations =======
// ============================
// ============================

const observers = new Set();

/** Queues a record for every observer that watches this change. */
function record(target, type, oldValue = null) {
	for (const observer of observers) observer.queue({ target, type, oldValue });
}

/** MutationObserver, for one or more observed roots. */
class FakeMutationObserver {
	constructor(callback) {
		this.callback = callback;
		this.watched = [];
		this.records = [];
	}

	observe(root, options) {
		if (!options.attributes && !options.characterData && !options.childList)
			throw new TypeError('MutationObserver: nothing to observe');
		this.watched.push({ root, options });
		observers.add(this);
	}

	queue(item) {
		const seen = this.watched.some(
			({ root, options }) =>
				options[item.type] === true &&
				(item.target === root || (options.subtree === true && root.contains(item.target)))
		);
		if (!seen) return;
		if (this.records.length === 0)
			queueMicrotask(() => {
				const records = this.takeRecords();
				if (records.length) this.callback(records, this);
			});
		this.records.push(item);
	}

	takeRecords() {
		return this.records.splice(0);
	}

	disconnect() {
		this.watched = [];
		this.records = [];
		observers.delete(this);
	}
}

// ========================
// ========================
// ======= 3/ Nodes =======
// ========================
// ========================

/** What is common to elements, texts and the document. */
class FakeNode extends Target {
	constructor(ownerDocument) {
		super();
		this.ownerDocument = ownerDocument;
		this.childNodes = [];
	}

	get parentElement() {
		return this.parentNode?.isElement ? this.parentNode : null;
	}

	get firstChild() {
		return this.childNodes[0] ?? null;
	}

	get isConnected() {
		return this.ownerDocument.contains(this);
	}

	contains(node) {
		for (let at = node; at; at = at.parentNode) if (at === this) return true;
		return false;
	}

	remove() {
		const parent = this.parentNode;
		if (!parent) return;
		record(parent, 'childList');
		parent.childNodes.splice(parent.childNodes.indexOf(this), 1);
		this.parentNode = null;
	}
}

class FakeText extends FakeNode {
	constructor(ownerDocument, data) {
		super(ownerDocument);
		this.text = data;
	}

	get data() {
		return this.text;
	}

	set data(value) {
		record(this, 'characterData', this.text);
		this.text = value;
	}

	get textContent() {
		return this.text;
	}

	cloneNode() {
		return new FakeText(this.ownerDocument, this.text);
	}
}

/** The nodes that hold others. */
class FakeParent extends FakeNode {
	get children() {
		return this.childNodes.filter((node) => node.isElement);
	}

	get firstElementChild() {
		return this.children[0] ?? null;
	}

	get childElementCount() {
		return this.children.length;
	}

	get textContent() {
		return this.childNodes.map((node) => node.textContent).join('');
	}

	set textContent(value) {
		this.replaceChildren(...(String(value) === '' ? [] : [String(value)]));
	}

	insertBefore(node, before) {
		node.remove();
		const at = before === null ? this.childNodes.length : this.childNodes.indexOf(before);
		if (at < 0) throw new Error('NotFoundError: insertBefore');
		this.childNodes.splice(at, 0, node);
		node.parentNode = this;
		record(this, 'childList');
		return node;
	}

	append(...nodes) {
		for (const node of nodes)
			this.insertBefore(
				node instanceof FakeNode ? node : new FakeText(this.ownerDocument, String(node)),
				null
			);
	}

	replaceChild(node, old) {
		if (!(node instanceof FakeNode)) throw new TypeError('replaceChild: not a node');
		this.insertBefore(node, old);
		old.remove();
		return old;
	}

	replaceChildren(...nodes) {
		for (const child of [...this.childNodes]) child.remove();
		this.append(...nodes);
	}

	querySelectorAll(selector) {
		const tests = compile(selector);
		const found = [];
		const walk = (parent) => {
			for (const child of parent.children) {
				if (tests.some((test) => test(child))) found.push(child);
				walk(child);
			}
		};
		walk(this);
		return found;
	}

	querySelector(selector) {
		return this.querySelectorAll(selector)[0] ?? null;
	}
}

// ============================
// ============================
// ======= 4/ Selectors =======
// ============================
// ============================

const COMPOUND = /^(\*|[a-z]+)?((?:\.[\w-]+|\[[\w-]+(?:="(?:[^"\\]|\\.)*")?\]|:focus-visible)*)$/;
const SIMPLE = /\.([\w-]+)|\[([\w-]+)(?:="((?:[^"\\]|\\.)*)")?\]|(:focus-visible)/g;

/** One compound selector as a test of an element. */
function compound(text) {
	const match = COMPOUND.exec(text);
	if (!match || text === '') throw new SyntaxError(`selector « ${text} »`);
	const [, tag, rest] = match;
	const tests = [...rest.matchAll(SIMPLE)].map(([, className, name, value, focus]) => {
		if (className) return (element) => element.classList.contains(className);
		if (focus)
			return (element) =>
				element.ownerDocument.activeElement === element && element.ownerDocument.focusVisible;
		const wanted = value?.replace(/\\(.)/g, '$1');
		return (element) =>
			wanted === undefined ? element.hasAttribute(name) : element.getAttribute(name) === wanted;
	});
	return (element) =>
		(!tag || tag === '*' || element.localName === tag) && tests.every((test) => test(element));
}

const compiled = new Map();

/** A selector list, with descendants and children, as tests of an element. */
function compile(selector) {
	if (!compiled.has(selector)) compiled.set(selector, compileList(selector));
	return compiled.get(selector);
}

function compileList(selector) {
	return selector.split(',').map((one) => {
		const steps = one.trim().split(/\s+/);
		const last = compound(steps.pop());
		return (element) => {
			if (!last(element)) return false;
			let at = element;
			for (let i = steps.length - 1; i >= 0; i--) {
				const child = steps[i] === '>';
				const test = compound(steps[child ? --i : i]);
				do at = at.parentElement;
				while (at && !child && !test(at));
				if (!at || !test(at)) return false;
			}
			return true;
		};
	});
}

// ===========================
// ===========================
// ======= 5/ Elements =======
// ===========================
// ===========================

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"' };
const decode = (text) => text.replace(/&(\w+);/g, (_, name) => ENTITIES[name]);
const encode = (text) =>
	text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

/** Parses well-formed markup into a parent. */
function parseInto(parent, markup) {
	const token = /<\/([\w-]+)>|<([\w-]+)((?:\s+[\w:-]+(?:="[^"]*")?)*)\s*(\/?)>|([^<]+)/gy;
	let at = parent;
	let end = 0;
	for (const [all, close, open, attributes, empty, text] of markup.matchAll(token)) {
		end += all.length;
		if (text !== undefined) at.append(decode(text));
		else if (close !== undefined) {
			if (at.localName !== close) throw new SyntaxError(`</${close}> closes <${at.localName}>`);
			at = at.parentNode;
		} else {
			const namespace = open === 'svg' || at.namespaceURI === SVG_NS ? SVG_NS : HTML_NS;
			const element = at.ownerDocument.createElementNS(namespace, open);
			for (const [, name, value] of attributes.matchAll(/([\w:-]+)(?:="([^"]*)")?/g))
				element.setAttribute(name, decode(value ?? ''));
			at.append(element);
			if (!empty) at = element;
		}
	}
	if (end !== markup.length || at !== parent) throw new SyntaxError('markup is not well formed');
}

/** The markup of a node. */
function markupOf(node) {
	if (node instanceof FakeText) return encode(node.data);
	const attributes = [...node.attributes].map(
		([name, value]) => ` ${name}="${encode(value).replaceAll('"', '&quot;')}"`
	);
	return `<${node.localName}${attributes.join('')}>${node.innerHTML}</${node.localName}>`;
}

/** A property that shows an attribute. */
function reflect(prototype, property, attribute = property) {
	Object.defineProperty(prototype, property, {
		get() {
			return this.getAttribute(attribute) ?? '';
		},
		set(value) {
			this.setAttribute(attribute, String(value));
		}
	});
}

export {
	HTML_NS,
	checkName,
	FakeEvent,
	Target,
	observers,
	record,
	FakeMutationObserver,
	FakeText,
	FakeParent,
	compile,
	parseInto,
	markupOf,
	reflect,
	SVG_NS
};
