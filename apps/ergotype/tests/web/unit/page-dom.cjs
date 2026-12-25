// apps/ergotype/tests/web/unit/page-dom.cjs

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page DOM
 * DESCRIPTION:
 * The minimal document the unit tests open the typing trainer in, and the clock
 * they move. It keeps the browser's rules the page relies on: a disabled field
 * takes no focus and loses the one it has, a select refuses a value it does not
 * list, setting textContent replaces the children, an empty class or tag name
 * or an unknown selector throws.
 * ==============================================================================
 */

'use strict';

// ============================
// ======= 1/ DOM =============
// ============================

const VOID_TAGS = new Set(['input']);
const TAG = /<(\/?)([a-z0-9]+)((?:\s+[\w-]+(?:="[^"]*")?)*)\s*\/?>|([^<]+)/g;
const ATTRIBUTE = /([\w-]+)(?:="([^"]*)")?/g;
const FLAGS = ['hidden', 'disabled', 'checked'];

/** A dataset property's attribute name. */
const dataName = (property) =>
	`data-${String(property).replace(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`)}`;

/** A text node. */
class FakeText {
	constructor(text) {
		this.textContent = text;
		this.parentNode = null;
	}
}

/** Whether a node answers one simple selector: #id, .class, tag or [attribute]. */
function answers(node, selector) {
	const match = /^(?:#([\w-]+)|\.([\w-]+)|([a-z0-9]+)|\[([\w-]+)\])$/.exec(selector);
	if (!match) throw new SyntaxError(`« ${selector} » is not a selector of this DOM`);
	const [, id, name, tag, attribute] = match;
	if (id) return node.id === id;
	if (name) return node.classList.contains(name);
	if (tag) return node.tagName === tag.toUpperCase();
	return node.getAttribute(attribute) !== null;
}

/** An element, with what the page reads and writes. */
class FakeElement {
	constructor(tag, document) {
		this.tagName = tag.toUpperCase();
		this.ownerDocument = document;
		this.childNodes = [];
		this.parentNode = null;
		this.attributes = new Map();
		this.listeners = new Map();
		this.animations = [];
		this.focusCalls = 0;
		this.offsetWidth = 0;
		this.hidden = false;
		this.checked = false;
		this.isDisabled = false;
		this.typedValue = '';
		this.picked = undefined;
		const names = new Set();
		const checked = (name) => {
			if (name === '') throw new SyntaxError('an empty class name');
			return name;
		};
		this.classList = {
			names,
			contains: (name) => names.has(name),
			add: (name) => names.add(checked(name)),
			remove: (name) => names.delete(checked(name)),
			toggle: (name, on) => (on ? names.add(checked(name)) : names.delete(checked(name)))
		};
		this.dataset = new Proxy(
			{},
			{
				get: (_, property) => this.getAttribute(dataName(property)) ?? undefined,
				set: (_, property, value) => (this.setAttribute(dataName(property), value), true),
				deleteProperty: (_, property) => (this.removeAttribute(dataName(property)), true)
			}
		);
	}

	get id() {
		return this.getAttribute('id') ?? '';
	}

	set id(value) {
		this.setAttribute('id', value);
	}

	get className() {
		return [...this.classList.names].join(' ');
	}

	set className(value) {
		this.classList.names.clear();
		for (const name of String(value).split(/\s+/).filter(Boolean)) this.classList.names.add(name);
	}

	get children() {
		return this.childNodes.filter((node) => node instanceof FakeElement);
	}

	get lastChild() {
		return this.childNodes[this.childNodes.length - 1] ?? null;
	}

	get textContent() {
		return this.childNodes.map((node) => node.textContent).join('');
	}

	set textContent(value) {
		const text = value === null ? '' : String(value);
		this.replaceChildren(...(text === '' ? [] : [new FakeText(text)]));
	}

	get isConnected() {
		for (let node = this; node; node = node.parentNode)
			if (node === this.ownerDocument.documentElement) return true;
		return false;
	}

	get disabled() {
		return this.isDisabled;
	}

	// The browser takes the focus from a control that is disabled.
	set disabled(value) {
		this.isDisabled = Boolean(value);
		if (this.isDisabled && this.ownerDocument.activeElement === this)
			this.ownerDocument.activeElement = this.ownerDocument.body;
	}

	get options() {
		return this.children.flatMap((child) =>
			child.tagName === 'OPTGROUP' ? child.children : [child]
		);
	}

	// A select shows its first option until one is picked, and nothing for a
	// value it does not list.
	get value() {
		if (this.tagName !== 'SELECT') return this.typedValue;
		const shown = this.picked === undefined ? this.options[0] : this.picked;
		return shown ? shown.value : '';
	}

	set value(value) {
		if (this.tagName !== 'SELECT') this.typedValue = String(value);
		else this.picked = this.options.find((node) => node.value === String(value)) ?? null;
	}

	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}

	getAttribute(name) {
		return this.attributes.get(name) ?? null;
	}

	removeAttribute(name) {
		this.attributes.delete(name);
	}

	append(...nodes) {
		for (const node of nodes) {
			node.parentNode = this;
			this.childNodes.push(node);
		}
	}

	replaceChildren(...nodes) {
		for (const node of this.childNodes) node.parentNode = null;
		this.childNodes = [];
		this.picked = undefined;
		this.append(...nodes);
	}

	remove() {
		this.parentNode.childNodes = this.parentNode.childNodes.filter((node) => node !== this);
		this.parentNode = null;
	}

	set innerHTML(markup) {
		this.replaceChildren();
		let parent = this;
		for (const [, closes, tag, attributes, text] of markup.matchAll(TAG)) {
			if (text !== undefined) parent.append(new FakeText(text));
			else if (closes) {
				if (parent.tagName !== tag.toUpperCase()) throw new Error(`unexpected </${tag}>`);
				parent = parent.parentNode;
			} else {
				const node = new FakeElement(tag, this.ownerDocument);
				for (const [, name, value] of attributes.matchAll(ATTRIBUTE)) {
					if (name === 'class') node.className = value;
					else if (FLAGS.includes(name)) node[name] = true;
					else node.setAttribute(name, value ?? '');
				}
				parent.append(node);
				if (!VOID_TAGS.has(tag)) parent = node;
			}
		}
		if (parent !== this) throw new Error(`<${parent.tagName}> is not closed`);
	}

	querySelectorAll(selector) {
		return this.children.flatMap((child) => [
			...(answers(child, selector) ? [child] : []),
			...child.querySelectorAll(selector)
		]);
	}

	querySelector(selector) {
		return this.querySelectorAll(selector)[0] ?? null;
	}

	closest(selector) {
		for (let node = this; node; node = node.parentNode) if (answers(node, selector)) return node;
		return null;
	}

	addEventListener(type, listener) {
		if (!this.listeners.has(type)) this.listeners.set(type, []);
		this.listeners.get(type).push(listener);
	}

	/**
	 * Sends an event to the element's listeners.
	 * @returns {{defaultPrevented: boolean, results: any[]}} The event, and what
	 *   each listener returned (an async listener's promise).
	 */
	dispatch(type, init) {
		const event = {
			type,
			target: this,
			defaultPrevented: false,
			preventDefault() {
				this.defaultPrevented = true;
			},
			...init
		};
		event.results = (this.listeners.get(type) ?? []).map((listener) => listener(event));
		return event;
	}

	focus() {
		this.focusCalls += 1;
		const document = this.ownerDocument;
		const before = document.activeElement;
		if (this.isDisabled || before === this) return;
		document.activeElement = this;
		if (before instanceof FakeElement) before.dispatch('blur');
		this.dispatch('focus');
	}

	animate(frames, timing) {
		this.animations.push({ frames, timing });
	}
}

/** A document with its html, head and body. */
function fakeDocument() {
	const document = {
		readyState: 'complete',
		title: '',
		currentScript: null,
		listeners: new Map(),
		createElement(tag) {
			if (!/^[a-z][a-z0-9]*$/.test(tag)) throw new Error(`« ${tag} » is not a tag name`);
			return new FakeElement(tag, document);
		},
		createTextNode: (text) => new FakeText(text),
		getElementById: (id) => document.documentElement.querySelector(`#${id}`),
		addEventListener: FakeElement.prototype.addEventListener,
		dispatch: FakeElement.prototype.dispatch
	};
	document.documentElement = new FakeElement('html', document);
	document.documentElement.lang = 'en';
	document.head = new FakeElement('head', document);
	document.body = new FakeElement('body', document);
	document.documentElement.append(document.head, document.body);
	document.activeElement = document.body;
	return document;
}
// ============================
// ======= 2/ Time ============
// ============================

/** The timers and animation frames of a page, moved by the test. */
function fakeClock() {
	const timers = new Map();
	let frames = [];
	let next = 0;
	const clock = {
		now: 1000,
		timers,
		pendingFrames: () => frames.length,
		intervals: () => [...timers.values()].filter((timer) => timer.every !== null).length,
		add(run, delay, repeats) {
			const wait = Number(delay) || 0;
			timers.set(++next, { run, at: clock.now + wait, every: repeats ? wait : null });
			return next;
		},
		clear: (id) => timers.delete(id),
		request: (run) => frames.push(run),
		/** Moves the time on, running each timer when it is due. */
		advance(ms) {
			const end = clock.now + ms;
			for (;;) {
				const due = [...timers].filter(([, timer]) => timer.at <= end);
				if (!due.length) break;
				const [id, timer] = due.reduce((a, b) => (b[1].at < a[1].at ? b : a));
				clock.now = Math.max(clock.now, timer.at);
				if (timer.every === null) timers.delete(id);
				else timer.at += timer.every;
				timer.run();
			}
			clock.now = end;
		},
		/** Runs the animation frames asked for so far. */
		frame() {
			const ready = frames;
			frames = [];
			for (const run of ready) run(clock.now);
		}
	};
	return clock;
}

/** An attribute observer that reports what its options ask, when told to. */
function observerClass(observers) {
	return class {
		constructor(callback) {
			this.callback = callback;
		}

		observe(target, options) {
			if (options.attributeFilter && options.attributes === false)
				throw new TypeError('an attribute filter needs attributes');
			observers.push({ target, options, callback: this.callback });
		}
	};
}

module.exports = { fakeClock, fakeDocument, observerClass };
