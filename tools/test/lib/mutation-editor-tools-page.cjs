// tools/test/lib/mutation-editor-tools-page.cjs

/**
 * ==============================================================================
 * MODULE: A Whole Hotstring Editor Page Under Node
 * DESCRIPTION:
 * Opens the personal hotstring editor's real index.html with every script it
 * loads, as the host's web view does, over the small DOM of comparer-dom.cjs.
 * A test then gives it the host's data, clicks, types and presses keys, and
 * reads what the page shows and what it sends to the host.
 *
 * FEATURES & RATIONALE:
 * 1. The scripts are read from the page's own script tags, so nothing the page
 *    runs is stubbed out; only the loaders of strings and theme are left out,
 *    the French strings being given as a host gives them.
 * 2. Time is a fake clock: a test says how long it waits.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const { Document, Element, Event, EventTarget, parse } = require('./comparer-dom.cjs');
const { Text } = require('./comparer-dom-nodes.cjs');
const { Range, Selection } = require('./mutation-editor-tools-selection.cjs');

const EDITOR = shared('ui', 'hotstring_editor');
const LOCALE = 'fr';
// Loaders of the strings and the theme: nothing here draws.
const SKIPPED = new Set(['i18n.js', 'a11y_prefs.js', 'page_locale.js', 'theme_tokens.js']);
const compiled = new Map();

if (!Object.getOwnPropertyDescriptor(Text.prototype, 'length'))
	Object.defineProperty(Text.prototype, 'length', {
		configurable: true,
		get() {
			return this.data.length;
		}
	});

// The page divides by a row's height to know how many rows fill the window: a
// shown element has one, as in a browser.
const ROW_HEIGHT = 40;
Object.defineProperty(Element.prototype, 'offsetHeight', {
	configurable: true,
	get() {
		return this.rendered ? ROW_HEIGHT : 0;
	}
});

// Rows drawn after the first screenful are appended as markup.
Element.prototype.insertAdjacentHTML = function (where, html) {
	if (where !== 'beforeend') throw new Error(`test DOM: no insertion ${where}`);
	for (const node of parse(this.ownerDocument, html)) this.appendChild(node);
};

/** Reads and compiles a script once. */
function script(file) {
	if (!compiled.has(file))
		compiled.set(file, new vm.Script(fs.readFileSync(file, 'utf8'), { filename: file }));
	return compiled.get(file);
}

/** The strings of one locale, the product names filled in as i18n.js does. */
function strings(locale) {
	const file = shared('core', 'i18n', 'data', 'locales', `${locale}.json`);
	const flat = {};
	const walk = (value, prefix) => {
		for (const [key, inner] of Object.entries(value)) {
			const full = prefix ? `${prefix}.${key}` : key;
			if (typeof inner === 'string') flat[full] = inner;
			else walk(inner, full);
		}
	};
	walk(JSON.parse(fs.readFileSync(file, 'utf8')), '');
	return flat;
}

/** A fake clock: setTimeout only fires when a test waits. */
function clock() {
	let now = 0;
	let serial = 0;
	const timers = new Map();
	return {
		set: (run, delay = 0) => {
			timers.set(++serial, { run, due: now + delay });
			return serial;
		},
		clear: (id) => timers.delete(id),
		wait(ms) {
			const end = now + ms;
			for (;;) {
				const next = [...timers].sort((a, b) => a[1].due - b[1].due || a[0] - b[0])[0];
				if (!next || next[1].due > end) break;
				timers.delete(next[0]);
				now = next[1].due;
				next[1].run();
			}
			now = end;
		}
	};
}

/** The page's markup put in a new test document, and its script files. */
function markup() {
	const html = fs.readFileSync(path.join(EDITOR, 'index.html'), 'utf8');
	const document = new Document();
	const body = /<body[^>]*>([\s\S]*)<\/body>/.exec(html)[1];
	for (const node of parse(document, body.replace(/<script[\s\S]*?<\/script>/g, '')))
		document.body.appendChild(node);
	const files = Array.from(
		html.matchAll(/<script src="([^"?]+)(?:\?[^"]*)?"><\/script>/g),
		(match) => match[1]
	)
		.filter((source) => !SKIPPED.has(path.basename(source)))
		.map((source) => path.resolve(EDITOR, source));
	return { document, files: Array.from(new Set(files)) };
}

/** The globals a web view gives the page. */
function globals(document, time, sent, extra) {
	const win = new EventTarget();
	const selection = new Selection();
	document.createRange = () => new Range(document);
	document.defaultView = win;
	document.documentElement.lang = LOCALE;
	const stored = new Map();
	return {
		document,
		console,
		Event,
		setTimeout: time.set,
		clearTimeout: time.clear,
		queueMicrotask,
		MessageChannel,
		TextDecoder,
		TextEncoder,
		btoa,
		performance,
		atob,
		URL,
		HTMLButtonElement: {
			[Symbol.hasInstance]: (node) => !!node && node.localName === 'button'
		},
		CSS: { escape: (value) => String(value).replace(/[^\w\u0080-\uffff-]/g, '\\$&') },
		localStorage: {
			getItem: (key) => (stored.has(key) ? stored.get(key) : null),
			setItem: (key, value) => stored.set(key, String(value))
		},
		getSelection: () => selection,
		ResizeObserver: class {
			observe() {}
		},
		addEventListener: win.addEventListener.bind(win),
		removeEventListener: win.removeEventListener.bind(win),
		location: { href: 'file:///editor/index.html' },
		webkit: { messageHandlers: { hsEditor: { postMessage: (m) => sent.push(m) } } },
		_i18n_locale: LOCALE,
		_i18n_strings: strings(LOCALE),
		...extra
	};
}

/**
 * The host's data for a library.
 * @param {Object[]} sections - The sections with their entries.
 * @param {Object} [more] - Other fields of the payload.
 * @returns {Object} What initData receives.
 */
function payload(sections, more = {}) {
	return { platform: 'linux', trigger_char: '★', sections, ...more };
}

/** A section of the library. */
function section(name, entries, more = {}) {
	return { name, description: name, entries, _exp: true, ...more };
}

/** An entry, with the usual options of the form. */
function entry(trigger, output, more = {}) {
	return { trigger, output, is_word: true, auto_expand: true, ...more };
}

/** Writes the data-i18n strings into the markup, as i18n.js does in the app. */
function translate(document, table) {
	for (const node of document.querySelectorAll('[data-i18n]'))
		node.textContent = table[node.getAttribute('data-i18n')] || '';
}

/**
 * Opens the editor.
 * @param {Object|null} data - What the host sends, or null to send nothing yet.
 * @param {{strings?: Object, globals?: Object}} [options] - Extra globals.
 * @returns {Object} The page's handles.
 */
function openEditor(data, options = {}) {
	const { document, files } = markup();
	const time = clock();
	const sent = [];
	const context = vm.createContext(globals(document, time, sent, options.globals || {}));
	context.window = context;
	context.self = context;
	translate(document, context._i18n_strings);
	for (const file of files) script(file).runInContext(context);
	document.dispatchEvent(new Event('DOMContentLoaded'));
	const page = handles({ context, document, time, sent });
	if (data) context.initData(JSON.parse(JSON.stringify(data)));
	return page;
}

/** What a test does to an open page. */
function handles({ context, document, time, sent }) {
	const $ = (selector) => {
		const found = document.querySelector(selector);
		if (!found) throw new Error(`no element ${selector}`);
		return found;
	};
	const all = (selector) => document.querySelectorAll(selector);
	const run = (code) => vm.runInContext(code, context);
	/** The inline handlers of the markup, which the small DOM does not run itself. */
	const inline = (element, type, event) => {
		for (let node = element; node && node.getAttribute; node = node.parentNode) {
			const code = node.getAttribute(`on${type}`);
			if (code) {
				event.currentTarget = node;
				context.__target = node;
				context.__event = event;
				run(`(function (event) { ${code} }).call(__target, __event)`);
			}
			if (event.stopped) return;
		}
	};
	const click = (target, init) => {
		const element = typeof target === 'string' ? $(target) : target;
		if (element.disabled) return;
		let seen = null;
		element.addEventListener('click', (e) => (seen = e), { once: true });
		element.click({ detail: 0, ...init });
		if (seen) inline(element, 'click', seen);
	};
	/** Presses a key on an element, the focused one by default. */
	const key = (name, init = {}, target = document.activeElement) => {
		const element = typeof target === 'string' ? $(target) : target;
		const event = new Event('keydown', { bubbles: true, cancelable: true, key: name, ...init });
		element.dispatchEvent(event);
		return event;
	};
	/** Fires input (and the inline oninput) on an element. */
	const input = (target, init = {}) => {
		const element = typeof target === 'string' ? $(target) : target;
		const event = new Event('input', { bubbles: true, ...init });
		element.dispatchEvent(event);
		inline(element, 'input', event);
	};
	const t = (name, values = {}) => {
		let text = context._i18n_strings[name];
		if (text === undefined) throw new Error(`no string ${name}`);
		for (const [slot, value] of Object.entries(values))
			text = text.replace(slot, () => String(value));
		return text;
	};
	return {
		context,
		document,
		sent,
		$,
		all,
		run,
		t,
		click,
		key,
		input,
		text: (selector) => $(selector).textContent,
		wait: (ms) => time.wait(ms),
		/** Messages of one action sent to the host, oldest first. */
		messages: (action) =>
			JSON.parse(JSON.stringify(sent.filter((m) => m.action === action).map((m) => m.data))),
		/** Writes plain text in a rich field of the form, as typing does. */
		type(selector, value) {
			const field = $(selector);
			field.textContent = value;
			input(field);
		},
		/** Checks or clears a box of the form. */
		tick(selector, on) {
			if ($(selector).checked !== on) click(selector);
		}
	};
}

module.exports = { openEditor, payload, section, entry, strings };
