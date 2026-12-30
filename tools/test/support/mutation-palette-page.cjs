// tools/test/support/mutation-palette-page.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Page Loader
 * DESCRIPTION:
 * Loads the shipped hotstring palette over the small list box DOM, a fresh page
 * per case, and answers the handles a case drives: typing, keys, clicks, the
 * messages posted to the host and the drawn rows. The scripts run in the order
 * index.html declares them, with the real host bridge.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const Dom = require('./listbox-page-dom.cjs');
const { fillCatalogue } = require('../../lib/product/products.cjs');
const { requireScripts } = require('./declared_scripts.cjs');

const shared = require('../../lib/repo-paths.cjs').abs('ergoptia.shared');
const PAGE = path.join(shared, 'ui/hotstring_palette');
const HTML = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
const PAGE_SCRIPTS = [...HTML.matchAll(/<script src="([a-z_/]+\.js)"/g)].map((m) => m[1]);
requireScripts(PAGE_SCRIPTS, [
	...['search/history.js', 'search/text.js', 'search.js'],
	...['page/choice.js', 'page/view.js']
]);
const STRINGS = fillCatalogue(
	JSON.parse(fs.readFileSync(path.join(shared, 'core/i18n/data/locales/en.json'), 'utf8'))
);

const SESSION = 'hotstring-palette-1';
const ENTRIES = [
	{ id: 's1', trigger: 'cv★', output: 'ça va', category: 'magickey', category_label: 'Magic key' },
	{ id: 's2', trigger: 'eme★', output: 'ème', category: 'magickey', category_label: 'Magic key' },
	{
		id: 'p1',
		trigger: ',sig',
		output: 'Best regards',
		category: 'personal',
		category_label: 'Personal',
		personal: true
	}
];

/** The host's first state for the session, with overrides. */
function hostState(extra = {}) {
	return {
		session: SESSION,
		entries: ENTRIES,
		categories: [
			{ id: 'magickey', label: 'Magic key' },
			{ id: 'personal', label: 'Personal' }
		],
		history: ['sig', 'cv'],
		keys: { modifier: 'ctrl', modifier_label: 'Ctrl+' },
		...extra
	};
}

/** Builds the elements index.html names by id, and the document around them. */
function buildDocument(world) {
	const element = (tag) => {
		const node = Dom.element(tag, () => world.document);
		node.scrollIntoView = (options) => world.scrolled.push([node.id, options.block]);
		return node;
	};
	const elements = {};
	for (const match of HTML.matchAll(/<(\w+)[^>]*\bid="([^"]+)"[^>]*>/g)) {
		const node = element(match[1]);
		node.id = match[2];
		node.hidden = /\shidden[\s>]/.test(match[0]);
		elements[match[2]] = node;
	}
	const listeners = {};
	world.elements = elements;
	world.documentListeners = listeners;
	world.document = {
		body: element('body'),
		getElementById: (id) =>
			elements[id] || elements.results.children.find((row) => row.id === id) || null,
		createElement: element,
		querySelector: () => null,
		querySelectorAll: () => [],
		readyState: 'complete',
		documentElement: {},
		addEventListener: (name, callback) => (listeners[name] = listeners[name] || []).push(callback)
	};
}

/**
 * Loads one fresh page.
 * @param {object} [options] - { keyboard: navigator.keyboard, strings }.
 * @returns {object} The handles of the page, before the host answered.
 */
function load(options = {}) {
	const world = { scrolled: [], messages: [], windowListeners: {} };
	buildDocument(world);
	const strings = options.strings || STRINGS;
	const sandbox = {
		document: world.document,
		navigator: { keyboard: options.keyboard },
		console,
		TextDecoder,
		atob: (value) => Buffer.from(value, 'base64').toString('binary'),
		_i18n_strings: strings,
		__i18n_base: 'https://preview/data/locales/',
		_i18n_locale: 'en',
		fetch: () => Promise.resolve({ ok: true, json: () => Promise.resolve(strings) }),
		webkit: {
			messageHandlers: {
				hotstring_palette_bridge: { postMessage: (message) => world.messages.push(message) }
			}
		}
	};
	sandbox.window = sandbox;
	sandbox.addEventListener = (name, callback) =>
		(world.windowListeners[name] = world.windowListeners[name] || []).push(callback);
	vm.createContext(sandbox);
	// The page's head loads the three shared scripts from the folder above.
	const head = ['host_bridge.js', 'page_locale.js', 'i18n.js'].map((file) => path.join('..', file));
	for (const file of [...head, ...PAGE_SCRIPTS]) {
		const source = path.join(PAGE, file);
		vm.runInContext(fs.readFileSync(source, 'utf8'), sandbox, { filename: source });
	}
	world.sandbox = sandbox;
	return handles(world);
}

/** What a case drives and reads on a loaded page. */
function handles(world) {
	const { elements, sandbox } = world;
	/** Fires one listener set of an element and answers whether it was taken. */
	const fire = (node, name, event = {}) => {
		let prevented = false;
		const full = { preventDefault: () => (prevented = true), currentTarget: node, target: node };
		for (const callback of node.listeners[name] || []) callback(Object.assign(full, event));
		return prevented;
	};
	/** Fires the document's listeners, as a key or a click anywhere does. */
	const fireDocument = (name, event = {}) => {
		let prevented = false;
		const full = { preventDefault: () => (prevented = true), ...event };
		for (const callback of world.documentListeners[name] || []) callback(full);
		return prevented;
	};
	const rows = () => elements.results.children;
	return {
		...world,
		page: () => sandbox.HOTSTRING_PALETTE_PAGE,
		strings: sandbox._i18n_strings,
		body: world.document.body,
		fire,
		fireDocument,
		fireWindow: (name) => (world.windowListeners[name] || []).forEach((callback) => callback({})),
		receive: (message) => sandbox.receiveHotstringPalette(message),
		open: (extra) => sandbox.receiveHotstringPalette(hostState(extra)),
		/** Presses a key in the field, the caret at its end unless given. */
		key(name, extra = {}) {
			elements.search.selectionStart = extra.caret ?? elements.search.value.length;
			return fire(elements.search, 'keydown', { key: name, ...extra });
		},
		listKey: (name, extra = {}) => fire(elements.results, 'keydown', { key: name, ...extra }),
		menuKey: (name, extra = {}) =>
			fire(elements['action-list'], 'keydown', { key: name, ...extra }),
		pageKey: (event) => fireDocument('keydown', event),
		type(text) {
			elements.search.value = text;
			fire(elements.search, 'input');
		},
		/** The messages posted so far, as plain data. */
		sent: () => JSON.parse(JSON.stringify(world.messages)),
		last: () => JSON.parse(JSON.stringify(world.messages[world.messages.length - 1])),
		rows,
		active: () => rows().findIndex((row) => row.attributes['aria-selected'] === 'true'),
		triggers: () => rows().map((row) => row.children[0].text),
		focused: () => world.document.activeElement
	};
}

module.exports = { load, hostState, SESSION, ENTRIES, STRINGS };
