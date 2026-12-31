// tools/test/ui-pages/support/mutation-layout-manager-page.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Page Harness
 * DESCRIPTION:
 * Runs a shared window script, unmodified, over a small DOM in a vm context,
 * and holds the layout manager fixtures. The DOM and the loader also serve the
 * sibling mutation harnesses of the other window pages.
 *
 * FEATURES & RATIONALE:
 * 1. Browser semantics where a test depends on them: assigning textContent
 *    drops the children, a removed element loses the focus, a textarea
 *    normalizes its line breaks, a disabled button does not click.
 * 2. Strict selectors: a selector the harness does not know throws, so a page
 *    cannot silently match nothing.
 * 3. Timers are queued and run by the test, never by the clock.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { SHARED_DIR } = require('../../../lib/paths.cjs');

const SHARED = SHARED_DIR;
const UI = path.join(SHARED, 'ui');

/**
 * Reads a file of the shared UI tree.
 * @param {...string} parts Path below common/ui.
 * @returns {string}
 */
function readUi(...parts) {
	return fs.readFileSync(path.join(UI, ...parts), 'utf8');
}

/** The class list of an element, read and written through its class name. */
function makeClassList(el) {
	const read = () => new Set(el.className.split(' ').filter(Boolean));
	const write = (names) => (el.className = [...names].join(' '));
	const list = {
		contains: (name) => read().has(name),
		add: (...names) => write([...new Set([...read(), ...names])]),
		remove: (...names) => write([...read()].filter((name) => !names.includes(name))),
		toggle: (name, on) => (on ? list.add(name) : list.remove(name))
	};
	return list;
}

/** What a user or a script does to an element: events, clicks and focus. */
function userEvents(el, listeners, doc) {
	return {
		/** Delivers an event to the element's listeners, disabled or not. */
		dispatch(type, fields) {
			for (const handler of listeners[type] || []) handler({ type, target: el, ...fields });
		},
		/** A user's click: a disabled control receives none. */
		click() {
			if (!el.disabled) el.dispatch('click');
		},
		focus() {
			doc.activeElement = el;
		}
	};
}

/**
 * Builds one element.
 * @param {string} tag
 * @param {object} doc The owning document.
 * @returns {object}
 */
function makeElement(tag, doc) {
	const attributes = {};
	const listeners = {};
	let ownText = '';
	let value = '';
	const el = {
		tagName: tag.toUpperCase(),
		children: [],
		dataset: {},
		disabled: false,
		hidden: false,
		title: '',
		type: '',
		id: '',
		htmlFor: '',
		attributes,
		listeners,
		get textContent() {
			return ownText + el.children.map((child) => child.textContent).join('');
		},
		set textContent(text) {
			ownText = text === null || text === undefined ? '' : String(text);
			el.children = [];
		},
		set innerHTML(markup) {
			ownText = String(markup);
			el.children = [];
		},
		get value() {
			return value;
		},
		set value(next) {
			value = el.tagName === 'TEXTAREA' ? String(next).replace(/\r\n?/g, '\n') : String(next);
		},
		get className() {
			return attributes.class || '';
		},
		set className(names) {
			attributes.class = String(names);
		},
		get firstChild() {
			return el.children[0] || null;
		},
		appendChild(child) {
			el.children.push(child);
			return child;
		},
		removeChild(child) {
			el.children.splice(el.children.indexOf(child), 1);
			if (findAll(child, (node) => node === doc.activeElement, [], true).length)
				doc.activeElement = doc.body;
			return child;
		},
		setAttribute(name, next) {
			attributes[name] = String(next);
		},
		getAttribute: (name) => (name in attributes ? attributes[name] : null),
		addEventListener(type, handler) {
			(listeners[type] = listeners[type] || []).push(handler);
		}
	};
	el.classList = makeClassList(el);
	Object.assign(el, userEvents(el, listeners, doc));
	return el;
}

/**
 * Finds the descendants matching a predicate, in document order.
 * @param {object} root
 * @param {Function} predicate
 * @param {object[]} [out]
 * @param {boolean} [withRoot] Test the root too.
 * @returns {object[]}
 */
function findAll(root, predicate, out = [], withRoot = false) {
	if (withRoot && predicate(root)) out.push(root);
	for (const child of root.children) findAll(child, predicate, out, true);
	return out;
}

/**
 * Builds the document of a page from the ids and data-i18n of its index.html.
 * @param {string} page Folder below common/ui.
 * @returns {object}
 */
function makeDocument(page) {
	const documentListeners = {};
	const translated = [];
	const byId = new Map();
	const doc = {
		title: '',
		byId,
		listeners: documentListeners,
		getElementById: (id) => byId.get(id) || null,
		createElement: (tag) => makeElement(tag, doc),
		addEventListener(type, handler) {
			(documentListeners[type] = documentListeners[type] || []).push(handler);
		},
		querySelector(selector) {
			return doc.querySelectorAll(selector)[0] || null;
		},
		querySelectorAll(selector) {
			if (selector === '[data-i18n]') return translated;
			if (selector === '#rows input, #rows textarea')
				return findAll(byId.get('rows'), (el) => ['INPUT', 'TEXTAREA'].includes(el.tagName));
			throw new Error('unsupported selector: ' + selector);
		},
		/** Delivers a document event and returns it. */
		dispatch(type, fields) {
			const event = {
				type,
				defaultPrevented: false,
				preventDefault() {
					this.defaultPrevented = true;
				},
				...fields
			};
			for (const handler of documentListeners[type] || []) handler(event);
			return event;
		}
	};
	doc.body = makeElement('body', doc);
	doc.activeElement = doc.body;
	for (const match of readUi(page, 'index.html').matchAll(/<([a-z][a-z0-9]*)\b([^<>]*)>/g)) {
		const id = /(?:^|\s)id="([^"]+)"/.exec(match[2]);
		const key = /\sdata-i18n="([^"]+)"/.exec(match[2]);
		if (!id && !key && match[1] !== 'title') continue;
		const el = makeElement(match[1], doc);
		const classes = /\sclass="([^"]*)"/.exec(match[2]);
		if (classes) el.className = classes[1];
		el.disabled = /\sdisabled\b/.test(match[2]);
		el.hidden = /\shidden\b/.test(match[2]);
		if (id) {
			el.id = id[1];
			byId.set(id[1], el);
		}
		if (key) {
			el.setAttribute('data-i18n', key[1]);
			translated.push(el);
		}
	}
	return doc;
}

/**
 * Loads a page's script.js in a fresh context with the real host bridge.
 * @param {string} page Folder below common/ui.
 * @param {object} options
 * @param {string} options.bridge The only message handler the host registers.
 * @param {object} [options.globals] More globals, set before the script runs.
 * @param {object} [options.document] A prepared document.
 * @returns {{context: object, document: object, byId: Map, messages: Array, errors: Array, timers: Array, flush: Function}}
 */
function loadScript(page, { bridge, globals = {}, document = makeDocument(page) }) {
	const messages = [];
	const errors = [];
	const timers = [];
	const sandbox = {
		document,
		console: { log() {}, warn() {}, error: (...args) => errors.push(args) },
		setTimeout: (fn) => timers.push(fn),
		TextDecoder,
		atob: (text) => Buffer.from(text, 'base64').toString('binary'),
		webkit: {
			messageHandlers: {
				[bridge]: { postMessage: (payload) => messages.push(structuredClone(payload)) }
			}
		}
	};
	sandbox.window = sandbox;
	sandbox.top = sandbox;
	Object.assign(sandbox, globals);
	const context = vm.createContext(withMutant(sandbox));
	vm.runInContext(readUi('host_bridge.js'), context, { filename: 'host_bridge.js' });
	vm.runInContext(readUi(page, 'script.js'), context, {
		filename: path.join(UI, page, 'script.js')
	});
	/** Runs the queued timers, those they queue included. */
	const flush = () => {
		while (timers.length) timers.shift()();
	};
	return { context, document, byId: document.byId, messages, errors, timers, flush };
}

/**
 * A value of the page realm as a value of the test realm, undefined keys kept.
 * @param {*} value
 * @returns {*}
 */
function plain(value) {
	return structuredClone(value);
}

// ==============================
// ==============================
// ===== Layout manager =========
// ==============================
// ==============================

// Each translation names its key and shows two arguments, so an assertion pins
// both the key the page picked and what it put in it.
const STRINGS = Object.fromEntries(
	Object.keys(
		JSON.parse(
			fs
				.readFileSync(path.join(SHARED, 'core/i18n/data/locales/en.json'), 'utf8')
				.replace(/^\uFEFF/, '')
		)
	).map((key) => [key, key + '[%s][%s]'])
);

/**
 * The translation of a key formatted with up to two arguments.
 * @param {string} key
 * @param {*} [first]
 * @param {*} [second]
 * @returns {string}
 */
function tr(key, first = '', second = '') {
	return `${key}[${first}][${second}]`;
}

/**
 * The text of a key the page does not format.
 * @param {string} key
 * @returns {string}
 */
function raw(key) {
	return key + '[%s][%s]';
}

/**
 * Loads the layout manager page.
 * @param {object} [options] { locale, globals }
 * @returns {object} loadScript()'s result plus locales, the calls of setPageLocale.
 */
function loadLayoutManager(options = {}) {
	const locales = [];
	const loaded = loadScript('layout_manager', {
		bridge: 'layout_manager_bridge',
		globals: {
			_i18n_locale: 'locale' in options ? options.locale : 'de',
			setPageLocale: (code) => locales.push(code),
			...options.globals
		}
	});
	return { ...loaded, locales };
}

/**
 * A host state with no layout, capabilities open to all.
 * @param {object} [over]
 * @returns {object}
 */
function state(over = {}) {
	return {
		platform: 'linux',
		shortcut_menu_path: 'menu/shortcuts.lua',
		index: { layouts: [] },
		capabilities: { install_system: { scope: 'all' }, add_source: { scope: 'all' } },
		...over
	};
}

/**
 * A registry index entry.
 * @param {string} id
 * @param {object} [over]
 * @returns {object}
 */
function entry(id, over = {}) {
	return { id, sha256: 's-' + id, platforms: ['linux'], ...over };
}

/** A page with its strings and one state, its ready message consumed. */
function open(over, options) {
	const page = loadLayoutManager(options);
	page.context.initData({ strings: STRINGS, state: state(over) });
	page.flush();
	page.messages.length = 0;
	return page;
}

/** What the page posted since the last call, once its timers ran. */
function posted(page) {
	page.flush();
	return page.messages.splice(0);
}

/**
 * The action buttons of a rendered row, in order.
 * @param {object} page
 * @param {string} id
 * @returns {object[]}
 */
function buttons(page, id) {
	return findAll(rowItem(page, id), (el) => el.tagName === 'BUTTON');
}

/**
 * The list item of a row.
 * @param {object} page
 * @param {string} id
 * @returns {object}
 */
function rowItem(page, id) {
	return page.byId.get('layout-list').children.find((item) => item.dataset.id === id);
}

/**
 * One button of a row.
 * @param {object} page
 * @param {string} id
 * @param {string} action
 * @returns {object}
 */
function button(page, id, action) {
	return buttons(page, id).find((el) => el.dataset.action === action);
}

/**
 * A compact picture of an element tree: everything a user or a style sheet sees.
 * @param {object} el
 * @returns {Array}
 */
function picture(el) {
	const facts = { ...el.attributes };
	if (el.id) facts.id = el.id;
	if (el.type) facts.type = el.type;
	if (el.tagName === 'BUTTON') facts.disabled = el.disabled;
	Object.assign(facts, el.dataset);
	const content = el.children.length ? el.children.map(picture) : el.textContent;
	return [el.tagName.toLowerCase(), facts, content];
}

module.exports = {
	SHARED,
	STRINGS,
	button,
	buttons,
	entry,
	findAll,
	loadLayoutManager,
	loadScript,
	makeDocument,
	open,
	picture,
	plain,
	posted,
	raw,
	readUi,
	rowItem,
	state,
	tr
};
