// tools/test/ui-pages/support/mutation-keyboards-editor-page.cjs

/**
 * ==============================================================================
 * MODULE: Keyboards Editor Page Harness
 * DESCRIPTION:
 * Runs the keyboards editor (_shared/ui/keyboards_editor/) outside a browser:
 * its real index.html, key names, word and key modules in one vm context, a
 * recording host, and a drawing double that keeps what it was asked to draw.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { Document, dispatch, plain } = require('./mutation-user-workflows-document.cjs');

const BRIDGE_NAME = 'keyboards_editor_bridge';
const PAGE_SCRIPTS = [
	'host_bridge.js',
	'_generated/key_names.js',
	'key_names.js',
	'layer_editor/_generated/layer_data.js',
	'layer_editor/layer_model.js',
	'keyboard_map/model.js',
	'keyboard_map/words.js',
	'keyboards_editor/keys.js',
	'keyboards_editor/script.js'
];

/** @param {string} name A file of _shared/ui. @returns {string} Its text. */
const readUi = (name) => fs.readFileSync(shared('ui', ...name.split('/')), 'utf8');

/** The texts that carry values; every other key reads as itself. */
const STRINGS = {
	'common.label_value': '{1}: {2}',
	'keyboards_editor.numbered': 'number {number}',
	'keyboards_editor.disconnected': '{name} (away)',
	'layout_editor.board.hold': 'Ho\u00ADld'
};

/** The keys the drawing double has: three with a code, one without. */
const DRAWN = [
	{ id: 'KeyA', code: 'KeyA' },
	{ id: 'KeyS', code: 'KeyS' },
	{ id: 'ControlLeft', code: 'ControlLeft' },
	{ id: 'logo' }
];

const LEVELS = {
	base: { KeyA: 'q', KeyS: 's', KeyD: 'd' },
	shift: { KeyA: 'Q', KeyS: 'S', KeyD: 'D' }
};

/** The host's state of one built-in keyboard, with the fields given over it. */
const state = (extra = {}) => ({
	session: 's1',
	platform: 'linux',
	layout: { id: 'layout' },
	levels: LEVELS,
	holds: [
		{ kind: 'modifier', id: 'ctrl', label: 'Control' },
		{ kind: 'layer', id: 'nav:one', label: 'Navigation' }
	],
	connected: [],
	keyboards: [{ id: 'built_in', name: '', keys: [], chords: [] }],
	...extra
});

/** @returns {object} What a test does with the page: read it, press it, send it a state. */
function controls({ document, sandbox, context, messages, drawings }) {
	const page = {
		document,
		window: sandbox,
		context,
		messages,
		drawings,
		byId(id) {
			const found = document.getElementById(id);
			if (!found) throw new Error(`no #${id} in the page`);
			return found;
		},
		take: () => messages.splice(0),
		/** The last drawing asked for. */
		board: () => drawings[drawings.length - 1].config,
		keys: () => plain(page.board().options.keys),
		/** Sends the host's state. */
		receive(extra) {
			sandbox.receiveKeyboards(state(extra));
			return page;
		},
		click: (id, init) => dispatch(page.byId(id), 'click', init),
		change(id, value) {
			const target = page.byId(id);
			if (value !== undefined) target.value = value;
			return dispatch(target, 'change');
		},
		tick(id, checked) {
			page.byId(id).checked = checked;
			return dispatch(page.byId(id), 'change');
		},
		fire: (id, type, init) => dispatch(page.byId(id), type, init),
		options: (id) => page.byId(id).children.map((node) => [node.value, node.textContent]),
		status: () => [page.byId('status').textContent, page.byId('status').className],
		lines: () =>
			page.byId('list').children.map((line) => line.children.map((cell) => cell.textContent))
	};
	return page;
}

/** @returns {object} The page, up to its « ready » message. */
function loadPage() {
	const document = new Document(readUi('keyboards_editor/index.html'));
	const byTag = document.querySelector.bind(document);
	// The one selector with a descendant the page asks for.
	document.querySelector = (selector) =>
		selector === '#list button'
			? document.getElementById('list').querySelector('button')
			: byTag(selector);
	// As in a browser, the body holds the focus when no control does.
	const body = { id: '' };
	Object.defineProperty(document, 'activeElement', {
		get() {
			return this.focused && this.focused.isConnected ? this.focused : body;
		}
	});
	const element = Object.getPrototypeOf(document.createElement('p'));
	Object.defineProperty(element, 'labels', {
		configurable: true,
		get() {
			return this.ownerDocument.root.descendants.filter(
				(node) => node.tag === 'label' && node.htmlFor === this.id
			);
		}
	});
	const messages = [];
	const drawings = [];
	const sandbox = withMutant({
		document,
		console: {
			error(...parts) {
				throw new Error(parts.map(String).join(' '));
			}
		},
		webkit: {
			messageHandlers: {
				[BRIDGE_NAME]: { postMessage: (message) => messages.push(plain(message)) }
			}
		},
		_i18n_strings: STRINGS,
		KEYVIZ: {
			platformGeometry: (platform) => (platform === 'macos' ? 'apple_iso' : 'iso'),
			getGeometry: (form) => ({ name: `<${form}>` })
		},
		LAYOUT_KEYVIZ: {
			shippedGeometry: (form, options) => ({ form, options: plain(options), keys: DRAWN }),
			cellsModel: (layout, ...rest) => ({ layout, rest: plain(rest) }),
			draw: (target, config) => drawings.push({ target, config })
		}
	});
	sandbox.window = sandbox;
	const context = vm.createContext(sandbox);
	for (const file of PAGE_SCRIPTS) vm.runInContext(readUi(file), context, { filename: file });

	return controls({ document, sandbox, context, messages, drawings });
}

/** The page on its first state, the « ready » message taken. */
function openPage(extra) {
	const page = loadPage();
	page.take();
	page.receive(extra);
	page.take();
	return page;
}

// What several test files say: three keyboards, the messages posted and the shape of one.
const SET = {
	id: 'built_in',
	name: '',
	keys: [
		{
			code: 'KeyA',
			tap: 'copy',
			label: 'Copy',
			native: false,
			hold: { kind: 'layer', id: 'nav:one' }
		}
	],
	chords: [{ name: 'ctrl_KeyS', action: 'paste', label: 'Paste' }]
};
const USB = { id: 'usb1', name: 'Desk', connected: true, keys: [], chords: [] };
const AWAY = { id: 'usb2', name: '', connected: false, keys: [], chords: [] };

const messages = (page) => page.take();
const from = (action, rest) => ({ session: 's1', action, ...rest });

module.exports = { AWAY, DRAWN, SET, USB, from, loadPage, messages, openPage, state };
