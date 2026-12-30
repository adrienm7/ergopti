// tools/test/lib/mutation-keyboard-map-page.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Page Harness
 * DESCRIPTION:
 * Runs « My keyboard » (_shared/ui/keyboard_map/) outside a browser: its real
 * index.html, the real modules and keyviz geometry in one vm context, a
 * recording host and storage, and a drawing double in place of keyviz's board,
 * which draws one group per key at its place.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const { withMutant } = require('../support/mutant-sandbox.cjs');
const { Document, dispatch } = require('./mutation-keyboard-map-dom.cjs');

const BRIDGE_NAME = 'keyboard_map_bridge';
const MODEL_SCRIPTS = [
	'_generated/key_names.js',
	'key_names.js',
	'layer_editor/_generated/layer_data.js',
	'layer_editor/layer_model.js',
	'_generated/keyviz_bundle.js',
	'layout_analysis/board/keyviz_board.js',
	'keyboard_map/model.js',
	'keyboard_map/view.js',
	'keyboard_map/routes.js',
	'keyboard_map/marks.js',
	'keyboard_map/words.js'
];
const PAGE_SCRIPTS = [
	'host_bridge.js',
	...MODEL_SCRIPTS,
	'keyboard_map/board.js',
	'keyboard_map/list.js',
	'keyboard_map/script.js'
];

/** Where the drawing double puts the top left of the key units. */
const ORIGIN = { x: 10, y: 100 };

/** The texts that carry values; every other key reads as itself. */
const STRINGS = {
	'keyboard_map.key': 'key {key}',
	'keyboard_map.opens': 'open {layer}',
	'keyboard_map.edit_of': 'change {action}',
	'keyboard_map.on_row': '{count} on the row',
	'keyboard_map.missing': 'missing: {keys}',
	'keyboard_map.note.layer': 'held by {key}',
	'keyboard_map.search.count': '{count} found',
	'keyboard_map.conflict.text': '{keys} | {winner} | {hidden}',
	'keyboard_map.trigger.then': '{first}, then {second}',
	'keyboard_map.trigger.times': '{key} x{count}',
	'keyboard_map.trigger.held': 'hold {key}',
	'keyboard_map.trigger.released': '{keys} released',
	'layer_editor.value.invalid': 'invalid {1}',
	'layer_editor.value.keystroke': 'keys {1}',
	'layer_editor.value.repeat_count': 'repeat {1}',
	'layer_editor.caption.repeat_count': '\u00d7 {1}',
	'layer_editor.caption.keystroke': '\u2328 {1}',
	'layout_editor.board.hold': 'Ho\u00adld'
};

/** @param {string} name A file of _shared/ui. @returns {string} Its path. */
const uiPath = (name) => shared('ui', ...name.split('/'));

/** A context with the globals given, the named page scripts evaluated in it. */
function context(globals, scripts) {
	const sandbox = withMutant(globals);
	sandbox.window = sandbox;
	const made = vm.createContext(sandbox);
	for (const file of scripts)
		vm.runInContext(fs.readFileSync(uiPath(file), 'utf8'), made, { filename: uiPath(file) });
	return made;
}

/**
 * The page's modules without the page, each asked by its global name.
 * @param {object} [globals] Added to the context, a document among them.
 * @returns {function(string): any}
 */
function modules(globals = {}, strings = STRINGS) {
	const made = context({ console, _i18n_strings: strings, ...globals }, MODEL_SCRIPTS);
	return (name) => vm.runInContext(name, made);
}

/** keyviz's board as the page reads it: a scrolling box, a group per key. */
function drawBoard(document, board, { geometry }) {
	const svg = (tag, attributes) => {
		const node = document.createElement(tag);
		for (const [name, value] of Object.entries(attributes)) node.setAttribute(name, value);
		return node;
	};
	const root = svg('svg', { class: 'keyviz' });
	for (const key of geometry.keys) {
		// A key drawing is offset by half the gap (0.1 of the 60 unit) from its place.
		const at = `translate(${ORIGIN.x + 3 + key.x * 60} ${ORIGIN.y + 3 + key.y * 60})`;
		const group = svg('g', { 'data-key-id': key.id, transform: at, tabindex: '0' });
		group.append(svg('path', {}));
		root.append(group);
	}
	const box = svg('div', { class: 'keyviz-board' });
	Object.assign(box, board.widths);
	box.append(root);
	board.replaceChildren(box);
}

/** @returns {object} What a test does with the page. */
function controls({ document, sandbox, messages, drawings, stored, errors }) {
	const listeners = sandbox.listeners;
	const page = {
		document,
		window: sandbox,
		messages,
		drawings,
		stored,
		errors,
		byId(id) {
			const found = document.getElementById(id);
			if (!found) throw new Error(`no #${id} in the page`);
			return found;
		},
		find: (selector) => document.querySelector(selector),
		all: (selector) => document.querySelectorAll(selector),
		text: (id) => page.byId(id).textContent,
		take: () => messages.splice(0),
		/** The last drawing asked for. */
		drawn: () => drawings[drawings.length - 1],
		/** A drawn key's configuration. */
		key: (code) => page.drawn().options.keys[code],
		press: (code) => page.drawn().onKey({ key: { id: code } }),
		keyNode: (code) => document.querySelector(`#board [data-key-id="${code}"]`),
		/** Widens what the next drawing of the board measures. */
		widths(widths) {
			page.byId('board').widths = widths;
		},
		receive(snapshot) {
			sandbox.receiveKeyboardMap(snapshot);
			return page;
		},
		fire: (node, type, init) => dispatch(node, type, init),
		click: (node) => dispatch(node, 'click'),
		/** Checks a radio or a box and says so, as a click does. */
		choose(id, checked = true) {
			const node = page.byId(id);
			node.checked = checked;
			return dispatch(node, 'change');
		},
		type(id, value) {
			page.byId(id).value = value;
			return dispatch(page.byId(id), 'input');
		},
		escape: () => dispatch(document.body, 'keydown', { key: 'Escape' }),
		event: (type) => (listeners[type] || []).forEach((listener) => listener({ type })),
		/** Each line of the list: its sign, its words and its parts. */
		lines: () =>
			page.all('#entries li').map((line) => line.children[0].children.map((n) => n.textContent)),
		headings: () => page.all('#entries h3').map((node) => node.textContent),
		focused: () => {
			const at = document.activeElement;
			return at.getAttribute('data-kind') || at.getAttribute('data-entry') || at.id || at.tag;
		}
	};
	return page;
}

/**
 * The page, up to its « ready » message.
 * @param {object} [options] - stored: the text kept from last time; storage: false
 *   for a page where storage is refused; os: what keyviz calls the usual keyboard.
 */
function loadPage({ stored = {}, storage = true } = {}) {
	const document = new Document(fs.readFileSync(uiPath('keyboard_map/index.html'), 'utf8'));
	const messages = [];
	const drawings = [];
	const errors = [];
	const listeners = {};
	const sandbox = {
		document,
		listeners,
		console: { error: (...parts) => errors.push(parts.join(' ')), log: () => {} },
		webkit: {
			messageHandlers: {
				[BRIDGE_NAME]: {
					postMessage: (message) => messages.push(JSON.parse(JSON.stringify(message)))
				}
			}
		},
		_i18n_strings: STRINGS,
		addEventListener: (type, listener) => (listeners[type] = listeners[type] || []).push(listener)
	};
	Object.defineProperty(sandbox, 'localStorage', {
		enumerable: true,
		get() {
			if (!storage) throw new Error('storage is refused here');
			return {
				getItem: (key) => (key in stored ? stored[key] : null),
				setItem: (key, value) => (stored[key] = String(value))
			};
		}
	});
	const made = context(sandbox, PAGE_SCRIPTS.slice(0, -3));
	// The drawing double takes the place of keyviz's board, the geometry stays keyviz's.
	sandbox.drawBoard = (board, config) => {
		drawings.push(config);
		drawBoard(document, board, config);
	};
	vm.runInContext('LAYOUT_KEYVIZ = { ...LAYOUT_KEYVIZ, draw: drawBoard };', made);
	for (const file of PAGE_SCRIPTS.slice(-3))
		vm.runInContext(fs.readFileSync(uiPath(file), 'utf8'), made, { filename: uiPath(file) });
	return controls({ document, sandbox, messages, drawings, stored, errors });
}

/** The page on a snapshot, the « ready » message taken. */
function openPage(snapshot, options) {
	const page = loadPage(options);
	page.take();
	return page.receive(snapshot);
}

module.exports = { ORIGIN, STRINGS, loadPage, modules, openPage };
