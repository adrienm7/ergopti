// tools/test/analyzer-formats/fingering_editor.page.cjs

/**
 * ==============================================================================
 * MODULE: Page for the Fingering Editor Tests
 * DESCRIPTION:
 * Loads fingering_editor.js with its real neighbours (engine, data, popover,
 * undo line, keyboards) around the small DOM of dom.cjs.
 *
 * FEATURES & RATIONALE:
 * 1. Only the keyviz mount is replaced: it keeps the board's configuration and
 *    reads it with keyviz's own view model, so keys, names and states are those
 *    a reader gets.
 * 2. Storage and host are in memory, so a test sees what was kept.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');
const { shared } = require('../../lib/paths.cjs');

const DATA = load('_generated/analysis_data.js', 'LAYOUT_ANALYSIS_DATA');
const ENGINE = load('analysis_engine.js', 'LAYOUT_ANALYSIS', { LAYOUT_ANALYSIS_DATA: DATA });
const KEYVIZ = load('../_generated/keyviz_bundle.js', 'KEYVIZ');
const EN = JSON.parse(
	fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
);
const KEY = 'ergopti.layout_analysis.profiles.v2';

/** A storage as a browser's; `refuses` makes reads and writes throw. */
function memoryStorage(initial) {
	const values = new Map(initial === undefined ? [] : [[KEY, initial]]);
	return {
		values,
		refuses: false,
		guard() {
			if (this.refuses) throw new Error('SecurityError');
		},
		getItem(key) {
			this.guard();
			return values.has(key) ? values.get(key) : null;
		},
		setItem(key, value) {
			this.guard();
			values.set(key, String(value));
		},
		removeItem(key) {
			this.guard();
			values.delete(key);
		}
	};
}

/** KEYVIZ with a mount that keeps each board's configuration in `boards`. */
function fakeKeyviz(document, boards) {
	return {
		...KEYVIZ,
		mountKeyviz(container, config) {
			const element = document.createElement('div');
			container.append(element);
			let state = { ...config };
			const controller = {
				element,
				state: () => state,
				layerState: () => state.layerState ?? KEYVIZ.INITIAL_LAYER_STATE,
				view: () => KEYVIZ.buildViewModel(state.model, state.geometry, state.options),
				update(change) {
					state = { ...state, ...change, options: { ...state.options, ...change.options } };
				},
				destroy: () => element.remove()
			};
			boards.set(container, controller);
			return controller;
		}
	};
}

/** The mounted editor's elements, by name. */
function partsOf(root) {
	const [head, help, baseLabel, mapBox, keyLine, actions, undoLine, status] = root.children;
	const [keyName, fingerLabel, homeButton] = keyLine.children;
	const [reset, exportButton, importLabel] = actions.children;
	return {
		head,
		help,
		baseLabel,
		baseSelect: baseLabel.children[0],
		mapBox,
		keyLine,
		keyName,
		fingerLabel,
		fingerSelect: fingerLabel.children[0],
		homeButton,
		reset,
		exportButton,
		importLabel,
		importInput: importLabel.children[1],
		undoLine,
		status
	};
}

/** The drawn board and what a reader does on the editor. */
function handsOn({ mapBox, undoLine }, boards) {
	const board = () => boards.get(mapBox.firstElementChild);
	const view = () => board().view();
	const key = (code) => view().keys.find((candidate) => candidate.source === code);
	return {
		board,
		view,
		key,
		/** Presses a key of the drawn board. */
		press(code) {
			board()
				.state()
				.onKey({ key: key(code), view: view() });
		},
		choose(select, value) {
			select.value = value;
			select.fire('change');
		},
		undo() {
			undoLine.querySelector('button').click();
		}
	};
}

/** A mounted editor and what a reader can reach in it. */
function mountEditor({ FINGERING, document, boards }, mountOptions) {
	const root = document.createElement('section');
	document.body.append(root);
	const api = FINGERING.mount(root, mountOptions);
	const parts = { api, root, ...partsOf(root) };
	return { ...parts, ...handsOn(parts, boards) };
}

/**
 * @param {object} [options] - saved: the storage's text; host: the page's host
 *   store; loading: the document is still being read.
 */
function page(options = {}) {
	const document = createDocument();
	// A browser refuses an empty tag; dom.cjs would build one.
	const createElement = document.createElement;
	document.createElement = (tag) => {
		if (tag === '') throw new SyntaxError('createElement: empty tag');
		return createElement(tag);
	};
	if (options.loading) document.readyState = 'loading';
	const listeners = new Map();
	const storage = memoryStorage(options.saved);
	const boards = new Map();
	const downloads = [];
	const window = {
		_i18n_strings: { ...EN, '_meta.locale': 'en' },
		LAYOUT_ANALYSIS: ENGINE,
		LAYOUT_ANALYSIS_DATA: DATA,
		LAYOUT_ANALYSIS_HOST: options.host && { store: options.host },
		localStorage: storage,
		addEventListener: (type, listener) =>
			listeners.set(type, [...(listeners.get(type) || []), listener])
	};
	window.LAYOUT_ANALYSIS_INFO = load('info_popover.js', 'LAYOUT_ANALYSIS_INFO', {
		window,
		document
	});
	window.LAYOUT_ANALYSIS_UNDO = load('undo_offer.js', 'LAYOUT_ANALYSIS_UNDO', {
		window,
		document
	});
	window.KEYVIZ = fakeKeyviz(document, boards);
	window.LAYOUT_KEYVIZ = load('board/keyviz_board.js', 'LAYOUT_KEYVIZ', { window });
	const FINGERING = load('fingering_editor.js', 'LAYOUT_ANALYSIS_FINGERING', {
		window,
		document,
		Blob,
		URL: {
			createObjectURL(blob) {
				downloads.push({ blob });
				return `blob:${downloads.length}`;
			}
		}
	});

	const editor = (mountOptions) => mountEditor({ FINGERING, document, boards }, mountOptions);

	return {
		FINGERING,
		window,
		document,
		storage,
		downloads,
		editor,
		/** The stored set, parsed; null when nothing is stored. */
		kept: () => (storage.values.has(KEY) ? JSON.parse(storage.values.get(KEY)) : null),
		/** Another page of the site wrote the storage. */
		storageEvent: (key = KEY) =>
			(listeners.get('storage') || []).forEach((listener) => listener({ key }))
	};
}

/** Lets pending promises run. */
const tick = () => new Promise((resolve) => setImmediate(resolve));

module.exports = { page, tick, DATA, ENGINE, EN, KEY };
