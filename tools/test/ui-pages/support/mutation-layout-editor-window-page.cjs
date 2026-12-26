// tools/test/ui-pages/support/mutation-layout-editor-window-page.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Window Page Fixture
 * DESCRIPTION:
 * Runs the real script of the layout editor window in a vm context over a fake
 * document, fake host bridge and fake collaborators that record every call.
 *
 * FEATURES & RATIONALE:
 * 1. The host bridge posts through an injected setTimeout, so a test decides
 *    when a message leaves and reads exactly what left.
 * 2. Values made inside the context are copied into this realm before any deep
 *    comparison, keeping absent and undefined fields distinct.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const SCRIPT = path.join(shared('ui'), 'layout_editor_window/script.js');

/**
 * Copies a value made inside the context into this realm.
 * @param {*} value
 * @returns {*}
 */
function plain(value) {
	if (Array.isArray(value)) return Array.from(value, plain);
	if (ArrayBuffer.isView(value)) return Uint8Array.from(value);
	const tag = Object.prototype.toString.call(value);
	if (tag === '[object Object]')
		return Object.fromEntries(Object.keys(value).map((key) => [key, plain(value[key])]));
	return value;
}

/**
 * Reports how a promise stands once the pending jobs have run.
 * @param {Promise} promise
 * @returns {Promise<{state: string, value?: *, error?: *}>}
 */
async function outcome(promise) {
	let result = { state: 'pending' };
	promise.then(
		(value) => (result = { state: 'resolved', value: plain(value) }),
		(error) => (result = { state: 'rejected', error: plain(error) })
	);
	await new Promise((resolve) => setImmediate(resolve));
	return result;
}

/**
 * One fake element.
 * @param {string} tagName
 * @param {object} [attributes]
 * @returns {object}
 */
function element(tagName, attributes = {}) {
	return {
		tagName,
		attributes: { ...attributes },
		textContent: 'untouched',
		firstElementChild: null,
		children: [],
		listeners: {},
		focused: 0,
		replaced: null,
		getAttribute(name) {
			return Object.prototype.hasOwnProperty.call(this.attributes, name)
				? this.attributes[name]
				: null;
		},
		setAttribute(name, value) {
			this.attributes[name] = value;
		},
		addEventListener(type, handler) {
			(this.listeners[type] = this.listeners[type] || []).push(handler);
		},
		dispatch(type, event = {}) {
			assert.ok(this.listeners[type], 'no listener for ' + type);
			for (const handler of this.listeners[type]) handler(event);
		},
		focus() {
			this.focused += 1;
		},
		replaceChildren(...nodes) {
			this.replaced = nodes;
		},
		querySelectorAll(selector) {
			return selector === 'option' ? this.children : [];
		}
	};
}

/** The collaborators and globals of the window, each recording its calls. */
function buildHost(record, call, document) {
	const editor = {
		format: () => 'iso-format',
		open: (...args) => call('editor.open', ...args),
		showNav: (nav) => call('editor.showNav', nav),
		openLayout: (...args) => call('editor.openLayout', ...args),
		flushAutosave: () => call('editor.flushAutosave', record.timers.length)
	};
	const optimizer = {
		setStart: (...args) => call('optimizer.setStart', ...args),
		useShared: (...args) => call('optimizer.useShared', ...args)
	};

	const sandbox = {
		console: { error: (...args) => record.errors.push(args) },
		setTimeout(callback, delay) {
			record.timers.push(callback);
			record.delays.push(delay);
		},
		btoa,
		atob,
		TextEncoder,
		TextDecoder,
		CustomEvent,
		Event,
		document,
		dispatchEvent: (event) => record.windowEvents.push(event.type),
		setPageLocale: (locale) => record.locales.push(locale),
		makeHostBridge(name) {
			record.bridges.push(name);
			return (payload) => record.posted.push(plain(payload));
		},
		LayoutEditorPage: {
			mount(target, mountOptions) {
				record.mounts.push({ target, options: mountOptions });
				return editor;
			}
		},
		LayoutExportAssetData: { keysyms: { k: 1 }, template: 'tpl', types: 'typ' },
		LayoutKlcGenerator: { name: 'klc' },
		LayoutLuaRunner: {
			assets(win, data, generator) {
				record.calls.push(['runner.assets', win, data, generator]);
				return { runner: record.calls.length };
			}
		},
		LayoutSourceIO: {
			base64: (bytes) => Buffer.from(bytes).toString('base64'),
			sha256Hex: (bytes) => crypto.createHash('sha256').update(bytes).digest('hex')
		},
		key_tokens: { tokens: true },
		LAYOUT_ANALYSIS: {
			ngramsFromKeystats(ngrams, tokens) {
				call('analysis.ngramsFromKeystats', ngrams, tokens);
				return { from: ngrams.source };
			},
			prepareNgrams: (tables) => call('analysis.prepareNgrams', tables)
		},
		LAYOUT_ANALYSIS_FILES: { saveFormat: (...args) => call('files.saveFormat', ...args) },
		LAYOUT_ANALYSIS_COMPARER: {
			mount(target, mountOptions) {
				record.calls.push(['comparer.mount', target, mountOptions]);
			},
			setFormat: (...args) => call('comparer.setFormat', ...args),
			compare: (...args) => call('comparer.compare', ...args),
			useShared: (...args) => call('comparer.useShared', ...args),
			openSheet: (...args) => call('comparer.openSheet', ...args)
		},
		LAYOUT_OPTIMIZER_PAGE: {
			mount(target, mountOptions) {
				record.calls.push(['optimizer.mount', target, mountOptions]);
				return optimizer;
			}
		},
		LAYOUT_HOTSTRING_CATALOGUE: { sections: [{ id: 'first' }, { id: 'second' }] }
	};
	return { editor, sandbox };
}

/**
 * Loads the page script.
 * @param {object} [options]
 * @param {*} [options.locale] window._i18n_locale; absent when not given.
 * @param {object} [options.seeded] window._i18n_strings.
 * @param {object} [options.analysisHost] A LAYOUT_ANALYSIS_HOST already there.
 * @param {object} [options.translated] Elements by selector for querySelectorAll.
 * @returns {object} The page and what it recorded.
 */
function loadPage(options = {}) {
	const record = {
		posted: [],
		timers: [],
		delays: [],
		bridges: [],
		locales: [],
		errors: [],
		events: [],
		windowEvents: [],
		calls: [],
		mounts: []
	};
	const elements = {
		'layout-editor': element('DIV'),
		'studio-comparer': element('DIV'),
		'studio-optimizer': element('DIV'),
		'studio-tab-edit': element('BUTTON'),
		'studio-tab-compare': element('BUTTON')
	};
	const translated = options.translated || {};
	const document = {
		title: 'untouched',
		getElementById: (id) => elements[id] || null,
		querySelectorAll: (selector) => translated[selector] || [],
		dispatchEvent(event) {
			record.events.push({ type: event.type, detail: plain(event.detail) });
		}
	};
	/** Records one call on a collaborator. */
	const call = (name, ...args) => record.calls.push([name, ...args.map(plain)]);
	const { editor, sandbox } = buildHost(record, call, document);
	sandbox.window = sandbox;
	if ('locale' in options) sandbox._i18n_locale = options.locale;
	if (options.seeded) sandbox._i18n_strings = options.seeded;
	if (options.analysisHost) sandbox.LAYOUT_ANALYSIS_HOST = options.analysisHost;

	const context = vm.createContext(withMutant(sandbox));
	vm.runInContext(fs.readFileSync(SCRIPT, 'utf8'), context, { filename: SCRIPT });

	/** Delivers the queued messages and returns those not yet read. */
	let read = 0;
	const flush = () => {
		while (record.timers.length) record.timers.shift()();
		const fresh = record.posted.slice(read);
		read = record.posted.length;
		return fresh;
	};
	return {
		window: context,
		context,
		record,
		elements,
		document,
		editor,
		flush,
		/** The arguments of every recorded call of one name. */
		calls: (name) => record.calls.filter((entry) => entry[0] === name).map((e) => e.slice(1))
	};
}

/** A loaded page whose « ready » message is already delivered. */
function ready(options) {
	const page = loadPage(options);
	page.flush();
	return page;
}

/** The states announced to the Comparer. */
function states(page) {
	return page.record.events
		.filter((event) => event.type === 'studio-ngrams-state')
		.map((event) => event.detail);
}

/**
 * Starts a request and answers it.
 * @param {object} page
 * @param {Function} start Opens the request.
 * @param {string} handler The window handler the host calls.
 * @param {object} answer The answer, without its request number.
 * @returns {Promise<{sent: object[], result: object}>}
 */
async function exchange(page, start, handler, answer) {
	const promise = start();
	await outcome(promise);
	const sent = page.flush();
	assert.equal(sent.length, 1);
	page.window[handler]({ request: sent[0].request, ...answer });
	return { sent: sent[0], result: await outcome(promise) };
}

const rejected = (code, path = '') => ({ state: 'rejected', error: { code, path } });
const resolved = (value) => ({ state: 'resolved', value });

module.exports = { element, exchange, loadPage, outcome, plain, ready, rejected, resolved, states };
