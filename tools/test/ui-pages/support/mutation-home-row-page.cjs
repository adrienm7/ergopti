// tools/test/ui-pages/support/mutation-home-row-page.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Harness Of The Home Row Window
 * DESCRIPTION:
 * Loads the home row window with the real scripts of its index.html over the
 * shared mutation DOM. Only the drawing of the board is recorded instead of
 * drawn, and the clock and the timers are the test's.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { parse } = require('smol-toml');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');
const { makeDocument, plain } = require('./mutation-layout-manager-page.cjs');
const { grow, walk } = require('./mutation-tree-dom.cjs');

const UI = shared('ui');
const PAGE = path.join(UI, 'home_row');
// The scripts of index.html that run without a browser, in its order.
const SCRIPTS = [
	...fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8').matchAll(/<script src="([^"]+)"/g)
]
	.map((match) => path.resolve(PAGE, match[1]))
	.filter((file) => !/(a11y_prefs|page_locale|i18n)\.js$/.test(file));

const BOARD = parse(fs.readFileSync(shared('tap_hold/data/home_row.toml'), 'utf8'));

// A key the catalogue lacks shows itself; these take values.
const STRINGS = {
	'common.label_value': '{1} = {2}',
	'home_row.why.delay': 'held {ms} ms'
};

const HANDS = Object.fromEntries(
	['left', 'right'].flatMap((hand) => BOARD.hands[hand].map((code) => [code, hand]))
);

/** The keys of an order: one modifier per finger, both hands alike. */
function keysOf(order) {
	return Object.fromEntries(
		['left', 'right'].flatMap((hand) =>
			BOARD.fingers[hand].map((code, finger) => [code, BOARD.presets[order][finger]])
		)
	);
}

/** A state as the host sends it, the file's defaults unless told otherwise. */
function hostState({ settings, ...over } = {}) {
	const platform = over.platform || 'linux';
	return {
		session: 'home-row-1',
		platform,
		board: structuredClone(BOARD),
		layout: 'Ergopti',
		levels: { base: { KeyA: 'a', KeyS: 's', KeyF: 'f', Semicolon: 'n' } },
		settings: {
			...BOARD.defaults,
			keys: keysOf(BOARD.default_preset[platform]),
			hands: { ...HANDS },
			...settings
		},
		...over
	};
}

/**
 * Loads the window.
 * @returns {object} The page and what a test does with it.
 */
function loadHomeRow() {
	const document = makeDocument('home_row');
	const create = document.createElement;
	document.createElement = (tag) => grow(create(tag), document);
	for (const el of document.byId.values()) grow(el, document);
	document.everything = () => [...document.byId.values()].flatMap(walk);
	document.getElementById = (id) => document.everything().find((el) => el.id === id) || null;
	const messages = [];
	const timers = new Map();
	const drawings = [];
	let now = 1000;
	let serial = 0;
	const sandbox = {
		document,
		console,
		performance: { now: () => now },
		setTimeout: (run, delay) => {
			timers.set(++serial, { run, delay });
			return serial;
		},
		clearTimeout: (id) => timers.delete(id),
		webkit: {
			messageHandlers: {
				home_row_bridge: { postMessage: (message) => messages.push(structuredClone(message)) }
			}
		},
		_i18n_strings: STRINGS
	};
	sandbox.window = sandbox;
	const context = vm.createContext(withMutant(sandbox));
	const run = (file) => vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file });
	for (const file of SCRIPTS.slice(0, -1)) run(file);
	context.drawn = (container, config) => drawings.push({ container, config });
	vm.runInContext('window.LAYOUT_KEYVIZ = { ...LAYOUT_KEYVIZ, draw: drawn };', context);
	vm.runInContext('LAYOUT_KEYVIZ = window.LAYOUT_KEYVIZ;', context);
	run(SCRIPTS[SCRIPTS.length - 1]);

	const el = (id) => document.getElementById(id);
	const posted = () => messages.splice(0);
	/** A user's choice in a control, then the messages it sent. */
	const set = (id, property, value) => {
		el(id)[property] = value;
		el(id).dispatch('change');
		return posted();
	};
	const receive = (message) => context.receiveHomeRow(structuredClone(message));
	const open = (over) => {
		posted();
		receive(hostState(over));
	};
	const board = () => drawings[drawings.length - 1].config;
	/** An event on the field, with whether the page kept it from the browser. */
	const press = (type, fields) => {
		let prevented = false;
		el('test').dispatch(type, {
			repeat: false,
			preventDefault: () => (prevented = true),
			...fields
		});
		return prevented;
	};
	return {
		context,
		document,
		drawings,
		timers,
		el,
		posted,
		set,
		receive,
		open,
		board,
		press,
		key: (code) => plain(board().options.keys[code]),
		options: (id) => el(id).options.map((option) => [option.value, option.textContent]),
		tick: (at) => (now = at)
	};
}

module.exports = { BOARD, HANDS, hostState, keysOf, loadHomeRow };
