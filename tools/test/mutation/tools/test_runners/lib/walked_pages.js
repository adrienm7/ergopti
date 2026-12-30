// tools/test/mutation/tools/test_runners/lib/walked_pages.js

/**
 * ==============================================================================
 * MODULE: Pages Walked Without A Browser
 * DESCRIPTION:
 * Loads the screen reader walk with a reader, a browser and pages the test plays.
 * The functions the walk runs inside a page run here, on a small document whose
 * live regions the test writes.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';

import repoPaths from '../../../../../lib/repo-paths.cjs';
import { REPO, fakeConsole, fakeProcess, load, tool } from '../../lib/load-source.js';

export const SCRIPT = tool('test', 'screen-reader', 'run.cjs');
const BASELINE = path.join(REPO, tool('test', 'screen-reader', 'baseline.json'));
const EXTRA =
	'\nmodule.exports = { ...module.exports, main, walkTarget, liveTarget, nativeLiveRegion, openWindow, openPage };';

/**
 * A document whose regions tell their observer each change the test makes.
 * @returns {object} `window`, `document` and `MutationObserver` for the page's
 *   functions, and region() and change() for the test.
 */
export function smallDocument() {
	const regions = [];
	const observers = new Set();
	const selectors = [];
	const element = (id, { role = null, shown = true, inert = false, text = '' } = {}) => ({
		id,
		textContent: text,
		shown,
		inert,
		checkVisibility() {
			return this.shown;
		},
		closest(selector) {
			return selector === '[inert]' && this.inert ? this : null;
		},
		getAttribute: (name) => (name === 'role' ? role : null)
	});
	return {
		selectors,
		observers,
		window: {},
		document: {
			body: 'the body',
			querySelectorAll(selector) {
				selectors.push(selector);
				return regions;
			},
			getElementById: (id) => regions.find((one) => one.id === id)
		},
		MutationObserver: class {
			constructor(told) {
				this.told = told;
			}
			observe(target, options) {
				this.watched = [target, options];
				observers.add(this);
			}
			disconnect() {
				observers.delete(this);
			}
		},
		region(id, options) {
			regions.push(element(id, options));
			return regions.at(-1);
		},
		/** Changes some regions at once, then tells the observers. */
		change(...edits) {
			for (const [region, values] of edits) Object.assign(region, values);
			for (const { told } of observers) told();
		}
	};
}

/**
 * A page with a snapshot, some frames and the controls its Tab stops reach. A still
 * one runs none of the functions it is given.
 */
export function smallPage({
	snapshot = '',
	frames = [],
	controls = [],
	dom = smallDocument(),
	still = false
} = {}) {
	const own = { locator: () => ({ ariaSnapshot: async () => snapshot }) };
	const page = {
		dom,
		controls: [...controls],
		mainFrame: () => own,
		frames: () => [
			own,
			...frames.map((text) => ({
				locator: (name) => ({ ariaSnapshot: async () => (name === 'body' ? text : '') })
			}))
		],
		locator: (name) => ({
			ariaSnapshot: async () => (name === 'body' ? snapshot : ''),
			first: () => ({ waitFor: async (state) => page.waited.push([name, state]) })
		}),
		evaluate: async (job, given) => (still ? undefined : job(given)),
		waited: [],
		scripts: [],
		addInitScript: async (...given) => page.scripts.push(given),
		goto: async (...given) => {
			page.went = given;
		}
	};
	return page;
}

/** A reader that says what the test gives it, and records what it was asked. */
export function smallReader(more = {}) {
	const asked = [];
	const take = (name) => async () => {
		asked.push(name);
		const said = reader.says[name];
		return (Array.isArray(said) ? said.shift() : said?.()) ?? [];
	};
	const reader = {
		name: 'orca',
		landmarks: true,
		liveUnheard: false,
		asked,
		says: {},
		start: async () => asked.push('start'),
		stop: async () => asked.push('stop'),
		toContent: async () => asked.push('top'),
		nextHeading: take('heading'),
		nextLandmark: take('landmark'),
		tab: take('tab'),
		async during(action) {
			await action({ settle: async () => {} });
			return reader.says.live?.() ?? [];
		},
		...more
	};
	return reader;
}

/** A browser whose contexts hold the pages the test gives. */
function smallBrowser(pageOf, events) {
	const contexts = [];
	const browser = {
		contexts,
		closed: 0,
		async newContext(options) {
			const routed = [];
			const context = {
				options,
				routed,
				closed: 0,
				timeout: null,
				setDefaultTimeout: (ms) => (context.timeout = ms),
				route: async (...given) => routed.push(given),
				newPage: async () => (context.page = await pageOf(context, contexts.length)),
				close: async () => (context.closed += 1)
			};
			contexts.push(context);
			return context;
		},
		close: async () => {
			browser.closed += 1;
			events.push('browser closed');
		}
	};
	return browser;
}

/** A server that says where it listens and when it closes. */
const smallServer = (name, port, { served, events }, { answer, refused } = {}) => {
	const waits = {};
	return {
		address: () => ({ port }),
		close: () => events.push(`${name} closed`),
		once: (event, told) => (waits[event] = told),
		listen: (asked, address, ready) => {
			served.push([name, asked, address]);
			answer?.('a request', 'a response');
			if (refused) waits.error(refused);
			else ready();
		}
	};
};

/** The files the walk reads, but for its baseline and the size of the windows. */
function filesWith(book, written, manifest) {
	const isBook = (name) => String(name) === BASELINE;
	return {
		...fs,
		existsSync: (name) => (isBook(name) ? book.rows !== null : fs.existsSync(name)),
		readFileSync(name, ...rest) {
			if (isBook(name)) return JSON.stringify(book.rows);
			if (manifest && String(name).endsWith('apps.manifest.json')) return JSON.stringify(manifest);
			return fs.readFileSync(name, ...rest);
		},
		writeFileSync(name, text) {
			if (isBook(name)) book.rows = JSON.parse(text);
			written.set(name, text);
		}
	};
}

/** What the walk requires beside its files, each told to the test. */
function modulesOf({ reader, windows, routes, spawn, browserError, siteError, browser, told }) {
	const engine = (name) => ({
		launch: async (options) => {
			told.events.push('launch');
			told.launches.push([name, options]);
			if (browserError) throw browserError;
			return browser;
		}
	});
	const shared = repoPaths.abs('ergoptia.shared');
	return {
		http: {
			createServer: (answer) => smallServer('site', 7002, told, { answer, refused: siteError })
		},
		child_process: { spawn },
		playwright: { chromium: engine('chromium'), firefox: engine('firefox') },
		'./readers.cjs': {
			openReader: (name) => ({
				reader: Object.assign(reader, { name }),
				browser: name === 'orca' ? 'firefox' : 'chromium'
			}),
			focusedControl: async (page) => page.controls.shift() ?? null
		},
		'../lib/app-window-host.cjs': {
			APP_FOLDER: path.basename(path.dirname(shared)),
			APP_SERVE_ROOT: path.dirname(path.dirname(shared)),
			serveStatic: async (...given) => {
				told.served.push(['static', ...given]);
				return smallServer('static', 7001, told);
			},
			installFakeHost: 'the fake host'
		},
		'../browser/app-windows-fixtures.cjs': { WINDOWS: windows },
		'../browser/site-artifact-smoke.playwright.cjs': {
			serveRequest: (...given) => told.served.push(['request', ...given])
		},
		'../../ci/release/site-artifact.cjs': { SITE_ROUTES: routes }
	};
}

/**
 * Loads the walk.
 * @param {object} options
 * @param {object} [options.reader] A smallReader().
 * @param {function(object): object} [options.pageOf] The page of a new context.
 * @param {object[]} [options.windows] The app windows of the fixtures.
 * @param {Record<string, string[]>|null} [options.baseline] The committed rows.
 * @param {string[]} [options.routes] The routes of the built site.
 */
export function walk({
	reader = smallReader(),
	pageOf = () => smallPage(),
	windows = [],
	baseline = {},
	routes = [],
	platform = 'linux',
	...more
} = {}) {
	const { dom, manifest, spawn, browserError, siteError, main, now } = more;
	const told = { launches: [], served: [], events: [] };
	const written = new Map();
	const book = { rows: baseline };
	const browser = smallBrowser(pageOf, told.events);
	const console_ = fakeConsole();
	const process_ = fakeProcess({ platform, ...more.process });
	const { start } = reader;
	reader.start = async () => {
		told.events.push('reader started');
		await start();
	};
	const { exports } = load(SCRIPT, {
		extra: EXTRA,
		main,
		process: process_,
		console: console_,
		globals: {
			...(dom && {
				window: dom.window,
				document: dom.document,
				MutationObserver: dom.MutationObserver
			}),
			...(now && { Date: { now } })
		},
		fakes: {
			fs: filesWith(book, written, manifest),
			...modulesOf({ reader, windows, routes, spawn, browserError, siteError, browser, told })
		}
	});
	return {
		...{ ...exports, ...told, reader, browser, contexts: browser.contexts, written },
		...{ console: console_, process: process_, baseline: () => book.rows }
	};
}
