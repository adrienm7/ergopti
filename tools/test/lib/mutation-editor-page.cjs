// tools/test/lib/mutation-editor-page.cjs

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor in a Small Page
 * DESCRIPTION:
 * Opens the whole personal editor page without a browser: index.html parsed into
 * the small page tree, then the page's own scripts in page order, read from the
 * repository and run in a vm context, DOMContentLoaded included. A test types,
 * clicks and presses keys, then reads the page and what it sent to its host.
 *
 * FEATURES & RATIONALE:
 * 1. Time is the test's: no timer runs until tick() says how long passed.
 * 2. The import wizard, its readers and the vendor bundles are not loaded; the
 *    wizard is a recorder the test reads.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../../lib/paths.cjs');
const { Document } = require('./mutation-editor-page-document.cjs');
const { parseInto } = require('./mutation-editor-page-html.cjs');
const { Element } = require('./mutation-editor-page-dom.cjs');

const EDITOR = shared('ui', 'hotstring_editor');
const LOCALE = shared('core', 'i18n', 'data', 'locales', 'en.json');
const SKIPPED = /vendor\/|hotstring_import|remap_import|a11y_prefs|page_locale|\/i18n\.js/;

const html = fs.readFileSync(path.join(EDITOR, 'index.html'), 'utf8');
const strings = JSON.parse(fs.readFileSync(LOCALE, 'utf8'));
const scripts = Array.from(html.matchAll(/<script src="([^"?]+)(?:\?[^"]*)?"><\/script>/g), (m) =>
	path.resolve(EDITOR, m[1])
)
	.filter((file) => !SKIPPED.test(file))
	.map((file) => new vm.Script(fs.readFileSync(file, 'utf8'), { filename: file }));

/** A virtual clock: timers run when the test lets the time pass. */
function clock() {
	let now = 0;
	let next = 1;
	const timers = new Map();
	return {
		now: () => now,
		set: (fn, delay = 0) => (timers.set(next, { fn, at: now + delay }), next++),
		clear: (id) => timers.delete(id),
		tick(ms) {
			const until = now + ms;
			for (;;) {
				const due = [...timers].filter(([, t]) => t.at <= until).sort((a, b) => a[1].at - b[1].at);
				if (!due.length) break;
				const [id, timer] = due[0];
				timers.delete(id);
				now = timer.at;
				timer.fn();
			}
			now = until;
		}
	};
}

/** The globals a WebView gives the page. */
function globals(doc, time, host, options) {
	const storage = new Map(Object.entries(options.storage || {}));
	return {
		document: doc,
		console,
		TextEncoder,
		btoa,
		atob,
		crypto,
		TextDecoder,
		URL,
		setTimeout: time.set,
		clearTimeout: time.clear,
		performance: { now: () => 0 },
		MessageChannel: class {
			constructor() {
				const port1 = { onmessage: null, close() {} };
				this.port1 = port1;
				this.port2 = { postMessage: () => time.set(() => port1.onmessage(), 0) };
			}
		},
		HTMLButtonElement: { [Symbol.hasInstance]: (node) => !!node && node.tagName === 'BUTTON' },
		CSS: { escape: (s) => String(s).replace(/["\\]/g, '\\$&') },
		getSelection: () => doc.selection,
		innerWidth: 800,
		innerHeight: 600,
		getComputedStyle: () => ({ getPropertyValue: (name) => ` colour-of(${name}) ` }),
		// Told of a new size by the test alone (`resize`).
		ResizeObserver: class {
			constructor(told) {
				this.told = told;
			}
			observe(element) {
				element.resized = this.told;
			}
		},
		localStorage: {
			getItem: (k) => (storage.has(k) ? storage.get(k) : null),
			setItem: (k, v) => storage.set(k, String(v))
		},
		webkit: {
			messageHandlers: {
				hsEditor: { postMessage: (m) => host.push(JSON.parse(JSON.stringify(m))) }
			}
		}
	};
}

/** Puts a character or a text where the caret of a rich field is. */
function insertText(doc, field, text) {
	const selection = doc.selection;
	let range = selection.rangeCount ? selection.getRangeAt(0) : null;
	if (!range || !field.contains(range.startContainer)) {
		range = doc.createRange();
		range.selectNodeContents(field);
		range.collapse(false);
		selection.removeAllRanges();
		selection.addRange(range);
	}
	range.deleteContents();
	let node = range.startContainer;
	let at = range.startOffset;
	if (node.nodeType !== 3) {
		const before = node.childNodes[at - 1];
		if (before && before.nodeType === 3) [node, at] = [before, before.data.length];
		else {
			const made = doc.createTextNode('');
			node.insertBefore(made, node.childNodes[at] || null);
			[node, at] = [made, 0];
		}
	}
	node.data = node.data.slice(0, at) + text + node.data.slice(at);
	range.setStart(node, at + text.length);
	range.setEnd(node, at + text.length);
}

/** What a test does with its hands, on one page. */
function actions(doc, win, time) {
	const $ = (selector) => doc.querySelector(selector);
	const byId = (id) => {
		const node = doc.getElementById(id);
		assert.ok(node, 'the page has an element #' + id);
		return node;
	};
	const of = (target) => (typeof target === 'string' ? byId(target) : target);
	const fire = (target, type, init) => {
		const event = { type, ...init };
		of(target).dispatchEvent(event);
		return event;
	};
	const press = (target, key, init) => fire(target, 'keydown', { key, ...init });
	const click = (target, detail = 1) => {
		const node = of(target);
		if (detail) node.focus();
		node.click(detail);
	};
	/** Opens a « … » and takes one of its lines, named by its icon. */
	const choose = (more, icon) => {
		click(more, 0);
		const line = $(`#row-menu .icon-${icon}`);
		assert.ok(line, 'the menu has a line ' + icon);
		click(line, 0);
	};
	const caret = (node, offset) => {
		const range = doc.createRange();
		range.setStart(node, offset);
		range.collapse(true);
		doc.selection.removeAllRanges();
		doc.selection.addRange(range);
		return range;
	};
	/** Types as a user: one key after the other, into a field or a rich editor. */
	const type = (target, text) => {
		const field = of(target);
		field.focus();
		const rich = field.isContentEditable;
		for (const key of text) {
			if (press(field, key).defaultPrevented) continue;
			if (rich) insertText(doc, field, key);
			else field.value += key;
			fire(field, 'input', {});
			fire(field, 'keyup', { key });
		}
	};
	return {
		$,
		$$: (selector) => doc.querySelectorAll(selector),
		byId,
		fire,
		press,
		click,
		choose,
		caret,
		type,
		tick: (ms) => time.tick(ms),
		insert: (target, text) => insertText(doc, of(target), text),
		text: (target) => of(target).textContent,
		focused: () => doc.activeElement
	};
}

/**
 * Opens the page, ready but without data.
 * @param {{strings?: object, storage?: object}} [options] - `strings` replaces the
 *   English catalogue.
 * @returns {object} The page: `win`, `doc`, the hands of a user, `sent(action)`,
 *   `open(data)`.
 */
function openPage(options = {}) {
	const time = clock();
	const host = [];
	const compiled = new Map();
	let context;
	const doc = new Document((code, node, event) => {
		if (!compiled.has(code))
			compiled.set(code, vm.runInContext(`(function(event){${code}\n})`, context));
		compiled.get(code).call(node, event);
	});
	const win = globals(doc, time, host, options);
	win.window = win;
	context = vm.createContext(win);
	// The page sees its global proxy as `window`, not the sandbox object.
	const self = vm.runInContext('globalThis', context);
	doc.view = self;
	win.listeners = [];
	for (const name of ['addEventListener', 'removeEventListener'])
		win[name] = Element.prototype[name];
	win.dispatchEvent = (event) => doc.dispatch(self, event);
	doc.appendChild(doc.documentElement);
	parseInto(doc.documentElement, html.slice(html.indexOf('<head>'), html.indexOf('</html>')));
	doc.documentElement.setAttribute('lang', 'en');
	doc.body = doc.querySelector('body');
	win._i18n_strings = options.strings || strings;
	win._i18n_locale = 'en';
	const wizard = { opened: 0 };
	win.HotstringImportWizard = { open: () => wizard.opened++ };
	scripts.forEach((script) => script.runInContext(context));
	doc.dispatch(doc, { type: 'DOMContentLoaded' });
	const page = {
		win,
		doc,
		wizard,
		strings: options.strings || strings,
		...actions(doc, win, time),
		/** The data of every message of an action, in order. */
		sent: (action) => host.filter((m) => m.action === action).map((m) => m.data),
		host,
		/** The host's first payload. */
		open(data) {
			win.initData(vm.runInContext(`(${JSON.stringify(data)})`, context));
			return page;
		},
		/** Runs the page's pending microtasks and timers of no delay. */
		async settle() {
			for (let i = 0; i < 20; i += 1) {
				await new Promise((resolve) => setImmediate(resolve));
				time.tick(0);
			}
		},
		/** A value of the page, as this realm's plain data. */
		read: (code) => JSON.parse(vm.runInContext(`JSON.stringify(${code})`, context)),
		run: (code) => vm.runInContext(code, context)
	};
	return page;
}

/** One entry with the flags a new hotstring has. */
function entry(trigger, output, extra = {}) {
	return {
		trigger,
		output,
		is_word: true,
		auto_expand: true,
		is_case_sensitive: false,
		final_result: false,
		is_case_sensitive_strict: false,
		...extra
	};
}

/** The host's payload over the given sections. */
function payload(sections, extra = {}) {
	return { sections, trigger_char: '★', star: '★', platform: 'linux', ...extra };
}

module.exports = { openPage, entry, payload, strings };
