// tools/test/lib/mutation-editor-store-page.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Page for Its Store, History and Backup Tests
 * DESCRIPTION:
 * The personal hotstring editor's page without a browser: its own index.html in
 * the small DOM, every script it loads run in one vm context in page order, and
 * a fake host that records what the page sends. Timers and the clock belong to
 * the test.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../../lib/paths.cjs');
const { Document, Event, EventTarget, parse } = require('./comparer-dom.cjs');

const EDITOR = shared('ui', 'hotstring_editor');
const STRINGS = JSON.parse(
	fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
);
const HTML = fs.readFileSync(path.join(EDITOR, 'index.html'), 'utf8');
const SCRIPT_TAG = /<script src="([^"?]+)(?:\?[^"]*)?"><\/script>/g;
const SCRIPTS = Array.from(HTML.matchAll(SCRIPT_TAG), (m) => path.resolve(EDITOR, m[1]));
const compiled = new Map();

/** A copy of a value of the page's realm, so strict assertions compare it. */
const plain = (value) => (value === undefined ? undefined : JSON.parse(JSON.stringify(value)));

/** The script of a file, compiled once for every page of a test run. */
function script(file) {
	if (!compiled.has(file))
		compiled.set(file, new vm.Script(fs.readFileSync(file, 'utf8'), { filename: file }));
	return compiled.get(file);
}

/** The document of index.html, its scripts left out of the tree. */
function pageDocument() {
	const document = new Document();
	document.documentElement.setAttribute('lang', 'fr');
	const body = /<body>([\s\S]*)<\/body>/.exec(HTML)[1].replace(SCRIPT_TAG, '');
	document.body.append(...parse(document, body));
	return document;
}

/** Timers a test runs by hand. */
function timers() {
	const queue = new Map();
	let last = 0;
	let time = 0;
	return {
		set(callback, delay) {
			queue.set(++last, { callback, at: time + (delay || 0) });
			return last;
		},
		clear: (id) => queue.delete(id),
		advance(ms) {
			const until = time + ms;
			for (;;) {
				const due = [...queue]
					.filter(([, t]) => t.at <= until)
					.sort((a, b) => a[1].at - b[1].at)[0];
				if (!due) break;
				queue.delete(due[0]);
				time = due[1].at;
				due[1].callback();
			}
			time = until;
		}
	};
}

/**
 * Loads the page and fires DOMContentLoaded.
 * @returns {Object} The page: its document, context, messages and the gestures.
 */
function loadPage() {
	const document = pageDocument();
	const view = new EventTarget();
	document.defaultView = view;
	const clock = timers();
	const messages = [];
	const context = {
		document,
		console,
		Event,
		setTimeout: clock.set,
		clearTimeout: clock.clear,
		setInterval: () => 0,
		clearInterval() {},
		requestAnimationFrame: (callback) => clock.set(callback, 16),
		queueMicrotask,
		TextEncoder,
		TextDecoder,
		URL,
		btoa,
		atob,
		Blob,
		structuredClone,
		performance: { now: () => 0 },
		navigator: { userAgent: 'test', platform: 'Linux', language: 'en' },
		location: { href: 'file:///editor/index.html', search: '', hash: '' },
		getSelection: () => null,
		matchMedia: () => ({ matches: false, addEventListener() {} }),
		getComputedStyle: () => ({ getPropertyValue: () => '' }),
		addEventListener: view.addEventListener.bind(view),
		removeEventListener: view.removeEventListener.bind(view),
		_i18n_strings: Object.assign({}, STRINGS),
		webkit: {
			messageHandlers: { hsEditor: { postMessage: (m) => messages.push(plain(m)) } }
		},
		__now: Date.UTC(2026, 0, 2, 15, 4)
	};
	context.window = context;
	vm.createContext(context);
	vm.runInContext(
		`Date = class extends Date {
			constructor(...args) { super(...(args.length ? args : [globalThis.__now])); }
			static now() { return globalThis.__now; }
		};`,
		context
	);
	SCRIPTS.forEach((file) => script(file).runInContext(context));
	document.dispatchEvent(new Event('DOMContentLoaded'));
	return page(context, document, clock, messages);
}

/** The gestures and readings of a loaded page. */
function page(context, document, clock, messages) {
	const byId = (id) => {
		const found = document.getElementById(id);
		if (!found) throw new Error(`hotstring editor: no element #${id}`);
		return found;
	};
	const run = (code) => vm.runInContext(code, context);
	const sent = (action) => messages.filter((m) => m.action === action).map((m) => m.data);
	return {
		window: context,
		document,
		byId,
		run,
		sent,
		$: (selector) => document.querySelector(selector),
		all: (selector) => Array.from(document.querySelectorAll(selector)),
		last: (action) => sent(action).at(-1),
		advance: (ms) => clock.advance(ms),
		/** Sets the clock the page reads. */
		now: (iso) => (context.__now = Date.parse(iso)),
		/** The model the page holds, as plain data. */
		data: () => plain(run('D.sections')),
		/** Sends the page the library of the host. */
		init(data) {
			context.initData(Object.assign({ trigger_char: '★', platform: 'linux' }, data));
		},
		/** Answers store_read with a file's text, or with a host answer as given. */
		store(content) {
			context.editorStore(typeof content === 'string' ? { ok: true, content } : content);
		},
		/** The store last handed to the host, or undefined. */
		written() {
			const data = sent('store_write').at(-1);
			return data && JSON.parse(data.content);
		},
		/** A key press on a target; returns false when the page took it. */
		key(target, key, modifiers) {
			const event = new Event('keydown', { bubbles: true, cancelable: true, key, ...modifiers });
			return target.dispatchEvent(event);
		},
		/** Types into an editor or a field: replaces its content, then says so. */
		type(id, text) {
			const element = byId(id);
			if (element.localName === 'input') element.value = text;
			else element.textContent = text;
			element.dispatchEvent(new Event('input', { bubbles: true }));
		},
		/** Is a dialog open. */
		open: (id) => byId(id).classList.contains('on'),
		save: () => run('saveEntry(false)')
	};
}

/**
 * A hotstring as the host sends it.
 * @param {string} trigger - The trigger.
 * @param {string} output - The replacement.
 * @param {Object} [more] - Other fields, or other values of the options.
 * @returns {Object} The entry.
 */
function entry(trigger, output, more) {
	const options = { is_word: true, auto_expand: true, is_case_sensitive: false };
	return { trigger, output, ...options, final_result: false, ...more };
}

/** Two sections: « Aaa » with two hotstrings, « Bbb » with one. */
function library() {
	return {
		sections: [
			{ name: 'a', description: 'Aaa', entries: [entry('adr★', 'street'), entry('sig★', 'me')] },
			{ name: 'b', description: 'Bbb', entries: [entry('cl★', 'console')] }
		]
	};
}

/**
 * A page that has its library and, unless `content` is null, its store.
 * @param {Object} [data] - The initData payload.
 * @param {string|null} [content] - The store file's text, empty for none yet.
 */
function openEditor(data, content) {
	const opened = loadPage();
	opened.init(data || library());
	if (content !== null) opened.store(content || '');
	return opened;
}

/** Opens a hotstring's form, types its new replacement and saves it. */
function edit(opened, si, ei, output) {
	opened.run(`showEditEntry(${si}, ${ei})`);
	opened.type('e-out', output);
	opened.save();
}

module.exports = { loadPage, openEditor, library, entry, edit, STRINGS, plain };
