// tools/test/support/listbox-page-dom.cjs

/**
 * ==============================================================================
 * MODULE: List Box Page DOM
 * DESCRIPTION:
 * The minimal elements the list box pages (emulation picker, hotstring
 * palette, clipboard history) run over outside a browser.
 * ==============================================================================
 */

'use strict';

/** What each selector the pages pass to closest() matches. */
const MATCHES = {
	'li[role="option"]': (node) => node.attributes.role === 'option',
	'[role="menuitem"]': (node) => node.attributes.role === 'menuitem',
	button: (node) => node.tag === 'button',
	'button.pill': (node) => node.tag === 'button' && /\bpill\b/.test(node.className)
};

/**
 * A minimal element: text, attributes, children, listeners, classes and focus.
 * @param {string} tag
 * @param {function(): Object} document - The document whose activeElement focus() moves.
 * @returns {Object} The element.
 */
function element(tag, document) {
	const classes = new Set();
	return {
		tag,
		id: '',
		className: '',
		dataset: {},
		attributes: {},
		children: [],
		listeners: {},
		disabled: false,
		hidden: false,
		dir: '',
		text: '',
		value: '',
		type: '',
		tabIndex: 0,
		selectionStart: 0,
		classList: {
			add: (name) => classes.add(name),
			remove: (name) => classes.delete(name),
			contains: (name) => classes.has(name)
		},
		set textContent(value) {
			this.text = String(value);
			this.children = [];
		},
		get textContent() {
			return this.text + this.children.map((child) => child.textContent).join('');
		},
		get firstChild() {
			return this.children[0] || null;
		},
		setAttribute(name, value) {
			this.attributes[name] = String(value);
		},
		getAttribute(name) {
			return name in this.attributes ? this.attributes[name] : null;
		},
		removeAttribute(name) {
			delete this.attributes[name];
		},
		appendChild(child) {
			child.parent = this;
			this.children.push(child);
		},
		addEventListener(name, callback) {
			(this.listeners[name] = this.listeners[name] || []).push(callback);
		},
		contains(node) {
			for (let at = node; at; at = at.parent) if (at === this) return true;
			return false;
		},
		scrollIntoView() {},
		focus() {
			document().activeElement = this;
		},
		closest(selector) {
			for (let at = this; at; at = at.parent) if (MATCHES[selector]?.(at)) return at;
			return null;
		}
	};
}

module.exports = { element };
