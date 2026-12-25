// tools/test/mutation/lib/changelog-dom.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Minimal DOM
 * DESCRIPTION:
 * Runs the real changelog page scripts, in the order index.html lists them, in
 * a vm context over a small hand-written DOM built from that same index.html.
 * Timers, the network and the native bridges are recording stand-ins the tests
 * drive; every collaborator script of the page is the production one.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import paths from '../../../lib/paths.cjs';
import { makeDocument, markup } from './changelog-element.js';
import { STRINGS } from './changelog-strings.js';

const PAGE = paths.appPath('_shared', 'ui', 'changelog');
const HTML = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');

// The display preferences and the locale loader are left out: the tests seed the
// catalogue as they would, and nothing of script.js reads them.
const HOST_SHELL = ['../a11y_prefs.js', '../page_locale.js', '../i18n.js'];

// Compiled once per test file: every page runs the same scripts again.
const SCRIPTS = [...HTML.matchAll(/<script src="([^"]+)"><\/script>/g)]
	.filter((match) => !HOST_SHELL.includes(match[1]))
	.map((match) => {
		const filename = path.resolve(PAGE, match[1]);
		return new vm.Script(fs.readFileSync(filename, 'utf8'), { filename });
	});

/**
 * Timers the tests move by hand.
 * @returns {Object} The page's setTimeout and clearTimeout, and their drivers.
 */
function fakeClock() {
	const timers = new Map();
	let now = 0;
	let nextTimer = 0;
	return {
		timers,
		setTimeout(fn, delay) {
			nextTimer += 1;
			timers.set(nextTimer, { fn, delay, at: now + delay });
			return nextTimer;
		},
		clearTimeout(id) {
			timers.delete(id);
		},
		advance(ms) {
			now += ms;
			for (const [id, timer] of [...timers]) {
				if (timer.at <= now && timers.delete(id)) timer.fn();
			}
		}
	};
}

/**
 * The globals of the engine and of the host before the page's scripts run.
 * @param {Object} options loadPage options, defaults applied.
 * @param {Object} recorders What the stand-ins record into, and the clock.
 * @returns {Object} The future global object.
 */
function hostGlobals(options, { doc, posted, fetches, errors, clock }) {
	const { host, strings } = options;
	const record = (message) =>
		posted.push(typeof message === 'string' ? message : JSON.parse(JSON.stringify(message)));
	const g = {
		process,
		document: doc,
		console: { error: (...args) => errors.push(args), log() {}, warn() {} },
		URL,
		TextDecoder,
		atob,
		crypto: { getRandomValues: (bytes) => bytes.fill(1) },
		addEventListener() {},
		setTimeout: clock.setTimeout,
		clearTimeout: clock.clearTimeout
	};
	g.window = g;
	if (options.abort) g.AbortController = AbortController;
	if (options.fetch) {
		g.fetch = (url, init) =>
			new Promise((resolve, reject) => fetches.push({ url, init, resolve, reject }));
	}
	if (host === 'webview') {
		g.chrome = {
			webview: { postMessage: (text) => record(text[0] === '{' ? JSON.parse(text) : text) }
		};
	}
	if (host === 'webkit' || host === 'document') {
		g.webkit = { messageHandlers: { changelog_bridge: { postMessage: record } } };
	}
	if (host === 'document') g.__ergopti_host_capabilities = { document_bridge: true };
	if (strings) g._i18n_strings = strings;
	return Object.assign(g, options.globals);
}

/**
 * What a test reads and drives of a loaded page.
 * @param {Object} g The page's global object.
 * @param {Object} recorders As for hostGlobals().
 * @returns {Object}
 */
function driver(g, { doc, posted, fetches, errors, clock }) {
	const page = {
		g,
		doc,
		posted,
		fetches,
		errors,
		/** @returns {Element|null} */
		$: (id) => doc.getElementById(id),
		/** Text of an element. */
		text: (id) => doc.getElementById(id).textContent,
		/** CSS display of an element, as the page set it. */
		display: (id) => doc.getElementById(id).style.display,
		/** The release rows' buttons. */
		items: () => doc.querySelectorAll('.release-item'),
		/** Tags listed in the sidebar. */
		listed: () => page.items().map((item) => item.children[0].textContent),
		/** Messages posted since the last call. */
		take: () => posted.splice(0),
		/** Delays of the armed timers. */
		delays: () => [...clock.timers.values()].map((timer) => timer.delay),
		/** Moves the clock, firing every timer that falls due. */
		advance: clock.advance,
		/** Lets promise callbacks run. */
		settle: () => new Promise((resolve) => setImmediate(resolve)),
		/** Answers as the Linux host does. */
		respond(response, bridge = 'changelog_bridge') {
			g.__hostBridgeResponse(bridge, false, encodeURIComponent(JSON.stringify(response)));
		}
	};
	return page;
}

/**
 * Loads one changelog page.
 * @param {Object} [options]
 * @param {string} [options.host] 'webkit' (default), 'webview', 'document' or 'none'.
 * @param {Object} [options.globals] Values the host seeds before the page runs.
 * @param {Object|null} [options.strings] Catalogue, or null before it arrived.
 * @param {string[]} [options.omit] Ids of elements left out of the document.
 * @param {string} [options.readyState] document.readyState while the scripts run.
 * @param {boolean} [options.abort] Whether the engine has AbortController.
 * @param {boolean} [options.fetch] Whether the engine has fetch.
 * @param {function(Object): void} [options.beforeScript] Runs before script.js.
 * @returns {Object} The page and its drivers.
 */
function loadPage(options = {}) {
	const settings = {
		host: 'webkit',
		globals: {},
		strings: STRINGS,
		omit: [],
		readyState: 'complete',
		abort: true,
		fetch: true,
		...options
	};
	const recorders = {
		doc: makeDocument(HTML, settings.omit),
		posted: [],
		fetches: [],
		errors: [],
		clock: fakeClock()
	};
	recorders.doc.readyState = settings.readyState;
	const g = hostGlobals(settings, recorders);
	vm.createContext(g);
	SCRIPTS.forEach((script, index) => {
		if (index === SCRIPTS.length - 1 && settings.beforeScript) settings.beforeScript(g);
		script.runInContext(g);
	});
	return driver(g, recorders);
}

/**
 * A release record as the GitHub API shapes it.
 * @param {string} tag Release tag.
 * @param {Object} [extra] Fields to add or replace.
 * @returns {Object}
 */
function release(tag, extra = {}) {
	return {
		tag_name: tag,
		prerelease: tag.includes('-dev'),
		published_at: '2026-03-05T12:30:00Z',
		html_url: `https://github.com/adrienm7/ergopti/releases/tag/${tag}`,
		body: `Notes of ${tag}`,
		...extra
	};
}

/** A plain copy of a value made inside the page's realm. */
function plain(value) {
	return JSON.parse(JSON.stringify(value));
}

export { loadPage, release, markup, plain, STRINGS };
