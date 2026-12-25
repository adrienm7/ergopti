// tools/test/mutation/tools/site-seo/lib/fake-browser.js

/**
 * ==============================================================================
 * MODULE: Site SEO Fake Browser
 * DESCRIPTION:
 * A browser whose page runs the budget's in-page callbacks in this process.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

/** Runs a callback with the page's window and performance as the globals. */
const runIn = (window, { paint, now }, callback) => {
	const saved = [globalThis.window, globalThis.performance];
	Object.defineProperty(globalThis, 'window', {
		value: window,
		configurable: true,
		writable: true
	});
	Object.defineProperty(globalThis, 'performance', {
		value: {
			now,
			getEntriesByName: (name) =>
				name === 'first-contentful-paint' && paint !== undefined ? [{ startTime: paint }] : []
		},
		configurable: true,
		writable: true
	});
	try {
		return callback();
	} finally {
		Object.defineProperty(globalThis, 'window', {
			value: saved[0],
			configurable: true,
			writable: true
		});
		Object.defineProperty(globalThis, 'performance', {
			value: saved[1],
			configurable: true,
			writable: true
		});
	}
};
/** The page and its DevTools session, replaying the requests of the plan. */
function fakePage(log, window, { requests, finished, paint, now }) {
	let onFinished;
	const cdp = {
		send: async (...args) => log.push(['send', ...args]),
		on: (name, handler) => {
			log.push(['on', name]);
			onFinished = handler;
		}
	};
	let router;
	const page = {
		route: async (pattern, handler) => {
			log.push(['route', pattern]);
			router = handler;
		},
		addInitScript: async (script) => log.push(['init', script]),
		goto: async (url, options) => {
			log.push(['goto', url, options]);
			for (const url of requests)
				router({
					request: () => ({ url: () => url }),
					continue: () => log.push(['continue', url]),
					abort: (reason) => log.push(['abort', url, reason])
				});
			for (const encodedDataLength of finished) onFinished({ encodedDataLength });
		},
		evaluate: async (callback) => runIn(window, { paint, now }, callback),
		waitForTimeout: async (ms) => log.push(['wait', ms])
	};
	return { page, cdp };
}

/**
 * A browser whose page runs the callbacks in this process.
 * @param {object} [plan] What the page answers.
 * @returns {{browser: object, log: unknown[][]}}
 */
function fakeBrowser({
	requests = [],
	finished = [],
	tasks = [],
	paint,
	lcp = 0,
	cls = 0,
	now = () => 1e9
} = {}) {
	const log = [];
	const window = { __siteSeoBudget: { lcp, cls, shifts: [], longTasks: tasks } };
	const { page, cdp } = fakePage(log, window, { requests, finished, paint, now });
	const browser = {
		newContext: async (options) => {
			log.push(['context', options]);
			return {
				newPage: async () => page,
				newCDPSession: async (given) => {
					assert.equal(given, page);
					return cdp;
				},
				close: async () => log.push(['closeContext'])
			};
		},
		close: async () => log.push(['closeBrowser'])
	};
	return { browser, log };
}

export { fakeBrowser };
