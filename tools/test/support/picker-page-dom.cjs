// tools/test/support/picker-page-dom.cjs

/**
 * ==============================================================================
 * MODULE: Picker Page Fake DOM
 * DESCRIPTION:
 * The smallest document a shared picker page (the emulation picker, the
 * hotstring search) runs in under Node: the elements its markup gives an id,
 * a bridge that records the messages and the scripts every page loads first.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const UI = path.join(require('../../lib/repo-paths.cjs').abs('ergoptia.shared'), 'ui');

/** What closest() matches, for the selectors the picker pages ask. */
const MATCHES = {
	'li[role="option"]': (node) => node.attributes.role === 'option',
	'[role="menuitem"]': (node) => node.attributes.role === 'menuitem',
	'button.pill': (node) => node.tag === 'button' && /\bpill\b/.test(node.className)
};

/** A minimal element: text, attributes, children, listeners, classes and focus. */
function element(tag, onFocus) {
	const classes = new Set();
	const node = {
		tag,
		id: '',
		className: '',
		dataset: {},
		attributes: {},
		children: [],
		listeners: {},
		hidden: false,
		disabled: false,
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
		focus() {
			onFocus(this);
		},
		closest(selector) {
			for (let at = this; at; at = at.parent) if (MATCHES[selector](at)) return at;
			return null;
		}
	};
	return node;
}

/** The elements a page's markup gives an id. */
function markedElements(html, create) {
	const elements = {};
	for (const match of html.matchAll(/<(\w+)[^>]*\bid="([^"]+)"[^>]*>/g)) {
		const node = create(match[1]);
		node.id = match[2];
		node.hidden = /\shidden[\s>]/.test(match[0]);
		node.disabled = /\bdisabled\b/.test(match[0]);
		elements[match[2]] = node;
	}
	return elements;
}

/**
 * Builds the sandbox of one page, the scripts every page shares already run.
 * @param {{html: string, strings: object, bridge: string}} page Its markup, the
 *   catalogue and the name of the bridge it posts to.
 * @returns {{elements: object, main: object, documentListeners: object, messages: any[], sandbox: object}}
 */
function pickerPage({ html, strings, bridge }) {
	const documentListeners = {};
	const messages = [];
	const sandbox = {};
	const create = (tag) =>
		element(tag, (node) => {
			sandbox.document.activeElement = node;
		});
	const elements = markedElements(html, create);
	const main = create('main');
	Object.assign(sandbox, {
		window: sandbox,
		document: {
			body: create('body'),
			getElementById: (id) => elements[id],
			createElement: create,
			querySelector: (selector) => (selector === 'main' ? main : null),
			readyState: 'complete',
			querySelectorAll: () => [],
			documentElement: {},
			addEventListener(name, callback) {
				(documentListeners[name] = documentListeners[name] || []).push(callback);
			}
		},
		console,
		TextDecoder,
		atob: (value) => Buffer.from(value, 'base64').toString('binary'),
		_i18n_strings: strings,
		__i18n_base: 'https://preview/data/locales/',
		_i18n_locale: 'en',
		fetch: () => Promise.resolve({ ok: true, json: () => Promise.resolve(strings) }),
		webkit: {
			messageHandlers: { [bridge]: { postMessage: (message) => messages.push(message) } }
		}
	});
	vm.createContext(sandbox);
	for (const file of ['host_bridge.js', 'page_locale.js', 'i18n.js'])
		vm.runInContext(fs.readFileSync(path.join(UI, file), 'utf8'), sandbox);
	return { elements, main, documentListeners, messages, sandbox };
}

module.exports = { pickerPage };
