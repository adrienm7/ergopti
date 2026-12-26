// tools/test/lib/mutation-layout-editor-env.cjs

/**
 * ==============================================================================
 * MODULE: Browser Stand-in of the Layout Editor Page Tests
 * DESCRIPTION:
 * The globals one editor page runs on, built afresh for each page over the
 * small DOM of comparer-dom.cjs: a virtual clock with its timers, web storage,
 * the clipboard, the native dialogs, object addresses, the files the site
 * serves and the observers. Everything a page does with them is recorded on the
 * object returned, and each refusal a test asks for is a field of it.
 *
 * FEATURES & RATIONALE:
 * 1. One context per page: two pages of a test share nothing but what the test
 *    hands over (storage, database).
 * 2. Time moves only when a test says so, so no assertion races a timer.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { webcrypto } = require('node:crypto');
const { REPO_ROOT, shared } = require('../../lib/paths.cjs');
const { rel } = require('../../lib/repo-paths.cjs');
const dom = require('./comparer-dom.cjs');
const { fakeIndexedDb } = require('./editor-mutation-workspace-indexeddb.cjs');

const ORIGIN = 'https://ergopti.test';
const PAGE_URL = `${ORIGIN}/dev/drivers/_shared/ui/layout_editor/index.html`;
// The folders the site serves outside _shared, by the address standalone.js asks.
const SERVED = [
	['/dev/layouts/registry/', `${rel('layouts.registry')}/`],
	['/dev/ergopti/linux/xkb_generation/data/', `${rel('ergopti.linux.xkb_generation', 'data')}/`]
];
const fileCache = new Map();

// ====================================
// ======= 1/ Dialogs of the DOM ======
// ====================================

// comparer-dom has no modal dialog; the editor's paste box is one.
Object.assign(dom.Element.prototype, {
	showModal() {
		this.setAttribute('open', '');
	},
	close() {
		if (!this.hasAttribute('open')) return;
		this.removeAttribute('open');
		this.dispatchEvent(new dom.Event('close'));
	}
});

// ================================
// ======= 2/ Clock and storage ===
// ================================

/** A virtual clock: timers wait until runDue reaches them. */
function createClock(start) {
	const clock = { now: start, timers: new Map(), next: 1 };
	clock.set = (fn, delay, args, every) => {
		const id = clock.next++;
		const wait = Math.max(0, Number(delay) || 0);
		clock.timers.set(id, { id, fn, args, due: clock.now + wait, every: every ? wait || 1 : 0 });
		return id;
	};
	clock.clear = (id) => clock.timers.delete(id);
	/** The earliest timer due at or before a time, or null. */
	clock.nextDue = (until) => {
		let found = null;
		for (const timer of clock.timers.values())
			if (timer.due <= until && (!found || timer.due < found.due)) found = timer;
		return found;
	};
	clock.run = (timer) => {
		clock.now = Math.max(clock.now, timer.due);
		if (timer.every) timer.due += timer.every;
		else clock.timers.delete(timer.id);
		timer.fn(...timer.args);
	};
	return clock;
}

// The analysis panel's remembered choices (analysis_panel.js).
const PANEL_KEY = 'ergopti.layout_analysis.panel.v1';

/**
 * The page's localStorage: another page's shared as it is, else these entries,
 * the analysis panel folded unless the test asks for its analysis.
 */
function localStorageOf(options) {
	if (options.storage && options.storage.items) return options.storage;
	const panel = options.analysis ? {} : { [PANEL_KEY]: '{"open":false}' };
	return createStorage({ ...panel, ...options.storage });
}

/**
 * Web storage. `full` refuses writes, `closed` refuses everything, as a private
 * window does.
 * @param {Object<string, string>} [entries] - What it holds at the start.
 */
function createStorage(entries) {
	const items = new Map(Object.entries(entries || {}));
	const box = { full: false, closed: false, items };
	/** Throws what the browser throws when the test asks for a refusal. */
	const refuse = (refused, message) => {
		if (refused) throw new Error(message);
	};
	box.getItem = (key) => {
		refuse(box.closed, 'storage unavailable');
		return items.has(key) ? items.get(key) : null;
	};
	box.setItem = (key, value) => {
		refuse(box.closed || box.full, 'storage refused');
		items.set(key, String(value));
	};
	box.removeItem = (key) => {
		refuse(box.closed, 'storage unavailable');
		items.delete(key);
	};
	return box;
}

// ==================================
// ======= 3/ Served files ==========
// ==================================

/** The repository file an address of the site names, or null. */
function servedFile(address) {
	const name = decodeURIComponent(address.pathname);
	for (const [prefix, folder] of SERVED)
		if (name.startsWith(prefix)) return path.join(REPO_ROOT, folder, name.slice(prefix.length));
	const at = name.indexOf('/_shared/');
	return at < 0 ? null : shared(...name.slice(at + '/_shared/'.length).split('/'));
}

function readServed(file) {
	if (!fileCache.has(file))
		fileCache.set(
			file,
			fs.existsSync(file) && fs.statSync(file).isFile() ? fs.readFileSync(file) : null
		);
	return fileCache.get(file);
}

/** fetch over the repository; `env.failFetch` (RegExp or function) refuses an address. */
function createFetch(env) {
	return async (input) => {
		const address = new URL(String(input), PAGE_URL);
		env.fetched.push(address.href);
		const refuse = env.failFetch;
		if (refuse && (typeof refuse === 'function' ? refuse(address.href) : refuse.test(address.href)))
			throw new TypeError(`fetch refused: ${address.href}`);
		const file = servedFile(address);
		const bytes = file && readServed(file);
		return new Response(bytes ? new Uint8Array(bytes) : null, { status: bytes ? 200 : 404 });
	};
}

// ================================
// ======= 4/ The globals =========
// ================================

/** The window's events, over one event target the document bubbles to. */
function windowEvents() {
	const target = new dom.EventTarget();
	const api = { defaultView: target };
	for (const method of ['addEventListener', 'removeEventListener', 'dispatchEvent'])
		api[method] = (...args) => target[method](...args);
	return { target, api };
}

/** confirm, prompt, alert and print: recorded, answered from `env.answers`. */
function dialogs(env) {
	const ask = (kind, message, fallback) => {
		env.dialogs.push({ kind, message: String(message) });
		return env.answers[kind].length ? env.answers[kind].shift() : fallback;
	};
	return {
		confirm: (message) => ask('confirm', message, true),
		prompt: (message) => ask('prompt', message, null),
		alert: (message) => void ask('alert', message),
		print: () => env.prints++
	};
}

/** navigator.clipboard, by `env.clipboardMode`: 'ok', 'refuse' or 'none'. */
function navigatorOf(env) {
	const navigator = {
		language: 'en',
		userAgent: 'node-test',
		platform: 'Linux x86_64',
		storage: { persist: async () => env.persistGranted }
	};
	Object.defineProperty(navigator, 'clipboard', {
		get: () =>
			env.clipboardMode === 'none'
				? undefined
				: {
						writeText: async (text) => {
							if (env.clipboardMode === 'refuse') throw new Error('clipboard refused');
							env.clipboard = String(text);
						}
					}
	});
	return navigator;
}

/** URL whose object addresses keep their blob, revoked or not. */
function urlOf(env) {
	return class extends URL {
		static createObjectURL(blob) {
			env.blobs.push(blob);
			return `blob:test/${env.blobs.length}`;
		}
		static revokeObjectURL(address) {
			env.revoked.push(address);
		}
	};
}

/** MessageChannel over real turns, counted so settling can wait for them. */
function channelOf(env) {
	return class {
		constructor() {
			const port1 = { onmessage: null, closed: false, close: () => (port1.closed = true) };
			this.port1 = port1;
			this.port2 = {
				close() {},
				postMessage: (data) => {
					env.pending++;
					setImmediate(() => {
						env.pending--;
						if (!port1.closed && port1.onmessage) port1.onmessage({ data });
					});
				}
			};
		}
	};
}

/** ResizeObserver and its kind: a test calls env.observers[i].callback itself. */
function observerOf(env, kind) {
	return class {
		constructor(callback) {
			env.observers.push({ kind, callback, targets: new Set() });
			this.record = env.observers[env.observers.length - 1];
		}
		observe(element) {
			this.record.targets.add(element);
		}
		unobserve(element) {
			this.record.targets.delete(element);
		}
		disconnect() {
			this.record.targets.clear();
		}
		takeRecords() {
			return [];
		}
	};
}

function browserGlobals(env) {
	const { clock } = env;
	const later = (fn) => clock.set(fn, 0, [{ didTimeout: false, timeRemaining: () => 50 }]);
	return {
		setTimeout: (fn, delay, ...args) => clock.set(fn, delay, args, false),
		setInterval: (fn, delay, ...args) => clock.set(fn, delay, args, true),
		clearTimeout: clock.clear,
		clearInterval: clock.clear,
		requestAnimationFrame: (fn) => clock.set(fn, 0, [clock.now]),
		cancelAnimationFrame: clock.clear,
		requestIdleCallback: later,
		cancelIdleCallback: clock.clear,
		queueMicrotask,
		performance: { now: () => clock.now },
		matchMedia: (query) => ({
			media: query,
			matches: env.media.has(query),
			addEventListener() {},
			removeEventListener() {},
			addListener() {},
			removeListener() {}
		}),
		getComputedStyle: (element) => element.style,
		scrollTo() {},
		scrollBy() {},
		scrollX: 0,
		scrollY: 0,
		innerWidth: 1280,
		innerHeight: 800,
		devicePixelRatio: 1,
		MessageChannel: channelOf(env),
		ResizeObserver: observerOf(env, 'resize'),
		IntersectionObserver: observerOf(env, 'intersection'),
		MutationObserver: observerOf(env, 'mutation'),
		console: Object.fromEntries(
			['log', 'info', 'warn', 'error', 'debug'].map((level) => [
				level,
				(...args) => env.console.push({ level, text: args.map(String).join(' ') })
			])
		)
	};
}

/** The DOM classes, web APIs and data globals a page script names. */
function platformGlobals(env) {
	return {
		Event: dom.Event,
		CustomEvent: dom.CustomEvent,
		Node: Object.getPrototypeOf(Object.getPrototypeOf(dom.Element)),
		Element: dom.Element,
		HTMLElement: dom.Element,
		// fengari-web (the XKB and KLC downloads) asks what kind of document it is in.
		HTMLDocument: dom.Document,
		CSS: { escape: (value) => String(value).replace(/[^\w\-\u0080-\uffff]/g, (c) => `\\${c}`) },
		TextDecoder,
		Blob,
		Response,
		CompressionStream,
		DecompressionStream,
		URL: urlOf(env),
		URLSearchParams,
		atob,
		btoa,
		crypto: webcrypto,
		fetch: createFetch(env)
	};
}

/**
 * The recorded state of one page's browser and its globals.
 * @param {object} options - boot's options (see mutation-layout-editor-page.cjs).
 * @returns {{env: object, globals: object}}
 */
function createEnvironment(options) {
	const env = {
		clock: createClock(options.now ?? Date.parse('2026-01-15T12:00:00Z')),
		pending: 0,
		dialogs: [],
		answers: { confirm: [], prompt: [], alert: [] },
		prints: 0,
		clipboard: null,
		clipboardMode: options.clipboard || 'ok',
		persistGranted: options.persist !== false,
		blobs: [],
		revoked: [],
		fetched: [],
		failFetch: options.failFetch || null,
		observers: [],
		console: [],
		posted: [],
		media: new Set(options.media || []),
		storage: localStorageOf(options),
		session: createStorage(options.sessionStorage),
		database: options.database || fakeIndexedDb()
	};
	const events = windowEvents();
	env.windowTarget = events.target;
	const address = new URL(PAGE_URL + (options.search || '') + (options.hash || ''));
	const location = {
		href: address.href,
		origin: address.origin,
		pathname: address.pathname,
		search: address.search,
		hash: address.hash,
		protocol: address.protocol,
		host: address.host,
		reload() {},
		toString: () => address.href
	};
	const globals = {
		...browserGlobals(env),
		...platformGlobals(env),
		...dialogs(env),
		...events.api,
		location,
		navigator: navigatorOf(env),
		localStorage: env.storage,
		sessionStorage: env.session,
		indexedDB: options.indexedDB === false ? undefined : env.database.indexedDB,
		postMessage: (message, origin) => env.posted.push({ message, origin })
	};
	return { env, globals };
}

module.exports = { createEnvironment, createStorage, fakeIndexedDb, servedFile, PAGE_URL };
