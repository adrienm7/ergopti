// tools/test/ui-pages/support/mutation-download-window-page.cjs

/**
 * ==============================================================================
 * MODULE: Download Window Page Double
 * DESCRIPTION:
 * The minimal document that runs the real download window scripts outside a
 * browser, for the mutation-grade page tests.
 *
 * FEATURES & RATIONALE:
 * 1. Real sources: host_bridge.js, transfer_progress.js, script.js and
 *    network_failure.js run unchanged in one vm context; ids and initial styles
 *    come from the real index.html.
 * 2. A test chooses which scripts load, the clock, the strings and the bridge.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { createClassList } = require('../../support/class-list.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const ROOT = path.resolve(__dirname, '../../../..');
const UI = path.join(ROOT, repoPaths.rel('lab.ui'));
const HTML = fs.readFileSync(path.join(UI, 'download_window/index.html'), 'utf8');

const ALL_SCRIPTS = [
	'host_bridge.js',
	'transfer_progress.js',
	'download_window/script.js',
	'download_window/network_failure.js'
];

/** One element: the members the two scripts touch. */
function element(tag, id = '') {
	const listeners = {};
	return {
		id,
		tagName: tag.toUpperCase(),
		textContent: '',
		innerHTML: '',
		className: '',
		value: 0,
		disabled: false,
		style: {},
		attributes: {},
		classList: createClassList(),
		scrollTop: 0,
		scrollHeight: 640,
		childNodes: [],
		listeners,
		setAttribute(name, value) {
			this.attributes[name] = String(value);
		},
		appendChild(child) {
			this.childNodes.push(child);
			return child;
		},
		replaceChildren(...children) {
			this.childNodes = children;
		},
		addEventListener(type, handler) {
			(listeners[type] = listeners[type] || []).push(handler);
		},
		click() {
			for (const handler of listeners.click || []) handler({ target: this });
		}
	};
}

/**
 * Builds a page and runs its scripts.
 * @param {object} [options] scripts, readyState and strings of the page.
 */
function loadPage({ scripts = ALL_SCRIPTS, readyState = 'complete', strings } = {}) {
	const elements = new Map();
	for (const match of HTML.matchAll(/<(\w+)([^>]*?)\sid="([^"]+)"([^>]*)>/g)) {
		const created = element(match[1], match[3]);
		if (/display:\s*none/.test(match[2] + match[4])) created.style.display = 'none';
		elements.set(match[3], created);
	}
	// log-area is a <pre>: setting its text drops the rows appended before.
	const area = elements.get('log-area');
	let areaText = '';
	Object.defineProperty(area, 'textContent', {
		get: () => areaText,
		set: (value) => {
			areaText = String(value);
			area.childNodes = [];
		}
	});
	const removed = new Set();
	const listeners = {};
	const messages = [];
	const errors = [];
	const clock = { now: 1000 };
	const document = {
		readyState,
		body: element('body'),
		documentElement: { lang: 'en' },
		addEventListener(type, handler) {
			(listeners[type] = listeners[type] || []).push(handler);
		},
		createElement: (tag) => element(tag),
		getElementById(id) {
			if (removed.has(id)) return null;
			if (elements.has(id)) return elements.get(id);
			const controls = elements.get('ui-controls');
			return controls.childNodes.find((child) => child.id === id) || null;
		}
	};
	const sandbox = withMutant({
		console: { error: (line) => errors.push(line), log() {}, warn() {} },
		document,
		Date: { now: () => clock.now },
		webkit: {
			messageHandlers: {
				dl_bridge: {
					postMessage: (message) =>
						messages.push(typeof message === 'string' ? message : { ...message })
				}
			}
		}
	});
	sandbox.window = sandbox;
	if (strings) sandbox._i18n_strings = strings;
	const context = vm.createContext(sandbox);
	for (const file of scripts) {
		const filename = path.join(UI, file);
		vm.runInContext(fs.readFileSync(filename, 'utf8'), context, { filename });
	}
	return {
		context,
		document,
		messages,
		errors,
		clock,
		byId: (id) => document.getElementById(id),
		/** Takes an element off the page. */
		remove: (...ids) => ids.forEach((id) => removed.add(id)),
		/** Fires a document event. */
		emit: (type) => (listeners[type] || []).forEach((handler) => handler({ type })),
		/** Reads a script-scoped binding. */
		read: (expression) => vm.runInContext(expression, context),
		bodyClasses: () => document.body.classList.value.split(' ').filter(Boolean).sort()
	};
}

module.exports = { loadPage };
