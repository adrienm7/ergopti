// packages/analysis/optimizer/tests/web/unit/support/page_window.js

/**
 * ==============================================================================
 * MODULE: Page Window
 * DESCRIPTION:
 * The window a page's scripts run in, held by the test: its clock and timers, its
 * storages, its workers, the window that frames it and what it writes on the
 * console. Nothing in it reaches a network.
 * ==============================================================================
 */

'use strict';

const vm = require('node:vm');
const { Target } = require('./dom_events.js');

const PAGE_URL = 'http://studio.test/ui/layout_optimizer/index.html';
const START_TIME = 1_000_000;

/** A value of the page's realm as one of the test's, for deepEqual. */
const plain = (value) => (value === undefined ? undefined : JSON.parse(JSON.stringify(value)));

// ============================
// ======= 1/ Time, storage ===
// ============================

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

// ============================
// ======= 2/ Browser parts ===
// ============================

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

/** The classes of the window that write what they are told on the page. */
function classesOf(page) {
	const { clock } = page;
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

	return { PageDate, PageWorker, PageObserver };
}

/** What the window knows of the reader's machine and of the page's address. */
function surroundings(options) {
	const { href, origin, search, pathname } = new URL(PAGE_URL + (options.search || ''));
	return {
		location: { href, origin, search, pathname },
		navigator: { hardwareConcurrency: options.threads ?? 3, language: 'en', platform: 'Linux' },
		getComputedStyle: () => ({ letterSpacing: 'normal', getPropertyValue: () => '' }),
		matchMedia: (query) => ({
			matches: Boolean(options.reducedMotion) && query.includes('reduced-motion'),
			media: query,
			addEventListener() {},
			removeEventListener() {}
		}),
		fetch: (url) => Promise.reject(new Error(`no network: ${url}`)),
		CSS: { escape: (text) => String(text).replace(/[^\w-]/g, (c) => `\\${c}`) }
	};
}

/**
 * The window of a page, as a context its scripts run in.
 * @param {document: object, clock: Clock, local: Storage, session: Storage, logs: object,
 *   workers: object[], posted: object[], observers: object[], frames: Function[]} page
 * @param {search?: string, threads?: number, workers?: boolean, framed?: boolean,
 *   reducedMotion?: boolean} options - openPage()'s.
 * @returns {object}
 */
function windowOf(page, options) {
	const { clock, frames, logs, posted } = page;
	const { PageDate, PageWorker, PageObserver } = classesOf(page);
	const window = Object.assign(new Target(), surroundings(options), {
		console: Object.assign({}, console, {
			error: (...parts) => logs.error.push(parts),
			warn: (...parts) => logs.warn.push(parts)
		}),
		// Stryker's instrumented sources read the active mutant here.
		process: { env: process.env },
		document: page.document,
		localStorage: page.local,
		sessionStorage: page.session,
		setTimeout: (callback, delay) => clock.set(callback, delay),
		clearTimeout: (id) => clock.clear(id),
		requestAnimationFrame: (callback) => frames.push(callback),
		cancelAnimationFrame: (id) => {
			if (id > 0) frames[id - 1] = null;
		},
		Date: PageDate,
		MessageChannel,
		ResizeObserver: PageObserver,
		MutationObserver: PageMutations,
		CustomEvent,
		Event: CustomEvent,
		performance: { now: () => clock.now },
		URL,
		URLSearchParams,
		TextEncoder,
		TextDecoder
	});
	if (options.workers) window.Worker = PageWorker;
	window.window = window;
	window.self = window;
	window.parent = options.framed
		? { postMessage: (message, origin) => posted.push({ message: plain(message), origin }) }
		: window;
	return vm.createContext(window);
}

module.exports = { Clock, PAGE_URL, Storage, plain, settle, windowOf };
