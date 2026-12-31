// tools/test/ui-pages/support/mutation-user-workflows-document.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Editor Document
 * DESCRIPTION:
 * A small document parsed from the page markup, keeping the browser rules the
 * workflow editor leans on, with event dispatch and a text outline.
 * ==============================================================================
 */

'use strict';

const VOID_TAGS = new Set(['meta', 'link', 'input', 'img', 'br']);
const FOCUSABLE_TAGS = new Set(['button', 'input', 'select', 'textarea']);
/** What the type property answers when the attribute is missing. */
const DEFAULT_TYPES = { button: 'submit', input: 'text' };
/** Attributes that a property of the same name mirrors as a string. */
const STRING_PROPERTIES = ['id', 'src', 'alt', 'min', 'max', 'step', 'rows'];
const FLAG_PROPERTIES = ['hidden', 'disabled'];

/** @param {*} value @returns {*} A copy whose objects belong to this realm. */
const plain = (value) => (value === undefined ? undefined : JSON.parse(JSON.stringify(value)));

// ==========================================
// ==========================================
// ======= 1/ Document ======================
// ==========================================
// ==========================================

/**
 * Compiles a selector: compound ones (tag, #id, .class and [attribute] parts),
 * separated by commas.
 * @param {string} selector
 * @returns {function(Element): boolean}
 */
function compileSelector(selector) {
	const matchers = selector.split(',').map((part) => compileCompound(part.trim()));
	return (element) => matchers.some((matches) => matches(element));
}

/**
 * Compiles one compound selector.
 * @param {string} selector
 * @returns {function(Element): boolean}
 */
function compileCompound(selector) {
	if (!/^(?:[a-z][\w-]*)?(?:#[\w-]+|\.[\w-]+|\[[\w-]+\])*$/.test(selector) || selector === '')
		throw new Error(`SyntaxError: '${selector}' is not a selector this document knows`);
	const tag = /^[a-z][\w-]*/.exec(selector)?.[0];
	const parts = [...selector.matchAll(/([#.])([\w-]+)|\[([\w-]+)\]/g)];
	return (element) =>
		(!tag || element.tag === tag) &&
		parts.every(([, sign, name, attribute]) => {
			if (attribute) return element.attributes.has(attribute);
			return sign === '#' ? element.id === name : element.classList.contains(name);
		});
}

/** One element of the small document. */
class Element {
	/**
	 * @param {string} tag
	 * @param {object} document The owner document.
	 */
	constructor(tag, document) {
		this.tag = tag;
		this.ownerDocument = document;
		this.attributes = new Map();
		this.childNodes = [];
		this.parentNode = null;
		this.listeners = {};
		this.typed = '';
		this.selectedIndex = -1;
	}

	get tagName() {
		return this.tag.toUpperCase();
	}

	get children() {
		return this.childNodes.filter((node) => node instanceof Element);
	}

	get firstElementChild() {
		return this.children[0] || null;
	}

	/** Every descendant element, in document order. */
	get descendants() {
		return this.children.flatMap((child) => [child, ...child.descendants]);
	}

	get isConnected() {
		let at = this;
		while (at.parentNode) at = at.parentNode;
		return at === this.ownerDocument.root;
	}

	get parentElement() {
		return this.parentNode instanceof Element ? this.parentNode : null;
	}

	contains(node) {
		return node === this || this.descendants.includes(node);
	}

	remove() {
		if (!this.parentNode) return;
		this.parentNode.childNodes = this.parentNode.childNodes.filter((other) => other !== this);
		this.parentNode = null;
	}

	getAttribute(name) {
		return this.attributes.has(name) ? this.attributes.get(name) : null;
	}

	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}

	get className() {
		return this.getAttribute('class') || '';
	}

	set className(value) {
		this.setAttribute('class', value);
	}

	get htmlFor() {
		return this.getAttribute('for') || '';
	}

	set htmlFor(value) {
		this.setAttribute('for', value);
	}

	get type() {
		return this.getAttribute('type') || DEFAULT_TYPES[this.tag] || '';
	}

	set type(value) {
		this.setAttribute('type', value);
	}

	get classList() {
		const read = () => this.className.split(/\s+/).filter(Boolean);
		const write = (names) => (this.className = names.join(' '));
		return {
			contains: (name) => read().includes(name),
			add: (name) => write([...new Set([...read(), name])]),
			remove: (name) => write(read().filter((other) => other !== name)),
			toggle: (name, on) =>
				write(on ? [...new Set([...read(), name])] : read().filter((other) => other !== name))
		};
	}

	/** The data-* attributes, by their one-word names. */
	get dataset() {
		return new Proxy(this, {
			get: (element, key) => element.attributes.get('data-' + key),
			set(element, key, value) {
				element.setAttribute('data-' + key, value);
				return true;
			}
		});
	}

	get textContent() {
		return this.childNodes
			.map((node) => (node instanceof Element ? node.textContent : node))
			.join('');
	}

	set textContent(value) {
		this.replaceChildren(...(value === undefined || value === null ? [] : [String(value)]));
	}

	get value() {
		if (this.tag === 'option') return this.getAttribute('value') ?? this.textContent;
		if (this.tag === 'select') return this.children[this.selectedIndex]?.value ?? '';
		return this.typed;
	}

	set value(value) {
		if (this.tag === 'option') this.setAttribute('value', value);
		else if (this.tag === 'select')
			this.selectedIndex = this.children.findIndex((option) => option.value === String(value));
		else this.typed = String(value);
	}

	append(...nodes) {
		for (const node of nodes) {
			if (node instanceof Element) {
				if (node.parentNode)
					node.parentNode.childNodes = node.parentNode.childNodes.filter((other) => other !== node);
				node.parentNode = this;
			}
			this.childNodes.push(node instanceof Element ? node : String(node));
		}
		if (this.tag === 'select' && this.selectedIndex < 0 && this.children.length > 0)
			this.selectedIndex = 0;
	}

	/** Puts nodes just before this element, in its own parent. */
	before(...nodes) {
		const { parentNode } = this;
		for (const node of nodes) parentNode.append(node);
		const kept = parentNode.childNodes.filter((node) => !nodes.includes(node));
		kept.splice(kept.indexOf(this), 0, ...nodes);
		parentNode.childNodes = kept;
	}

	get previousElementSibling() {
		const siblings = this.parentNode?.children ?? [];
		return siblings[siblings.indexOf(this) - 1] ?? null;
	}

	appendChild(node) {
		if (!(node instanceof Element)) throw new TypeError('appendChild needs an element');
		this.append(node);
		return node;
	}

	replaceChildren(...nodes) {
		for (const child of this.children) child.parentNode = null;
		this.childNodes = [];
		this.append(...nodes);
	}

	cloneNode(deep = false) {
		const copy = new Element(this.tag, this.ownerDocument);
		for (const [name, value] of this.attributes) copy.attributes.set(name, value);
		if (deep)
			copy.append(
				...this.childNodes.map((node) => (node instanceof Element ? node.cloneNode(true) : node))
			);
		return copy;
	}

	querySelectorAll(selector) {
		return this.descendants.filter(compileSelector(selector));
	}

	querySelector(selector) {
		return this.querySelectorAll(selector)[0] || null;
	}

	addEventListener(type, listener) {
		(this.listeners[type] = this.listeners[type] || []).push(listener);
	}

	focus() {
		// A tabindex, -1 included, lets a script give the focus to any element.
		const canFocus = FOCUSABLE_TAGS.has(this.tag) || this.getAttribute('tabindex') !== null;
		if (!canFocus || this.disabled || !this.isConnected) return;
		for (let at = this; at; at = at.parentNode) if (at.hidden) return;
		this.ownerDocument.focused = this;
	}

	scrollIntoView(options) {
		this.ownerDocument.scrolled.push([this.id, plain(options)]);
	}
}

for (const name of STRING_PROPERTIES) {
	Object.defineProperty(Element.prototype, name, {
		get() {
			return this.getAttribute(name) || '';
		},
		set(value) {
			this.setAttribute(name, value);
		}
	});
}
for (const name of FLAG_PROPERTIES) {
	Object.defineProperty(Element.prototype, name, {
		get() {
			return this.attributes.has(name);
		},
		set(on) {
			if (on) this.setAttribute(name, '');
			else this.attributes.delete(name);
		}
	});
}

/** The document over one parsed page. */
class Document {
	/** @param {string} html The page's markup. */
	constructor(html) {
		this.root = new Element('#document', this);
		this.listeners = {};
		this.focused = null;
		this.scrolled = [];
		this.parse(html);
	}

	/** Reads well-formed markup; a template keeps its nodes in its own content. */
	parse(html) {
		const stack = [this.root];
		for (const [, close, tag, attributes, text] of html.matchAll(
			/<!--[^]*?-->|<!doctype[^>]*>|<(\/?)([a-z][a-z0-9]*)([^>]*)>|([^<]+)/g
		)) {
			const parent = stack[stack.length - 1];
			if (text !== undefined) {
				if (text.trim() !== '') parent.append(text.trim());
			} else if (close) {
				if (stack.pop().tag !== (tag === 'template' ? '#fragment' : tag))
					throw new Error(`unbalanced </${tag}> in the page`);
			} else if (tag) {
				const element = this.createElement(tag);
				for (const [, name, value] of attributes.matchAll(/([\w-]+)(?:="([^"]*)")?/g))
					element.setAttribute(name, value ?? '');
				parent.append(element);
				if (tag === 'template') {
					element.content = new Element('#fragment', this);
					stack.push(element.content);
				} else if (!VOID_TAGS.has(tag)) stack.push(element);
			}
		}
		if (stack.length !== 1) throw new Error('unclosed element in the page');
	}

	createElement(tag) {
		if (!/^[a-z][a-z0-9]*$/.test(tag)) throw new Error(`InvalidCharacterError: '${tag}'`);
		return new Element(tag, this);
	}

	getElementById(id) {
		return this.root.descendants.find((element) => id !== '' && element.id === id) || null;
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

	get title() {
		return this.root.querySelector('title').textContent;
	}

	set title(value) {
		this.root.querySelector('title').textContent = value;
	}

	/** The id of the focused element, or its tag; null once it left the page. */
	get focusedId() {
		if (!this.focused || !this.focused.isConnected) return null;
		return this.focused.id || this.focused.className || this.focused.tag;
	}
}

/**
 * Dispatches a bubbling event, on a disabled or detached element too, as a
 * scripted dispatchEvent() does.
 * @param {Element|Document} target
 * @param {string} type
 * @param {object} [init] Further event fields.
 * @returns {object} The event, with what its listeners did to it.
 */
function dispatch(target, type, init = {}) {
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
	let last = null;
	for (let at = target; at && !event.stopped; at = at.parentNode) {
		for (const listener of at.listeners[type] || []) listener.call(at, event);
		last = at;
	}
	const document = target.ownerDocument;
	if (!event.stopped && document && last === document.root)
		for (const listener of document.listeners[type] || []) listener.call(document, event);
	return event;
}

/**
 * Writes one element and its descendants as indented lines:
 * tag, then its attributes in name order, its value, and its own text.
 * @param {Element} element
 * @param {string} [indent]
 * @returns {Array<string>}
 */
function outline(element, indent = '') {
	const attributes = [...element.attributes]
		.filter(([name]) => name !== 'class' && name !== 'id' && !name.startsWith('data-i18n'))
		.sort(([a], [b]) => (a < b ? -1 : 1))
		.map(([name, value]) =>
			value === '' && name !== 'value' && name !== 'type' ? name : `${name}=${value}`
		);
	if (element.tag === 'select') attributes.push(`selected=${element.selectedIndex}`);
	if (element.tag === 'input' || element.tag === 'textarea')
		attributes.push(`value=${element.value}`);
	const text = element.childNodes.filter((node) => !(node instanceof Element)).join('');
	const line =
		indent +
		element.tag +
		(element.id && '#' + element.id) +
		element.className.replace(/(^|\s+)(?=\S)/g, '.') +
		(attributes.length > 0 ? ` [${attributes.join('; ')}]` : '') +
		(text === '' ? '' : ` "${text}"`);
	return [line, ...element.children.flatMap((child) => outline(child, indent + '  '))];
}

module.exports = { Document, dispatch, outline, plain };
