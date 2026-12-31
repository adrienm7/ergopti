// tools/test/support/small-dialogs-page.cjs

/**
 * ==============================================================================
 * MODULE: Small Dialogs Page Harness
 * DESCRIPTION:
 * Runs the script of a small dialog page, unmodified, with the real host bridge
 * over a document built from its index.html, so a test reads what the user sees
 * and what the page posts to its host.
 *
 * FEATURES & RATIONALE:
 * 1. Browser semantics where a page depends on them: assigning textContent
 *    drops the children, focus() moves the active element, closest() walks up.
 * 2. Strict selectors: a selector the harness does not know throws, so a page
 *    cannot silently match nothing.
 * 3. Timers are queued and run by the test, never by the clock.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { loadSearchStatus } = require('./search-status-page.cjs');
const { shared } = require('../../lib/paths.cjs');
const { withMutant } = require('./mutant-sandbox.cjs');

const UI = shared('ui');

/** A file of the shared UI tree. */
const readUi = (...parts) => fs.readFileSync(path.join(UI, ...parts), 'utf8');

/** Whether an element answers a selector a page passes to closest(). */
const MATCHES = {
	'li[role="option"]': (el) => el.tagName === 'LI' && el.getAttribute('role') === 'option'
};

/**
 * An event as a page receives it; defaultPrevented records preventDefault().
 * @param {string} type
 * @param {object} target
 * @param {object} [fields]
 * @returns {object}
 */
function makeEvent(type, target, fields) {
	return {
		type,
		target,
		currentTarget: target,
		isComposing: false,
		defaultPrevented: false,
		preventDefault() {
			this.defaultPrevented = true;
		},
		...fields
	};
}

/**
 * Builds one element.
 * @param {string} tag
 * @param {object} doc The owning document.
 * @returns {object}
 */
function makeElement(tag, doc) {
	const attributes = {};
	const listeners = {};
	const classes = new Set();
	let ownText = '';
	const el = {
		tagName: tag.toUpperCase(),
		parent: null,
		children: [],
		dataset: {},
		attributes,
		listeners,
		id: '',
		type: '',
		dir: '',
		value: '',
		disabled: false,
		hidden: false,
		checked: false,
		selections: 0,
		scrolls: [],
		classList: {
			contains: (name) => el.className.split(' ').includes(name),
			toggle(name, on) {
				if (on) classes.add(name);
				else classes.delete(name);
				el.className = [...classes].join(' ');
			}
		},
		className: '',
		get textContent() {
			return ownText + el.children.map((child) => child.textContent).join('');
		},
		set textContent(text) {
			ownText = String(text);
			el.children = [];
		},
		appendChild(child) {
			child.parent = el;
			el.children.push(child);
			return child;
		},
		setAttribute(name, next) {
			attributes[name] = String(next);
		},
		getAttribute: (name) => (name in attributes ? attributes[name] : null),
		removeAttribute(name) {
			delete attributes[name];
		},
		addEventListener(type, handler) {
			(listeners[type] = listeners[type] || []).push(handler);
		},
		/** Delivers an event to the listeners and returns it. */
		fire(type, fields) {
			const event = makeEvent(type, el, fields);
			for (const handler of listeners[type] || []) handler(event);
			return event;
		},
		/** A user's click: a disabled control receives none. */
		click() {
			if (!el.disabled) el.fire('click');
		},
		focus() {
			doc.activeElement = el;
		},
		select() {
			el.selections += 1;
		},
		scrollIntoView(options) {
			el.scrolls.push(structuredClone(options));
		},
		closest(selector) {
			const matches = MATCHES[selector];
			if (!matches) throw new Error('unsupported selector: ' + selector);
			for (let at = el; at; at = at.parent) if (matches(at)) return at;
			return null;
		}
	};
	return el;
}

/** Every element of a tree, the root included, in document order. */
function all(root) {
	return [root, ...root.children.flatMap(all)];
}

/**
 * The document of a page, from the tags of its index.html that carry an id or a
 * translation key; `missing` ids are left out, as a trimmed host page would.
 * @param {string} page Folder below common/ui.
 * @param {string[]} missing
 * @returns {object}
 */
function makeDocument(page, missing) {
	const listeners = {};
	const byId = new Map();
	const statics = [];
	const main = {};
	const doc = {
		title: '',
		byId,
		statics,
		listeners,
		createElement: (tag) => makeElement(tag, doc),
		createTextNode(text) {
			const node = makeElement('#text', doc);
			node.textContent = text;
			return node;
		},
		getElementById(id) {
			if (byId.has(id)) return byId.get(id);
			// Rows built by the page are found once appended under a static node.
			for (const top of statics.concat([...byId.values()])) {
				const found = all(top).find((el) => el.id === id);
				if (found) return found;
			}
			return null;
		},
		querySelector(selector) {
			if (selector === 'main') return main.el;
			throw new Error('unsupported selector: ' + selector);
		},
		querySelectorAll(selector) {
			const attribute = /^\[(data-i18n(?:-aria-label)?)\]$/.exec(selector);
			if (!attribute) throw new Error('unsupported selector: ' + selector);
			return statics.filter((el) => el.getAttribute(attribute[1]) !== null);
		},
		addEventListener(type, handler) {
			(listeners[type] = listeners[type] || []).push(handler);
		},
		fire(type, fields) {
			const event = makeEvent(type, doc, fields);
			for (const handler of listeners[type] || []) handler(event);
			return event;
		}
	};
	doc.body = makeElement('body', doc);
	doc.activeElement = doc.body;
	main.el = makeElement('main', doc);
	for (const match of readUi(page, 'index.html').matchAll(/<([a-z][a-z0-9]*)\b([^<>]*)>/g)) {
		const [, tag, rest] = match;
		const id = /(?:^|\s)id="([^"]+)"/.exec(rest);
		const keys = [...rest.matchAll(/\s(data-i18n(?:-aria-label)?)="([^"]+)"/g)];
		if (!id && keys.length === 0) continue;
		if (id && missing.includes(id[1])) continue;
		const el = tag === 'main' ? main.el : makeElement(tag, doc);
		el.disabled = /\sdisabled(?![-="])/.test(rest);
		el.hidden = /\shidden(?![-="])/.test(rest);
		for (const [, name, key] of keys) el.setAttribute(name, key);
		if (keys.length) statics.push(el);
		if (id) {
			el.id = id[1];
			byId.set(id[1], el);
		}
	}
	// The list of the picker sits in <main>, whose clicks it delegates.
	if (byId.has('choices')) main.el.appendChild(byId.get('choices'));
	return doc;
}

/**
 * Loads a page's script.js in a fresh context with the real host bridge.
 * @param {string} page Folder below common/ui.
 * @param {object} options
 * @param {string} options.bridge The only message handler the host registers.
 * @param {object} [options.globals] More globals, set before the script runs.
 * @param {string[]} [options.missing] Ids the document does not have.
 * @returns {object} { context, document, el, messages, errors, timers, settle, windowFire }
 */
function loadPage(page, { bridge, globals = {}, missing = [] }) {
	const document = makeDocument(page, missing);
	const messages = [];
	const errors = [];
	const timers = [];
	const windowListeners = {};
	const sandbox = {
		document,
		console: { log() {}, warn() {}, error: (...args) => errors.push(args.join(' ')) },
		setTimeout: (fn, ms) => timers.push({ fn, ms }),
		TextDecoder,
		atob: (text) => Buffer.from(text, 'base64').toString('binary'),
		addEventListener(type, handler) {
			(windowListeners[type] = windowListeners[type] || []).push(handler);
		},
		webkit: {
			messageHandlers: {
				[bridge]: { postMessage: (payload) => messages.push(structuredClone(payload)) }
			}
		}
	};
	sandbox.window = sandbox;
	Object.assign(sandbox, globals);
	const context = vm.createContext(withMutant(sandbox));
	const run = (parts) =>
		vm.runInContext(readUi(...parts), context, { filename: path.join(UI, ...parts) });
	run(['host_bridge.js']);
	const settle = page === 'emulation_picker' ? loadSearchStatus(context) : null;
	run([page, 'script.js']);
	return {
		context,
		document,
		el: (id) => document.getElementById(id),
		messages,
		errors,
		timers,
		settle,
		windowFire(type) {
			for (const handler of windowListeners[type] || []) handler(makeEvent(type, context));
		}
	};
}

module.exports = { all, loadPage };
