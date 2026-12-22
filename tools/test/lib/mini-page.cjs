// tools/test/lib/mini-page.cjs

/**
 * ==============================================================================
 * MODULE: Mini Page
 * DESCRIPTION:
 * A page small enough to read: the elements an index.html names by id, with the
 * few properties a list of rows writes and reads, for the tests that run one
 * script of a page without a browser. An element the page lacks is null, as in a
 * browser, so a script that asks for a renamed id fails.
 * ==============================================================================
 */

'use strict';

const OPENING_TAG = /<(\w+)[^>]*?\sid="([^"]+)"/g;

/** One element of the page `found` indexes by id. */
function element(found, tag) {
	const classes = new Set();
	return {
		tag,
		hidden: false,
		disabled: false,
		attributes: {},
		children: [],
		listeners: {},
		text: '',
		classList: {
			has: (name) => classes.has(name),
			toggle: (name, on) => (on ? classes.add(name) : classes.delete(name))
		},
		set id(value) {
			this.name = value;
			found[value] = this;
		},
		get id() {
			return this.name;
		},
		set textContent(value) {
			this.text = value;
			this.children = [];
		},
		get textContent() {
			return this.text + this.children.map((child) => child.textContent).join('');
		},
		setAttribute(name, value) {
			this.attributes[name] = value;
		},
		appendChild(child) {
			child.parent = this;
			this.children.push(child);
		},
		append(...children) {
			children.forEach((child) => this.appendChild(child));
		},
		addEventListener(name, callback) {
			this.listeners[name] = callback;
		},
		focus() {
			found.focused = this;
		},
		closest() {
			return this.attributes.role === 'option' ? this : this.parent && this.parent.closest();
		}
	};
}

/**
 * Builds the page of an index.html.
 * @param {string} html
 * @returns {{found: object, classes: Set, listeners: object, sandbox: object}} The
 *   elements by id (`found.focused` has the focus), the classes of the body, the
 *   listeners of the document and the window, and the globals of a vm context.
 */
function miniPage(html) {
	const found = {};
	for (const [, tag, id] of html.matchAll(OPENING_TAG)) element(found, tag).id = id;
	const classes = new Set();
	const listeners = {};
	const add = (name, callback) => (listeners[name] = callback);
	const sandbox = {
		document: {
			body: { classList: classes },
			getElementById: (id) => found[id] || null,
			createElement: (tag) => element(found, tag),
			addEventListener: add
		},
		addEventListener: add
	};
	sandbox.window = sandbox;
	return { found, classes, listeners, sandbox };
}

module.exports = { miniPage };
