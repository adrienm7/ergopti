// tools/test/ui-pages/support/mutation-layout-try-page.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Harness Of The Layout Trial Page
 * DESCRIPTION:
 * Loads the « Essayer » page with its real typing, library and keyviz scripts
 * over the shared mutation DOM, on a small library the test knows key by key.
 * Only the drawing of the board is recorded instead of drawn.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');
const { makeDocument } = require('./mutation-layout-manager-page.cjs');
const { grow, walk } = require('./mutation-tree-dom.cjs');

const UI = shared('ui');
const SCRIPTS = [
	'layout_analysis/info_popover.js',
	'_generated/keyviz_bundle.js',
	'layout_analysis/board/keyviz_board.js',
	'layout_analysis/board/library_layouts.js',
	'layout_try/typing.js'
];
const PAGE = path.join(UI, 'layout_try', 'try_page.js');
const VOID_TAGS = new Set(['input', 'br']);

// A key the catalogue lacks shows itself; these take values.
const STRINGS = {
	'layout_try.board_title': '{name} | {level}',
	'layout_try.unknown_layout': 'no {id}, {name}',
	'layout_try.status.dead': 'dead {char}',
	'layout_analysis.layouts.unavailable': 'no keys for {name}'
};

/** A small library: ergopti, a layout of each origin, one known by name only. */
function library() {
	return {
		layouts_script: 'whole.js',
		layouts: [
			{
				id: 'mine',
				name: 'Mine',
				origin: 'library',
				rows: { KeyQ: ['m', 'M', null, null] }
			},
			{ id: 'lazy', name: 'Lazy', origin: 'library' },
			{ id: 'lazier', name: 'Lazier', origin: 'library' },
			{
				id: 'zulu',
				name: 'Zulu',
				origin: 'reference',
				rows: { KeyQ: ['z', 'Z', null, null] }
			},
			{
				id: 'bepo',
				name: 'Bépo',
				origin: 'reference',
				rows: { KeyQ: ['b', 'B', null, null] }
			},
			{
				id: 'ergopti',
				name: 'Ergopti',
				origin: 'registry',
				rows: {
					KeyQ: ['è', 'È', '“', '”'],
					KeyE: ['o', 'O', 'œ', 'Œ'],
					KeyD: ['e', 'E', '€', null],
					Tab: ['T', 'U', 'V', 'W'],
					Backslash: [{ dead: 'circ' }, '#', null, null],
					BracketRight: [{ dead: 'bare' }, null, null, null],
					Numpad1: ['1', '1', '1', '1']
				},
				dead: { circ: { ' ': '^', e: 'ê' }, bare: {} }
			}
		]
	};
}

const camel = (name) => name.replace(/-([a-z])/g, (_, letter) => letter.toUpperCase());

/** Builds the tree of the page's own markup under its root. */
function parse(markup, root, document) {
	const open = [root];
	for (const [, closing, tag, attributes] of markup.matchAll(/<(\/?)([a-z0-9]+)\b([^<>]*)>/g)) {
		if (closing) {
			open.pop();
			continue;
		}
		const el = document.createElement(tag);
		for (const [, name, , value = ''] of attributes.matchAll(/([a-z0-9-]+)(="([^"]*)")?/g)) {
			el.setAttribute(name, value);
			if (name.startsWith('data-')) el.dataset[camel(name.slice(5))] = value;
			else if (name === 'id' || name === 'type') el[name] = value;
			else if (name === 'for') el.htmlFor = value;
			else if (name === 'class') el.className = value;
			else if (name === 'disabled' || name === 'hidden') el[name] = true;
		}
		open[open.length - 1].append(el);
		if (!VOID_TAGS.has(tag)) open.push(el);
	}
}

/** A text area's selection and its insertion. */
function editable(area) {
	area.selectionStart = 0;
	area.selectionEnd = 0;
	area.setRangeText = (text, start, end, mode) => {
		if (mode !== 'end') throw new Error(`unsupported mode: ${mode}`);
		area.value = area.value.slice(0, start) + text + area.value.slice(end);
		area.selectionStart = area.selectionEnd = start + text.length;
	};
}

const find = (scope, id) => walk(scope).find((el) => el.id === id) || null;

/** Answers the two selectors the page asks of its root. */
function prepare(scope) {
	scope.querySelector = (selector) => {
		const id = /^#([\w-]+)$/.exec(selector);
		if (!id) throw new Error(`unsupported selector: ${selector}`);
		return find(scope, id[1]);
	};
	scope.querySelectorAll = (selector) => {
		if (selector !== '[data-i18n]') throw new Error(`unsupported selector: ${selector}`);
		return walk(scope).filter((el) => el.getAttribute('data-i18n') !== null);
	};
	return scope;
}

/** What a test does with the loaded page. */
function controls({ context, document, root, sent, errors, scripts, drawings }) {
	const el = (id) => find(root, id);
	let area = null;
	const field = () => {
		if (!area) editable((area = el('input-text')));
		return area;
	};
	/** A key event on the text area, with whether the page kept it from the browser. */
	const event = (type, code, { altGraph, capsLock, ...fields } = {}) => {
		let prevented = false;
		field().dispatch(type, {
			code,
			isComposing: false,
			shiftKey: false,
			altKey: false,
			ctrlKey: false,
			metaKey: false,
			getModifierState: (name) =>
				(name === 'AltGraph' && !!altGraph) || (name === 'CapsLock' && !!capsLock),
			preventDefault: () => (prevented = true),
			...fields
		});
		return prevented;
	};
	const board = () => drawings[drawings.length - 1].config;
	return {
		context,
		document,
		root,
		el,
		sent,
		errors,
		scripts,
		drawings,
		board,
		field,
		/** A second, empty root: mount() on it returns the page's own controls. */
		newRoot() {
			const node = prepare(document.createElement('main'));
			Object.defineProperty(node, 'innerHTML', { set: (markup) => parse(markup, node, document) });
			return node;
		},
		down: (code, fields) => event('keydown', code, fields),
		up: (code, fields) => event('keyup', code, fields),
		title: () => el('lt-board-title').textContent,
		status: () => el('lt-status').textContent,
		error: () => (el('lt-layout-error').hidden ? null : el('lt-layout-error').textContent),
		select(id) {
			el('lt-layout').value = id;
			el('lt-layout').dispatch('change');
		},
		/** The library's script arrives and completes these layouts. */
		arrive(...ids) {
			context.LAYOUT_ANALYSIS_LIBRARY.fill(
				ids.map((id) => ({ id, rows: { KeyQ: [id[0], null, null, null] } }))
			);
			scripts.at(-1).onload();
		},
		/** Lets every pending promise of the page settle. */
		settle: () => new Promise((resolve) => setImmediate(resolve))
	};
}

/**
 * Loads the page.
 * @param {object} [options]
 * @param {string} [options.search] The address's query.
 * @param {string} [options.hash] The address's anchor.
 * @param {boolean} [options.framed] Whether another page frames it.
 * @param {boolean} [options.loading] Whether the document is still being read.
 * @param {object} [options.data] The library.
 * @param {Function} [options.before] Given the context before the page runs.
 * @returns {object} The page and what a test does with it.
 */
function loadTryPage(options = {}) {
	const document = makeDocument('layout_try');
	const create = document.createElement;
	document.createElement = (tag) => grow(create(tag), document);
	const scripts = [];
	document.head = { append: (node) => scripts.push(node) };
	const root = grow(document.byId.get('layout-try'), document);
	Object.defineProperty(root, 'innerHTML', {
		set: (markup) => parse(markup, root, document)
	});
	prepare(root);
	document.everything = () => walk(root);
	const sent = [];
	const errors = [];
	const drawings = [];
	const sandbox = {
		document,
		console: { log() {}, warn() {}, error: (...args) => errors.push(args) },
		URLSearchParams,
		location: {
			search: options.search || '',
			hash: options.hash || '',
			origin: 'https://studio.example'
		},
		_i18n_strings: STRINGS,
		LAYOUT_ANALYSIS_DATA: options.data || library()
	};
	sandbox.window = sandbox;
	sandbox.parent = options.framed
		? { postMessage: (message, origin) => sent.push([structuredClone(message), origin]) }
		: sandbox;
	const context = vm.createContext(withMutant(sandbox));
	const run = (file) => vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file });
	// The popover installs itself once the document is read: only its words are used.
	document.readyState = 'loading';
	for (const file of SCRIPTS) run(path.join(UI, file));
	delete document.listeners.DOMContentLoaded;
	document.readyState = options.loading ? 'loading' : 'complete';
	context.LAYOUT_KEYVIZ = {
		...context.LAYOUT_KEYVIZ,
		draw: (container, config) => drawings.push({ container, config })
	};
	if (options.before) options.before(context);
	run(PAGE);
	return controls({ context, document, root, sent, errors, scripts, drawings });
}

module.exports = { library, loadTryPage };
