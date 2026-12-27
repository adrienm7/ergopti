// tools/test/support/mutation-import-wizard-dom.cjs

/**
 * ==============================================================================
 * MODULE: Import Wizard DOM
 * DESCRIPTION:
 * The small document the import dialog of the hotstring editor is built in
 * outside a browser: a real element tree with attributes, listeners that
 * bubble, focus that falls back to the body when its element is removed, and
 * the few selectors the dialog asks for.
 * ==============================================================================
 */

'use strict';

/** Every element below a node, in document order. */
function descendants(node) {
	const found = [];
	for (const child of node.childNodes)
		if (typeof child !== 'string') found.push(child, ...descendants(child));
	return found;
}

/** Whether an element answers a selector: `tag`, `#id`, `.class`, `[name]`, combined. */
function matches(element, selector) {
	const parts = selector.match(/^([a-z0-9]*)((?:[#.][\w-]+|\[[\w-]+\])*)$/i);
	if (!parts) throw new Error(`unsupported selector ${selector}`);
	const [, tag, rest] = parts;
	if (tag && element.tagName !== tag.toUpperCase()) return false;
	return (rest.match(/[#.][\w-]+|\[[\w-]+\]/g) || []).every((part) => {
		if (part[0] === '#') return element.id === part.slice(1);
		if (part[0] === '.') return element.classList.contains(part.slice(1));
		return element.hasAttribute(part.slice(1, -1));
	});
}

const REFLECTED_BOOLEANS = ['hidden', 'disabled', 'open', 'multiple'];

class Element {
	constructor(doc, tag) {
		this.ownerDocument = doc;
		this.tagName = tag.toUpperCase();
		this.attributes = new Map();
		this.childNodes = [];
		this.parentNode = null;
		this.listeners = {};
		this.style = {};
		this.files = [];
		for (const name of REFLECTED_BOOLEANS)
			Object.defineProperty(this, name, {
				get: () => this.attributes.has(name),
				set: (on) => (on ? this.attributes.set(name, '') : this.attributes.delete(name))
			});
	}

	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}

	getAttribute(name) {
		return this.attributes.has(name) ? this.attributes.get(name) : null;
	}

	hasAttribute(name) {
		return this.attributes.has(name);
	}

	get id() {
		return this.getAttribute('id') || '';
	}

	get className() {
		return this.getAttribute('class') || '';
	}

	set className(value) {
		this.setAttribute('class', value);
	}

	get classList() {
		const names = () => this.className.split(' ').filter(Boolean);
		const write = (list) => (this.className = list.join(' '));
		return {
			contains: (name) => names().includes(name),
			add: (name) => write([...new Set([...names(), name])]),
			remove: (name) => write(names().filter((known) => known !== name))
		};
	}

	get textContent() {
		return this.childNodes
			.map((child) => (typeof child === 'string' ? child : child.textContent))
			.join('');
	}

	set textContent(value) {
		this.replaceChildren(String(value));
	}

	get value() {
		if (this.tagName === 'SELECT') {
			const options = this.querySelectorAll('option');
			const chosen = options.find((option) => option.hasAttribute('selected')) || options[0];
			return this.typed ?? (chosen ? chosen.getAttribute('value') : '');
		}
		return this.typed ?? this.getAttribute('value') ?? '';
	}

	set value(value) {
		this.typed = String(value);
	}

	append(...children) {
		for (const child of children) {
			if (typeof child !== 'string') {
				child.remove();
				child.parentNode = this;
			}
			this.childNodes.push(child);
		}
	}

	replaceChildren(...children) {
		for (const child of this.childNodes) if (typeof child !== 'string') child.parentNode = null;
		this.childNodes = [];
		this.append(...children);
	}

	remove() {
		if (!this.parentNode) return;
		this.parentNode.childNodes = this.parentNode.childNodes.filter((node) => node !== this);
		this.parentNode = null;
	}

	contains(other) {
		for (let node = other; node; node = node.parentNode) if (node === this) return true;
		return false;
	}

	querySelectorAll(selector) {
		return descendants(this).filter((element) => matches(element, selector));
	}

	querySelector(selector) {
		return this.querySelectorAll(selector)[0] || null;
	}

	addEventListener(type, handler) {
		(this.listeners[type] = this.listeners[type] || []).push(handler);
	}

	/**
	 * Sends an event here and up the tree.
	 * @returns {Promise<Object>} The event, once every handler has settled.
	 */
	async dispatch(type, properties) {
		const event = {
			type,
			target: this,
			defaultPrevented: false,
			preventDefault() {
				this.defaultPrevented = true;
			},
			...properties
		};
		const running = [];
		for (let node = this; node; node = node.parentNode) {
			event.currentTarget = node;
			for (const handler of node.listeners[type] || []) running.push(handler(event));
		}
		await Promise.all(running);
		return event;
	}

	focus() {
		if (this.ownerDocument.body.contains(this) && !this.disabled && !this.hidden)
			this.ownerDocument.focused = this;
	}

	select() {
		this.ownerDocument.selected = this;
	}

	/** A click opens a file dialog on a file input, and runs the listeners elsewhere. */
	click() {
		if (this.getAttribute('type') === 'file') {
			this.ownerDocument.fileDialogs.push(this.id);
			return Promise.resolve(null);
		}
		if (this.disabled) return Promise.resolve(null);
		this.focus();
		return this.dispatch('click');
	}
}

/**
 * Builds an empty document.
 * @returns {Object} The document; `copied`, `fileDialogs` and `execCommandWorks` are for tests.
 */
function makeDocument() {
	const doc = {
		focused: null,
		selected: null,
		fileDialogs: [],
		copied: [],
		execCommandWorks: true,
		createElement: (tag) => new Element(doc, tag),
		getElementById: (id) => descendants(doc.body).find((element) => element.id === id) || null,
		execCommand(command) {
			if (command !== 'copy') return false;
			if (!doc.execCommandWorks) return false;
			doc.copied.push(doc.selected.value);
			return true;
		},
		get activeElement() {
			return doc.focused && doc.body.contains(doc.focused) ? doc.focused : doc.body;
		}
	};
	doc.body = new Element(doc, 'body');
	return doc;
}

/**
 * What an element shows, as one line per element: tag, attributes and its own text.
 * @param {Element} element - The root.
 * @param {number} [depth] - Its indentation.
 * @returns {string[]} The lines.
 */
function outline(element, depth = 0) {
	const attributes = [...element.attributes]
		.map(([name, value]) => (value === '' ? ` ${name}` : ` ${name}="${value}"`))
		.join('');
	const text = element.childNodes.filter((child) => typeof child === 'string').join('');
	const line = `${'  '.repeat(depth)}${element.tagName.toLowerCase()}${attributes}`;
	const own = text ? `${line} | ${text}` : line;
	const children = element.childNodes.filter((child) => typeof child !== 'string');
	return [own, ...children.flatMap((child) => outline(child, depth + 1))];
}

module.exports = { makeDocument, outline };
