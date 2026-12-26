// tools/test/analyzer-formats/analysis_panel.page.cjs

/**
 * ==============================================================================
 * MODULE: Studio Page for the Analysis Panel Tests
 * DESCRIPTION:
 * The editor page's own scripts, in its order, around the small DOM of dom.cjs,
 * so a test can create the panel and use it as a reader does.
 *
 * FEATURES & RATIONALE:
 * 1. Every neighbour is the real one. Only the browser is replaced: the DOM,
 *    the storage, and the timers and message channel, whose tasks a test runs
 *    itself (settle), so nothing waits on a clock.
 * 2. The library and the corpora are cut to a few small ones, to keep one
 *    analysis short.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const { createDocument } = require('./dom.cjs');
const { fillCatalogue } = require('../../lib/product/products.cjs');

const UI = shared('ui');
const EDITOR = path.join(UI, 'layout_editor');
const PANEL = 'layout_analysis/analysis_panel.js';
// Scripts of the page's chrome, which no panel call reaches.
const SKIPPED = [
	'a11y_prefs.js',
	'page_locale.js',
	'theme_choice.js',
	'i18n.js',
	'layout_editor/editor_page.js',
	'layout_editor/standalone.js'
];
// The library layouts and the corpora the tests keep.
const LIBRARY = ['azerty', 'qwerty', 'colemak_dh'];
const TEXTS = {
	alpha:
		'the quick brown fox jumps over the lazy dog. she sells sea shells; we were there at seven.',
	beta: 'zzz qqq jjj kkk xylophone onyx nymph lymph myrrh gypsy rhythm crypt'
};

/** The editor page's script paths below the shared ui folder, in its order. */
function pageScripts() {
	const html = fs.readFileSync(path.join(EDITOR, 'index.html'), 'utf8');
	return [...html.matchAll(/<script src="([^"]+)"/g)]
		.map((m) => path.relative(UI, path.resolve(EDITOR, m[1])).split(path.sep).join('/'))
		.filter((file) => !SKIPPED.includes(file));
}

const compiled = new Map();
function script(file) {
	if (!compiled.has(file)) {
		const text = fs
			.readFileSync(path.join(UI, file), 'utf8')
			.replace(
				/^const (LAYOUT_COMPOSER_DATA|LAYER_EDITOR_DATA|LAYOUT_SOURCE_TABLES) =/m,
				'var $1 ='
			);
		compiled.set(file, new vm.Script(text, { filename: path.join(UI, file) }));
	}
	return compiled.get(file);
}

const catalogues = new Map();
/** A locale's strings, as the page's i18n.js seeds them. */
function strings(locale) {
	if (!catalogues.has(locale)) {
		const file = shared('core', 'i18n', 'data', 'locales', `${locale}.json`);
		catalogues.set(locale, {
			...fillCatalogue(JSON.parse(fs.readFileSync(file, 'utf8'))),
			'_meta.locale': locale
		});
	}
	return catalogues.get(locale);
}

/** Parses the constant markup a script writes with innerHTML. */
function parseInto(element, html) {
	const stack = [element];
	const tags = /<\/?([a-z0-9]+)([^>]*?)(\/?)>|([^<]+)/g;
	for (const [all, tag, attributes, selfClosed, text] of html.matchAll(tags)) {
		const top = stack[stack.length - 1];
		if (text !== undefined) {
			if (text.trim()) top.append(text);
		} else if (all.startsWith('</')) stack.pop();
		else {
			const node = element.ownerDocument.createElement(tag);
			for (const [, name, value] of attributes.matchAll(/([\w-]+)(?:="([^"]*)")?/g))
				node.setAttribute(name, value ?? '');
			top.append(node);
			if (!selfClosed && !['input', 'br'].includes(tag)) stack.push(node);
		}
	}
}

/** A page's document with what these scripts use beyond dom.cjs. */
function pageDocument() {
	const document = createDocument();
	document.readyState = 'loading';
	// A browser refuses an element without a tag name.
	const create = document.createElement;
	document.createElement = (tag) => {
		if (!tag) throw new Error('InvalidCharacterError: an element needs a tag name');
		return create(tag);
	};
	const proto = Object.getPrototypeOf(document.body);
	const base = Object.getOwnPropertyDescriptor(proto, 'querySelectorAll').value;
	if (!proto.patched) {
		proto.patched = true;
		Object.defineProperty(proto, 'innerHTML', {
			configurable: true,
			set(html) {
				this.replaceChildren();
				parseInto(this, html);
			}
		});
		// dom.cjs's after() adopts twice and throws.
		proto.after = function (...items) {
			const siblings = this.parentNode.childNodes;
			const next = siblings[siblings.indexOf(this) + 1] || null;
			for (const item of items) this.parentNode.insertBefore(item, next);
		};
		proto.querySelectorAll = function (selector) {
			if (selector === 'input:checked')
				return base.call(this, 'input').filter((input) => input.checked);
			if (selector === ':scope > legend')
				return this.children.filter((child) => child.localName === 'legend');
			return base.call(this, selector);
		};
	}
	return document;
}

/** A storage as a browser's: strings only; `refuses` makes every write throw. */
function memoryStorage() {
	const values = new Map();
	return {
		values,
		refuses: false,
		getItem: (key) => (values.has(key) ? values.get(key) : null),
		setItem(key, value) {
			if (this.refuses) throw new Error('QuotaExceededError');
			values.set(key, String(value));
		},
		removeItem: (key) => values.delete(key)
	};
}

/** What the scripts read from a browser window, its timers run by the test. */
function browserGlobals({ document, storage, timers, tasks, logs }) {
	const listeners = new Map();
	let serial = 0;
	class Channel {
		constructor() {
			const port1 = { onmessage: null, close() {} };
			this.port1 = port1;
			this.port2 = { postMessage: (data) => tasks.push(() => port1.onmessage({ data })) };
		}
	}
	return {
		process,
		document,
		localStorage: storage,
		MessageChannel: Channel,
		setTimeout: (run, delay) => {
			timers.set(++serial, { run, delay });
			return serial;
		},
		clearTimeout: (id) => timers.delete(id),
		console: {
			log: () => {},
			info: () => {},
			debug: () => {},
			warn: (...args) => logs.warn.push(args),
			error: (...args) => logs.error.push(args)
		},
		addEventListener: (type, listener) => {
			if (!listeners.has(type)) listeners.set(type, []);
			listeners.get(type).push(listener);
		},
		removeEventListener: () => {},
		dispatchEvent: (event) => {
			for (const listener of listeners.get(event.type) || []) listener(event);
		},
		matchMedia: (query) => ({ matches: false, media: query, addEventListener: () => {} }),
		CustomEvent: class {
			constructor(type, init) {
				this.type = type;
				this.detail = init && init.detail;
			}
		},
		performance,
		TextEncoder,
		TextDecoder,
		Blob,
		Response,
		CompressionStream,
		DecompressionStream,
		atob,
		btoa,
		URL
	};
}

/** The page's waiting work: its tasks first, then its timers. */
function pageRuns(timers, tasks) {
	const runs = {
		/** One pending task or timer and the promises it resolves; false when none is left. */
		async step() {
			await new Promise((resolve) => setImmediate(resolve));
			if (tasks.length) tasks.shift()();
			else if (timers.size) {
				const [id, timer] = timers.entries().next().value;
				timers.delete(id);
				// Not awaited: a run waits for tasks a later step delivers.
				timer.run();
			} else return false;
			await new Promise((resolve) => setImmediate(resolve));
			return true;
		},
		/** The pause ends now, before the slices still waiting. */
		async pauseEnds() {
			if (timers.size === 0) throw new Error('no pause is running');
			for (const [id, timer] of [...timers]) {
				timers.delete(id);
				timer.run();
			}
			await new Promise((resolve) => setImmediate(resolve));
		},
		/** Runs the pending timers, then every task and promise they start. */
		async settle() {
			for (let quiet = 0; quiet < 3; ) quiet = (await runs.step()) ? 0 : quiet + 1;
		}
	};
	return runs;
}

/** Loads the editor page's scripts but the panel's; `run` loads one more. */
function loadPage(context) {
	const files = pageScripts();
	const at = files.indexOf(PANEL);
	if (at < 0) throw new Error('the editor page no longer loads the panel');
	const boards = [];
	const run = (file) => {
		script(file).runInContext(context);
		// The key board's drawing needs a real browser: record what it is given.
		if (file === 'layout_analysis/board/keyviz_board.js')
			context.LAYOUT_KEYVIZ = {
				...context.LAYOUT_KEYVIZ,
				draw: (box, board) => boards.push({ box, board }),
				mark: () => {},
				controllerOf: () => null
			};
	};
	for (const file of files.slice(0, at)) run(file);
	// The panel needs the scripts loaded after it too, at create() time.
	for (const file of files.slice(at + 1)) run(file);

	return { boards, run };
}

/**
 * A fresh Studio page with every script loaded.
 * @param {object} [options] - stored: the storage's entries (objects, written as
 *   JSON); texts: corpus id → text; wholeLibrary: keep every library layout.
 * @returns {object} The page's helpers.
 */
function studio(options = {}) {
	const document = pageDocument();
	const timers = new Map();
	const tasks = [];
	const logs = { error: [], warn: [] };
	const storage = memoryStorage();
	for (const [key, value] of Object.entries(options.stored || {}))
		storage.values.set(key, typeof value === 'string' ? value : JSON.stringify(value));

	const context = vm.createContext(browserGlobals({ document, storage, timers, tasks, logs }));
	context.window = context;
	context._i18n_strings = strings(options.locale || 'en');

	const { boards, run } = loadPage(context);

	const get = (name) => vm.runInContext(name, context);
	const E = get('LAYOUT_ANALYSIS');
	const DATA = get('LAYOUT_ANALYSIS_DATA');
	if (!options.wholeLibrary)
		DATA.layouts = DATA.layouts.filter((layout) => LIBRARY.includes(layout.id));
	const texts = options.texts || TEXTS;
	const template = DATA.corpora.find((corpus) => corpus.language === 'en');
	DATA.corpora = Object.keys(texts).map((id) => ({
		...template,
		id,
		title: id.toUpperCase(),
		title_key: undefined,
		script: `${id}.js`
	}));
	context.LAYOUT_ANALYSIS_CORPORA = Object.fromEntries(
		Object.entries(texts).map(([id, text]) => [id, E.ngramsFromText(text)])
	);

	const page = {
		...pageRuns(timers, tasks),
		context,
		document,
		storage,
		logs,
		timers,
		tasks,
		get,
		E,
		DATA,
		strings: context._i18n_strings,
		/** The key boards drawn, newest last. */
		boards,
		/** Loads the panel script, once, and returns what it publishes. */
		module() {
			if (!page.published) {
				run(PANEL);
				page.published = get('LAYOUT_ANALYSIS_PANEL');
			}
			return page.published;
		},
		/** A panel in the page. */
		create(panelOptions) {
			const panel = page.module().create(panelOptions);
			document.body.append(panel.node);
			return panel;
		},
		/** An editor document holding a library layout, as « Start from » makes it. */
		documentOf(layoutId = 'qwerty', id = 'mine', name = 'Mine') {
			const source = E.libraryLayouts().find((layout) => layout.id === layoutId);
			const started = get('LayoutSourceIO').startFromDocument(
				get('LAYOUT_FORMATS').toSource(source),
				id,
				name
			);
			return started.doc;
		}
	};
	return page;
}

/**
 * A panel with everything it tells recorded, and the reader's gestures.
 * @param {object} page - studio()'s.
 * @param {object} panel - Its panel.
 */
function wired(page, panel) {
	const told = { results: [], heats: [], highlights: [] };
	const plain = (value) => value && JSON.parse(JSON.stringify(value));
	panel.onResult((result) => told.results.push(plain(result)));
	panel.onHeat((heat) => told.heats.push(plain(heat)));
	panel.onHighlight((codes) => told.highlights.push(plain(codes)));
	const $ = (selector) => panel.node.querySelector(selector);
	const choose = async (id, value) => {
		const select = $(`#la-panel-${id}`);
		select.value = value;
		select.fire('change');
		await page.settle();
	};
	const show = async (doc, lineage = 'a') => {
		panel.update(doc, lineage);
		await page.settle();
	};
	return { page, panel, told, $, choose, show };
}

/** A fresh page with its panel wired. */
function opened(options = {}, panelOptions) {
	const page = studio(options);
	return wired(page, page.create(panelOptions));
}

module.exports = { studio, opened, wired };
