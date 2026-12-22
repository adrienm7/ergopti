// tools/test/lib/onboarding-page.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Page Harness
 * DESCRIPTION:
 * Runs the shared first-run wizard page (_shared/ui/onboarding/) against a
 * minimal DOM holding every id its index.html declares, for the tests that
 * drive it through the protocol the three hosts speak.
 *
 * FEATURES & RATIONALE:
 * 1. The scripts are the page's own, in the order index.html loads them, so a
 *    script the page forgets to load is missing here too.
 * 2. The bridge records what the page posts (page.messages); the caller plays
 *    the host through page.window.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

const PAGE = shared('ui', 'onboarding');
const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');

/** The page's scripts, in its order. */
const SCRIPTS = [...html.matchAll(/<script src="([^"?]+)/g)].map((match) => ({
	name: match[1],
	text: fs.readFileSync(path.join(PAGE, match[1]), 'utf8')
}));

/**
 * Builds a fresh page with every id declared in index.html.
 * @returns {object} Page handle.
 */
function loadPage() {
	const elements = new Map();
	const messages = [];

	function makeElement(tag, id) {
		const classes = new Set();
		const listeners = {};
		const el = {
			tagName: tag.toUpperCase(),
			id,
			// As in a real DOM: an element's text is its children's, and setting it
			// replaces them.
			ownText: '',
			get textContent() {
				return this.children.length > 0
					? this.children.map((child) => child.textContent).join('')
					: this.ownText;
			},
			set textContent(value) {
				this.children = [];
				this.ownText = String(value);
			},
			value: '',
			placeholder: '',
			hidden: false,
			disabled: false,
			checked: false,
			indeterminate: false,
			type: '',
			name: '',
			src: '',
			alt: '',
			maxLength: -1,
			scrollTop: 0,
			style: {},
			dataset: {},
			children: [],
			get className() {
				return [...classes].join(' ');
			},
			set className(value) {
				classes.clear();
				String(value)
					.split(/\s+/)
					.filter(Boolean)
					.forEach((name) => classes.add(name));
			},
			classList: {
				add: (...names) => names.forEach((n) => classes.add(n)),
				remove: (...names) => names.forEach((n) => classes.delete(n)),
				toggle: (n, force) => {
					const on = force === undefined ? !classes.has(n) : !!force;
					if (on) classes.add(n);
					else classes.delete(n);
					return on;
				},
				contains: (n) => classes.has(n)
			},
			addEventListener(type, fn) {
				(listeners[type] = listeners[type] || []).push(fn);
			},
			dispatch(type) {
				(listeners[type] || []).slice().forEach((fn) => fn({ target: el }));
			},
			click() {
				el.dispatch('click');
			},
			appendChild(child) {
				el.children.push(child);
				return child;
			},
			set innerHTML(_) {
				el.children = [];
			},
			get innerHTML() {
				return '';
			},
			querySelectorAll(selector) {
				const wanted = selector.split('.').filter(Boolean);
				const out = [];
				(function walk(node) {
					node.children.forEach((child) => {
						if (wanted.every((n) => child.classList.contains(n))) out.push(child);
						walk(child);
					});
				})(el);
				return out;
			},
			querySelector(selector) {
				return el.querySelectorAll(selector)[0] || null;
			},
			scrollIntoView() {},
			focus() {},
			attributes: {},
			setAttribute(name, value) {
				el.attributes[name] = String(value);
			},
			getAttribute(name) {
				return Object.prototype.hasOwnProperty.call(el.attributes, name)
					? el.attributes[name]
					: null;
			},
			removeAttribute(name) {
				delete el.attributes[name];
			}
		};
		return el;
	}

	for (const match of html.matchAll(/<(\w+)([^>]*)\sid="([^"]+)"([^>]*)>/g)) {
		const el = makeElement(match[1], match[3]);
		const attributes = match[2] + ' ' + match[4];
		const classMatch = attributes.match(/class="([^"]*)"/);
		if (classMatch) el.className = classMatch[1];
		el.checked = /\schecked(\s|$|\/)/.test(attributes);
		elements.set(match[3], el);
	}

	const document = {
		readyState: 'complete',
		title: '',
		getElementById: (id) => elements.get(id) || null,
		createElement: (tag) => makeElement(tag, ''),
		addEventListener() {},
		documentElement: makeElement('html', '')
	};
	document.documentElement.lang = 'en';
	document.documentElement.dir = '';
	document.documentElement.ownerDocument = document;
	const window = {
		addEventListener() {},
		webkit: {
			messageHandlers: {
				hsOnboarding: { postMessage: (m) => messages.push(JSON.parse(JSON.stringify(m))) }
			}
		}
	};
	const context = vm.createContext({ console, window, document, JSON });
	for (const script of SCRIPTS) vm.runInContext(script.text, context, { filename: script.name });
	return {
		window,
		document,
		elements,
		messages,
		el: (id) => elements.get(id),
		click: (id) => elements.get(id).click()
	};
}

module.exports = { html, loadPage };
