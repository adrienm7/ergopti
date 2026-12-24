// packages/analysis/optimizer/tests/web/support/optimizer_page.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Fixture
 * DESCRIPTION:
 * Opens the real Optimiser page in Node: every script its index.html loads, in
 * its order, on page_dom.js, with a clock, timers, storages, workers and a
 * framing window the test holds.
 *
 * FEATURES & RATIONALE:
 * 1. This package's scripts come from its own src/, the others from the shared
 *    tree, so what runs is what the page ships. Nothing of the engine, the
 *    keyboards or the Studio's shared scripts is stubbed.
 * 2. The words are not the English ones: each locale key's text is the key and
 *    its placeholders (`layout_optimizer.status.running|evaluations=12|…`), so a
 *    test pins which sentence is said with which values, whatever its wording.
 *    A key the catalogue lacks shows without that form, as the bare key.
 * 3. Fast: the library is cut to the layouts asked for (all 819 take most of a
 *    page's opening), and each source is compiled once per process.
 * 4. Time stands still until the test moves it, and nothing reaches a network.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { createRequire } = require('node:module');
const { Document, Target } = require('./page_dom.js');

const PACKAGE = path.join(__dirname, '..', '..', '..');
const MARKER = path.join('manifest', 'paths.json');
let root = PACKAGE;
while (!fs.existsSync(path.join(root, MARKER))) {
	if (path.dirname(root) === root) throw new Error('no repository above the optimizer package');
	root = path.dirname(root);
}
const repoPaths = createRequire(path.join(root, 'package.json'))('#paths');
const SHARED_UI = repoPaths.abs('lab.ui');
const PAGE_DIR = path.join(SHARED_UI, 'layout_optimizer');
const ENGLISH = path.join(SHARED_UI, '..', 'core', 'i18n', 'data', 'locales', 'en.json');
const PAGE_URL = 'http://studio.test/ui/layout_optimizer/index.html';
const DATA_FILE = 'analysis_data.js';
const START_TIME = 1_000_000;

/** The layouts a page opens with unless a test asks for others. */
const LIBRARY = Object.freeze(['azerty', 'bepo', 'colemak', 'ergol', 'qwerty']);
/** A French text over the page's minimum, which every built-in corpus counts here. */
const TEXT =
	'Le chat dort sur le tapis rouge, la souris danse dans la cuisine. ' +
	'Un vieux garçon juge ce whisky blond qui fume, puis il part vers la forêt. ' +
	'Quand vient la nuit, les hiboux volent au-dessus du zoo et le jardin se tait.';

const scripts = new Map();
/** One compiled script, by its path from the page's folder. */
function scriptAt(source) {
	const own = ['web', 'common']
		.map((side) => path.join(PACKAGE, 'src', side, source))
		.find((file) => fs.existsSync(file));
	const file = own || path.join(PAGE_DIR, source);
	if (!scripts.has(file))
		scripts.set(file, new vm.Script(fs.readFileSync(file, 'utf8'), { filename: file }));
	return scripts.get(file);
}

const SOURCES = Array.from(
	fs
		.readFileSync(path.join(PACKAGE, 'src', 'web', 'index.html'), 'utf8')
		.matchAll(/<script src="([^"]+)"/g),
	(match) => match[1]
);

let allData = null;
const dataByLibrary = new Map();
/** The engine's data as JSON, its library cut to some layouts. */
function dataOf(source, library) {
	if (allData === null) {
		const context = vm.createContext({});
		scriptAt(source).runInContext(context);
		allData = vm.runInContext('LAYOUT_ANALYSIS_DATA', context);
	}
	const id = library.join();
	if (!dataByLibrary.has(id)) {
		const layouts = library.map((name) => {
			const found = allData.layouts.find((layout) => layout.id === name);
			if (!found) throw new Error(`the library has no ${name}`);
			return found;
		});
		dataByLibrary.set(id, JSON.stringify(Object.assign({}, allData, { layouts })));
	}
	return dataByLibrary.get(id);
}

let strings = null;
/** Every English key, its text the key and its placeholders. */
function catalogue() {
	if (strings === null) {
		strings = {};
		for (const [key, text] of Object.entries(JSON.parse(fs.readFileSync(ENGLISH, 'utf8')))) {
			const names = Array.from(new Set(String(text).match(/\{[a-z_]+\}/g) || [])).sort();
			strings[key] = [key, ...names.map((name) => `${name.slice(1, -1)}=${name}`)].join('|');
		}
		strings['_meta.locale'] = 'en';
	}
	return Object.assign({}, strings);
}

/** What the page says for a key, as the fixture's catalogue writes it. */
function said(key, values = {}) {
	const text = catalogue()[key];
	if (text === undefined) throw new Error(`no locale key ${key}`);
	return text.replace(/\{([a-z_]+)\}/g, (_, name) => {
		if (!(name in values)) throw new Error(`${key} needs ${name}`);
		return values[name];
	});
}

/** A value of the page's realm as one of the test's, for deepEqual. */
const plain = (value) => (value === undefined ? undefined : JSON.parse(JSON.stringify(value)));

/** A storage area; `blocked` makes every access throw, as refused site data does. */
class Storage {
	constructor(entries) {
		this.entries = new Map(Object.entries(entries || {}));
		this.blocked = false;
	}

	check() {
		if (this.blocked) throw new Error('storage is blocked');
	}

	getItem(key) {
		this.check();
		return this.entries.has(key) ? this.entries.get(key) : null;
	}

	setItem(key, value) {
		this.check();
		this.entries.set(key, String(value));
	}

	removeItem(key) {
		this.check();
		this.entries.delete(key);
	}

	/** The JSON kept under a key, or null. */
	json(key) {
		return this.entries.has(key) ? JSON.parse(this.entries.get(key)) : null;
	}
}

/** The clock and the timers of a page: they run when the test moves the time. */
class Clock {
	constructor() {
		this.now = START_TIME;
		this.timers = new Map();
		this.nextId = 1;
	}

	set(callback, delay) {
		const id = this.nextId++;
		this.timers.set(id, { id, at: this.now + (Number(delay) || 0), callback });
		return id;
	}

	clear(id) {
		this.timers.delete(id);
	}

	/** Runs every timer due within `ms`, in order, letting promises settle after each. */
	async advance(ms) {
		const end = this.now + ms;
		await settle();
		for (;;) {
			const due = [...this.timers.values()]
				.filter((timer) => timer.at <= end)
				.sort((a, b) => a.at - b.at || a.id - b.id)[0];
			if (!due) break;
			this.timers.delete(due.id);
			this.now = Math.max(this.now, due.at);
			due.callback();
			await settle();
		}
		this.now = end;
	}
}

/** Lets every promise already resolved run its handlers. */
const settle = () => new Promise((resolve) => setImmediate(resolve));

/**
 * Opens the page.
 * @param {object} [options]
 * @param {string[]} [options.library] - The library's layouts, LIBRARY by default.
 * @param {object} [options.host] - mount()'s host; `mount: false` mounts nothing.
 * @param {boolean} [options.mount]
 * @param {boolean} [options.reportHeight]
 * @param {object} [options.local] - localStorage's first entries (strings).
 * @param {object} [options.session] - sessionStorage's first entries (strings).
 * @param {boolean} [options.blocked] - Whether localStorage refuses every access.
 * @param {string} [options.search] - The page's query string.
 * @param {number} [options.threads] - navigator.hardwareConcurrency, 3 by default.
 * @param {boolean} [options.workers] - Whether workers start (page.workers
 *   records them, the test answers for them); without, the page runs the search.
 * @param {boolean} [options.framed] - Whether another window frames the page
 *   (page.posted: what it is told).
 * @param {boolean} [options.reducedMotion]
 * @param {function(object): void} [options.before] - Changes the window once the
 *   scripts before optimizer_page.js have run.
 * @returns {object} window, document, root, $ (an element by id), api (mount()'s
 *   answer), E, O, clock, local, session, workers, posted, logs, observers, frames.
 */
function openPage(options = {}) {
	const document = new Document();
	const clock = new Clock();
	const window = new Target();
	const logs = { error: [], warn: [] };
	const page = {
		document,
		clock,
		window,
		logs,
		workers: [],
		posted: [],
		observers: [],
		frames: []
	};
	page.local = new Storage(options.local);
	page.session = new Storage(options.session);
	page.local.blocked = Boolean(options.blocked);

	class PageDate extends Date {
		constructor(...parts) {
			super(...(parts.length ? parts : [clock.now]));
		}

		static now() {
			return clock.now;
		}
	}
	class PageWorker {
		constructor(url) {
			Object.assign(this, { url, sent: [], ended: 0 });
			page.workers.push(this);
		}

		postMessage(message) {
			this.sent.push(plain(message));
		}

		terminate() {
			this.ended += 1;
		}
	}
	class PageObserver {
		constructor(callback) {
			this.callback = callback;
			page.observers.push(this);
		}

		observe(node) {
			this.node = node;
		}

		disconnect() {
			this.node = null;
		}
	}
	// The keyboards watch their own drawing for a foreign edit, which no test makes.
	class PageMutations {
		observe() {}

		disconnect() {}

		takeRecords() {
			return [];
		}
	}
	class CustomEvent {
		constructor(type, init) {
			Object.assign(this, { type, bubbles: false, detail: null }, init);
		}
	}
	const location = new URL(PAGE_URL + (options.search || ''));
	Object.assign(window, {
		console: Object.assign({}, console, {
			error: (...parts) => logs.error.push(parts),
			warn: (...parts) => logs.warn.push(parts)
		}),
		// Stryker's instrumented sources read the active mutant here.
		process: { env: process.env },
		document,
		location: {
			href: location.href,
			origin: location.origin,
			search: location.search,
			pathname: location.pathname
		},
		navigator: { hardwareConcurrency: options.threads ?? 3, language: 'en', platform: 'Linux' },
		localStorage: page.local,
		sessionStorage: page.session,
		setTimeout: (callback, delay) => clock.set(callback, delay),
		clearTimeout: (id) => clock.clear(id),
		requestAnimationFrame: (callback) => page.frames.push(callback),
		cancelAnimationFrame: (id) => {
			if (id > 0) page.frames[id - 1] = null;
		},
		getComputedStyle: () => ({ letterSpacing: 'normal', getPropertyValue: () => '' }),
		matchMedia: (query) => ({
			matches: Boolean(options.reducedMotion) && query.includes('reduced-motion'),
			media: query,
			addEventListener() {},
			removeEventListener() {}
		}),
		fetch: (url) => Promise.reject(new Error(`no network: ${url}`)),
		CSS: { escape: (text) => String(text).replace(/[^\w-]/g, (c) => `\\${c}`) },
		Date: PageDate,
		ResizeObserver: PageObserver,
		MutationObserver: PageMutations,
		CustomEvent,
		Event: CustomEvent,
		performance: { now: () => clock.now },
		URL,
		URLSearchParams,
		TextEncoder,
		TextDecoder,
		_i18n_strings: catalogue()
	});
	if (options.workers) window.Worker = PageWorker;
	window.window = window;
	window.self = window;
	window.parent = options.framed
		? { postMessage: (message, origin) => page.posted.push({ message: plain(message), origin }) }
		: window;
	vm.createContext(window);

	document.readyState = 'loading';
	const load = (source) => {
		if (source.endsWith(DATA_FILE)) {
			const data = dataOf(source, options.library || LIBRARY);
			vm.runInContext(`var LAYOUT_ANALYSIS_DATA = ${data};`, window);
			return;
		}
		document.currentScript = { src: new URL(source, PAGE_URL).href };
		scriptAt(source).runInContext(window);
		document.currentScript = null;
	};
	for (const source of SOURCES) {
		if (source === 'optimizer_page.js') {
			page.E = vm.runInContext('LAYOUT_ANALYSIS', window);
			page.O = vm.runInContext('LAYOUT_OPTIMIZER', window);
			const tables = page.E.ngramsFromText(TEXT);
			const { corpora } = vm.runInContext('LAYOUT_ANALYSIS_DATA', window);
			window.LAYOUT_ANALYSIS_CORPORA = Object.fromEntries(
				corpora.map((corpus) => [corpus.id, tables])
			);
			if (options.before) options.before(window);
		}
		load(source);
	}
	document.readyState = 'complete';

	page.root = document.createElement('main');
	document.body.append(page.root);
	page.$ = (id) => {
		const node = page.root.querySelector(`#${id}`);
		if (!node) throw new Error(`the page has no #${id}`);
		return node;
	};
	if (options.mount !== false)
		page.api = window.LAYOUT_OPTIMIZER_PAGE.mount(page.root, {
			host: options.host,
			reportHeight: options.reportHeight
		});
	return page;
}

/** Fires an event a browser sends when the reader acts on a field. */
function fire(node, type, fields) {
	return node.dispatchEvent(Object.assign({ type, bubbles: true }, fields));
}

/** Types a value in a field, or picks it in a list, and says so to the page. */
function change(node, value) {
	if (typeof value === 'boolean') node.checked = value;
	else node.value = value;
	fire(node, 'input');
	fire(node, 'change');
}

module.exports = { LIBRARY, TEXT, change, fire, openPage, plain, said, settle };
