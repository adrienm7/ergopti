// tools/test/lib/comparer-mount.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer Mounted Under Node
 * DESCRIPTION:
 * Loads the Comparer's page as index.html does, its own scripts in its own
 * order, against the small DOM of comparer-dom.cjs, so a test reads and drives
 * the page as a reader would: by its ids, its buttons and its fields.
 *
 * FEATURES & RATIONALE:
 * 1. The scripts run in this process's global scope, as classic scripts of one
 *    page do, and are read from the mounted tree the page is served from.
 * 2. One process holds one page at a time: mount() builds a new document and a
 *    new Comparer, with its own saved conveniences, link and host.
 * 3. A mount ticks three layouts, not the whole library, unless the test says
 *    otherwise: the page's behaviour, not the library's size, is under test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const { fillCatalogue } = require('../../lib/products.cjs');
const dom = require('./comparer-dom.cjs');

const PAGE_DIR = shared('ui', 'layout_analysis');
const LOCALES_DIR = shared('core', 'i18n', 'data', 'locales');
const PAGE_SCRIPT = path.join(PAGE_DIR, 'comparer_page.js');
const SCRIPTS = [
	...fs.readFileSync(path.join(PAGE_DIR, 'index.html'), 'utf8').matchAll(/<script src="([^"]+)"/g)
].map((match) => path.join(PAGE_DIR, match[1]));
// Turns of the event loop a comparison may take before a test calls it stuck.
const SETTLE_TURNS = 4000;

// A text of every letter, digits and accents, long enough for bigrams and trigrams.
const SAMPLE =
	'The quick brown fox jumps over the lazy dog. Sphinx of black quartz, judge my vow! ' +
	'Voix ambiguë d’un cœur qui, au zéphyr, préfère les jattes de kiwis (1234567890). ';

/** Web storage, with the refusals a test asks for. */
function storage() {
	const items = new Map();
	const box = {
		full: false,
		closed: false,
		getItem(key) {
			if (box.closed) throw new Error('storage unavailable');
			return items.has(key) ? items.get(key) : null;
		},
		setItem(key, value) {
			if (box.closed || box.full) throw new Error('storage refused');
			items.set(key, String(value));
		},
		removeItem(key) {
			if (box.closed) throw new Error('storage unavailable');
			items.delete(key);
		},
		clear() {
			items.clear();
		},
		get length() {
			return items.size;
		},
		key: (i) => Array.from(items.keys())[i] ?? null
	};
	return box;
}

/** A location a test reads: an assigned href is kept, nothing navigates. */
function locationOf(search, hash) {
	const url = new URL(`https://ergopti.test/studio/comparer/index.html${search}${hash}`);
	const navigations = [];
	return {
		search: url.search,
		hash: url.hash,
		origin: url.origin,
		pathname: url.pathname,
		host: url.host,
		protocol: url.protocol,
		navigations,
		get href() {
			return url.href;
		},
		set href(value) {
			navigations.push(String(value));
		},
		assign: (value) => navigations.push(String(value)),
		replace: (value) => navigations.push(String(value)),
		toString: () => url.href
	};
}

const define = (name, value) =>
	Object.defineProperty(globalThis, name, { configurable: true, writable: true, value });

const nextTurn = () => new Promise((resolve) => setImmediate(resolve));

/** The strings of a locale, the product names filled. */
function strings(locale) {
	return fillCatalogue(
		JSON.parse(fs.readFileSync(path.join(LOCALES_DIR, `${locale}.json`), 'utf8'))
	);
}

// The address the page is served from, as its scripts read their own.
const PAGE_URL = 'https://ergopti.test/studio/_shared/ui/layout_analysis/';

/** Runs a script of the page in the global scope, under its own path. */
function run(file) {
	const address = new URL(path.relative(PAGE_DIR, file).split(path.sep).join('/'), PAGE_URL);
	if (current) current.document.currentScript = { src: address.href };
	vm.runInThisContext(fs.readFileSync(file, 'utf8'), { filename: file });
	if (current) current.document.currentScript = null;
}

let loaded = false;
// What the current page holds; replaced by each mount.
let current = null;

/** Sets the globals a browser gives a page. */
function installGlobals() {
	define('window', globalThis);
	define('self', globalThis);
	define('top', globalThis);
	define('parent', globalThis);
	const target = new dom.EventTarget();
	define('windowTarget', target);
	for (const method of ['addEventListener', 'removeEventListener', 'dispatchEvent'])
		define(method, (...args) => target[method](...args));
	define('invoke', (...args) => target.invoke(...args));
	// Node's own channel builds its events on the global Event replaced below.
	define(
		'MessageChannel',
		class {
			constructor() {
				const port1 = { onmessage: null, closed: false, close: () => (port1.closed = true) };
				this.port1 = port1;
				this.port2 = {
					close() {},
					postMessage: (data) =>
						setImmediate(() => {
							if (!port1.closed && port1.onmessage) port1.onmessage({ data });
						})
				};
			}
		}
	);
	define('Event', dom.Event);
	define('CustomEvent', dom.CustomEvent);
	define('Node', dom.Element);
	define('Element', dom.Element);
	define('HTMLElement', dom.Element);
	define('CSS', {
		escape: (value) => String(value).replace(/[^\w\-\u0080-\uffff]/g, (c) => `\\${c}`)
	});
	define('getComputedStyle', (element) => element.style);
	define('matchMedia', (query) => ({
		matches: Boolean(current && current.media.has(query)),
		media: query,
		addEventListener() {},
		removeEventListener() {},
		addListener() {},
		removeListener() {}
	}));
	define('requestAnimationFrame', (callback) => setImmediate(() => callback(performance.now())));
	define('cancelAnimationFrame', (id) => clearImmediate(id));
	define('requestIdleCallback', (callback) =>
		setImmediate(() => callback({ didTimeout: false, timeRemaining: () => 50 }))
	);
	define('scrollTo', () => {});
	define('scrollBy', () => {});
	define('scrollX', 0);
	define('scrollY', 0);
	define('innerWidth', 1280);
	define('innerHeight', 800);
	define('devicePixelRatio', 1);
	define('confirm', (message) => {
		current.confirms.push(message);
		return current.confirmAnswer;
	});
	define('alert', (message) => current.alerts.push(message));
	define('postMessage', (message, origin) => current.posted.push({ message, origin }));
	// The observers report what a test hands them: nothing is laid out here.
	const observer = (kind) =>
		class {
			constructor(callback) {
				this.callback = callback;
				this.targets = new Set();
				current.observers.push({ kind, observer: this });
			}
			observe(element) {
				this.targets.add(element);
			}
			unobserve(element) {
				this.targets.delete(element);
			}
			disconnect() {
				this.targets.clear();
			}
			takeRecords() {
				return [];
			}
		};
	for (const kind of ['ResizeObserver', 'IntersectionObserver', 'MutationObserver'])
		define(kind, observer(kind));
	define(
		'DOMParser',
		class {
			parseFromString(text) {
				const document = new dom.Document();
				document.body.append(...dom.parse(document, String(text)));
				document.documentElement = document.body.firstElementChild || document.documentElement;
				return document;
			}
		}
	);
	define(
		'XMLSerializer',
		class {
			serializeToString(node) {
				return dom.serialize(node);
			}
		}
	);
	URL.createObjectURL = (blob) => {
		current.blobs.push(blob);
		return `blob:test/${current.blobs.length}`;
	};
	URL.revokeObjectURL = (url) => current.revoked.push(url);
}

/** A script the page adds to its head (a built-in corpus) runs, then loads. */
function loadScript(node) {
	if (node.localName !== 'script' || !node.getAttribute('src')) return;
	const address = new URL(node.getAttribute('src'), PAGE_URL);
	const file = path.join(
		PAGE_DIR,
		path.posix.relative(new URL(PAGE_URL).pathname, address.pathname)
	);
	current.pending++;
	setImmediate(() => {
		let type = 'load';
		if (current.failScripts.has(path.basename(file)) || !fs.existsSync(file)) type = 'error';
		else run(file);
		current.pending--;
		node.dispatchEvent(new dom.Event(type));
	});
}

/** A new page: its document, its storages and what the test records of it. */
function newPage(options) {
	const document = new dom.Document();
	document.defaultView = windowTarget;
	document.boxWidth = options.width === undefined ? 800 : options.width;
	const page = {
		document,
		window: globalThis,
		localStorage: storage(),
		sessionStorage: storage(),
		location: locationOf(options.search || '', options.hash || ''),
		clipboard: [],
		posted: [],
		observers: [],
		blobs: [],
		revoked: [],
		confirms: [],
		alerts: [],
		confirmAnswer: true,
		media: new Set(),
		failScripts: new Set(),
		warnings: [],
		pending: 0
	};
	current = page;
	windowTarget.listeners.clear();
	define('document', document);
	define('localStorage', page.localStorage);
	define('sessionStorage', page.sessionStorage);
	define('location', page.location);
	define('navigator', {
		language: options.locale || 'en',
		languages: [options.locale || 'en'],
		userAgent: 'comparer-test',
		platform: 'Linux x86_64',
		clipboard: {
			writeText: (text) => {
				page.clipboard.push(text);
				return Promise.resolve();
			}
		}
	});
	document.onInsert = loadScript;
	return page;
}

/**
 * Loads the page's scripts once, all but the page script, which each mount runs.
 */
function loadShared() {
	if (loaded) return;
	for (const file of SCRIPTS) if (file !== PAGE_SCRIPT) run(file);
	loaded = true;
}

/** The names the page's scripts declare (LAYOUT_ANALYSIS is a const, not a property). */
const read = (name) => vm.runInThisContext(name);

/** The key the page saves its conveniences under, shared with the other Studio pages. */
const storageKey = () => read('window.LAYOUT_ANALYSIS_FILES.SETTINGS_KEY');

/**
 * A host corpus of a text, its tables as the page builds them.
 * @param {string} id
 * @param {string} [text]
 */
function corpusOf(id, text) {
	const E = read('LAYOUT_ANALYSIS');
	const source = text === undefined ? SAMPLE.repeat(4) : text;
	const tables = E.ngramsFromText(source);
	tables.words = E.wordsFromText(source);
	return { id, title: `Corpus ${id}`, tables };
}

/** The ids of the first library layouts of the ISO board. */
function someLayouts(count) {
	const E = read('LAYOUT_ANALYSIS');
	return E.libraryLayouts()
		.filter((layout) => layout.geometry === '' || layout.geometry === 'iso')
		.slice(0, count)
		.map((layout) => layout.id);
}

/**
 * Mounts a new Comparer and waits for its first comparison.
 * @param {object} [options]
 * @param {object|null} [options.saved] - The conveniences saved by an earlier
 *   visit, over three ticked layouts and the host corpus 'sample'.
 * @param {object} [options.host] - The LAYOUT_ANALYSIS_HOST contract; a corpus
 *   'sample' when it brings none (null: the site, no host at all).
 * @param {string} [options.search] - The link's query (« ?tab=table »).
 * @param {string} [options.hash] - The link's fragment.
 * @param {string} [options.locale] - The page's strings ('en').
 * @param {number} [options.width] - The width of every shown box in px (800);
 *   0 lays nothing out, and no answer is drawn.
 * @param {function(object): void} [options.before] - Runs on the new page
 *   before the Comparer mounts (storages, media queries).
 * @param {boolean} [options.autostart] - Loads the site's standalone page: its
 *   <main id="layout-analysis">, which the page script mounts into by itself.
 * @returns {Promise<object>} The page, with its helpers.
 */
async function mount(options = {}) {
	const first = !loaded;
	if (first) installGlobals();
	const page = newPage(options);
	define('_i18n_strings', strings(options.locale || 'en'));
	loadShared();
	// The fingering editor and the score settings keep module state: none is saved.
	const host = options.host === null ? undefined : { ...(options.host || {}) };
	if (host && !host.corpora) host.corpora = [corpusOf('sample')];
	define('LAYOUT_ANALYSIS_HOST', host);
	if (options.saved !== null) {
		const saved = {
			selected: someLayouts(3),
			selectionChosen: true,
			...(options.saved || {})
		};
		page.localStorage.setItem(storageKey(), JSON.stringify(saved));
	}
	const root = page.document.createElement('main');
	root.id = options.autostart ? 'layout-analysis' : 'comparer-test-root';
	page.document.body.append(root);
	page.root = root;
	if (options.before) options.before(page);
	const warn = console.warn;
	console.warn = (...args) => page.warnings.push(args.join(' '));
	page.restoreConsole = () => (console.warn = warn);
	run(PAGE_SCRIPT);
	page.api = window.LAYOUT_ANALYSIS_COMPARER;
	page.comparer = options.autostart ? page.api : page.api.mount(root, options.mountOptions || {});
	Object.assign(page, helpers(page));
	await page.settle();
	return page;
}

/** What a test does on a mounted page. */
function helpers(page) {
	const $ = (id) => {
		const element = page.document.getElementById(id);
		assert.ok(element, `the page has no #${id}`);
		return element;
	};
	const all = (selector) => page.document.querySelectorAll(selector);
	const one = (selector) => {
		const element = page.document.querySelector(selector);
		assert.ok(element, `the page has no ${selector}`);
		return element;
	};
	const settle = async () => {
		for (let turn = 0; turn < SETTLE_TURNS; turn++) {
			await nextTurn();
			const results = page.document.getElementById('la-results');
			if (page.pending === 0 && (!results || results.getAttribute('aria-busy') !== 'true')) {
				// Two quiet turns: a resolved promise may start more work.
				await nextTurn();
				if (page.pending === 0 && (!results || results.getAttribute('aria-busy') !== 'true'))
					return;
			}
		}
		throw new Error('the page never settled');
	};
	return {
		$,
		one,
		all,
		settle,
		text: (id) => $(id).textContent,
		/** Clicks the element (or the id) and waits for the page. */
		async press(target) {
			(typeof target === 'string' ? $(target) : target).click();
			await settle();
		},
		/** Chooses a value in a list or a field, as a reader does, and waits. */
		async choose(target, value) {
			const element = typeof target === 'string' ? $(target) : target;
			element.value = value;
			element.dispatchEvent(new dom.Event('input', { bubbles: true }));
			element.dispatchEvent(new dom.Event('change', { bubbles: true }));
			await settle();
		},
		/** Fires an event on an element and waits. */
		async fire(target, type, init) {
			const element = typeof target === 'string' ? $(target) : target;
			element.dispatchEvent(new dom.Event(type, { bubbles: true, cancelable: true, ...init }));
			await settle();
		},
		/** Shows a view through its tab, as a reader does. */
		async openView(view) {
			const tab = $(`view_${view}`).getAttribute('data-tab');
			$(`la-group-${tab}`).click();
			$(`la-tab-${view}`).click();
			await settle();
		},
		/** What the page saved. */
		saved: () => JSON.parse(page.localStorage.getItem(storageKey()))
	};
}

module.exports = { mount, corpusOf, someLayouts, strings, read, SAMPLE, PAGE_DIR, dom };
