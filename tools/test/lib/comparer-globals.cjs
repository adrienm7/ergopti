// tools/test/lib/comparer-globals.cjs

/**
 * ==============================================================================
 * MODULE: Browser Globals of the Comparer's Tests
 * DESCRIPTION:
 * The globals a browser gives a page, over the small DOM: window events,
 * timers, message channels, observers, dialogs and object addresses. What the
 * page does with them is recorded on the page the test mounted last.
 * ==============================================================================
 */

'use strict';

const dom = require('./comparer-dom.cjs');

// The messages posted and not yet delivered: each is a turn the page gave up.
let undelivered = 0;

/** How many turns the page has given up and not yet taken back. */
const pendingMessages = () => undelivered;

/** Sets a global, over Node's own when it has one. */
const define = (name, value) =>
	Object.defineProperty(globalThis, name, { configurable: true, writable: true, value });

function defineWindow() {
	define('window', globalThis);
	define('self', globalThis);
	define('top', globalThis);
	define('parent', globalThis);
	const target = new dom.EventTarget();
	define('windowTarget', target);
	for (const method of ['addEventListener', 'removeEventListener', 'dispatchEvent'])
		define(method, (...args) => target[method](...args));
	define('invoke', (...args) => target.invoke(...args));
}

function defineChannel() {
	// Node's own channel builds its events on the global Event replaced below.
	define(
		'MessageChannel',
		class {
			constructor() {
				const port1 = { onmessage: null, closed: false, close: () => (port1.closed = true) };
				this.port1 = port1;
				this.port2 = {
					close() {},
					postMessage: (data) => {
						undelivered++;
						setImmediate(() => {
							undelivered--;
							if (!port1.closed && port1.onmessage) port1.onmessage({ data });
						});
					}
				};
			}
		}
	);
}

function defineBrowser(pageOf) {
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
		matches: Boolean(pageOf() && pageOf().media.has(query)),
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
		pageOf().confirms.push(message);
		return pageOf().confirmAnswer;
	});
	define('alert', (message) => pageOf().alerts.push(message));
	define('postMessage', (message, origin) => pageOf().posted.push({ message, origin }));
}

function defineObservers(pageOf) {
	// The observers report what a test hands them: nothing is laid out here.
	const observer = (kind) =>
		class {
			constructor(callback) {
				this.callback = callback;
				this.targets = new Set();
				pageOf().observers.push({ kind, observer: this });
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
}

function defineFiles(pageOf) {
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
		pageOf().blobs.push(blob);
		return `blob:test/${pageOf().blobs.length}`;
	};
	URL.revokeObjectURL = (url) => pageOf().revoked.push(url);
}

/**
 * Sets every global once.
 * @param {function(): object} pageOf - The page mounted last.
 */
function installGlobals(pageOf) {
	defineWindow();
	defineChannel();
	defineBrowser(pageOf);
	defineObservers(pageOf);
	defineFiles(pageOf);
}

module.exports = { define, installGlobals, pendingMessages };
