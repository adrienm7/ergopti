// tools/test/support/diagnostics-pages-dom.cjs

/**
 * ==============================================================================
 * MODULE: Diagnostics Pages Test Window
 * DESCRIPTION:
 * A small document and window for the pages the diagnostics mutation tests
 * run (field report, update check). The elements and their initial states come
 * from the page's index.html; host_bridge.js and the page script are evaluated
 * whole, and the host is the message handler the page posts to.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../lib/repo-paths.cjs');

const UI = repoPaths.abs('lab.ui');

/**
 * One element. Setting textContent drops the children, as in a browser; reading
 * it gives the element's own text only, so a line and its details stay apart.
 * @param {string} tag
 * @param {string} [id]
 * @returns {object}
 */
function element(tag, id) {
	let text = '';
	const listeners = {};
	return {
		id: id || '',
		tagName: tag.toUpperCase(),
		className: '',
		type: '',
		hidden: false,
		disabled: false,
		open: false,
		childNodes: [],
		get textContent() {
			return text;
		},
		set textContent(value) {
			text = String(value);
			this.childNodes = [];
		},
		get firstChild() {
			return this.childNodes[0] || null;
		},
		appendChild(child) {
			this.childNodes.push(child);
			return child;
		},
		removeChild(child) {
			this.childNodes = this.childNodes.filter((node) => node !== child);
			return child;
		},
		addEventListener(type, handler) {
			(listeners[type] = listeners[type] || []).push(handler);
		},
		/** Fires the element's listeners, as the browser does on a user action. */
		fire(type) {
			for (const handler of listeners[type] || []) handler({ target: this });
		}
	};
}

/**
 * The document of a page: its ids with their tag, hidden and disabled states.
 * @param {string} page - The page's folder under the shared UI.
 * @returns {object}
 */
function makeDocument(page) {
	const html = fs.readFileSync(path.join(UI, page, 'index.html'), 'utf8');
	const elements = {};
	for (const match of html.matchAll(/<(\w+)\b([^>]*?)\sid="([^"]+)"([^>]*)>/g)) {
		const node = element(match[1], match[3]);
		const attributes = `${match[2]} ${match[4]}`;
		node.disabled = /(^|\s)disabled(\s|=|$)/.test(attributes);
		node.hidden = /(^|\s)hidden(\s|=|$)/.test(attributes);
		elements[match[3]] = node;
	}
	const listeners = {};
	return {
		elements,
		listeners,
		body: element('body'),
		documentElement: { lang: 'en' },
		createElement: (tag) => element(tag),
		getElementById: (id) => elements[id] || null,
		addEventListener(type, handler) {
			(listeners[type] = listeners[type] || []).push(handler);
		}
	};
}

/**
 * Runs a page: host_bridge.js, the extra shared scripts, then its script.js.
 * @param {string} page - The page's folder.
 * @param {string} bridge - The message handler name the host registers.
 * @param {{scripts?: string[], globals?: object}} [options]
 * @returns {object} The window, its document, what it posted and logged.
 */
function loadPage(page, bridge, options = {}) {
	const posted = [];
	const logged = [];
	const document = makeDocument(page);
	const window = {
		document,
		console: {
			log() {},
			warn() {},
			error: (...args) => logged.push(args)
		},
		TextDecoder,
		atob,
		webkit: {
			messageHandlers: {
				[bridge]: { postMessage: (payload) => posted.push(payload) }
			}
		},
		...options.globals
	};
	window.window = window;
	vm.createContext(window);
	const files = ['host_bridge.js', ...(options.scripts || []), `${page}/script.js`];
	for (const file of files) {
		const filename = path.join(UI, file);
		vm.runInContext(fs.readFileSync(filename, 'utf8'), window, { filename });
	}
	return {
		window,
		document,
		logged,
		el: (id) => document.elements[id],
		/** The messages posted since the last call, as plain data. */
		posted: () => posted.splice(0).map((message) => JSON.parse(JSON.stringify(message))),
		click: (id) => document.elements[id].fire('click')
	};
}

/**
 * The payload the Linux bridge hands to the page.
 * @param {object|string} message
 * @param {boolean} base64
 * @returns {string}
 */
function linuxPayload(message, base64) {
	const json = typeof message === 'string' ? message : JSON.stringify(message);
	return base64 ? Buffer.from(json, 'utf8').toString('base64') : encodeURIComponent(json);
}

module.exports = { loadPage, linuxPayload };
