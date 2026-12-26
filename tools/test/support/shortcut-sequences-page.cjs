// tools/test/support/shortcut-sequences-page.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequences Page Harness
 * DESCRIPTION:
 * Runs the shortcut sequence page scripts (the pure twins and the editor page)
 * in a vm sandbox over a small DOM, with a recording host and a manual clock.
 *
 * FEATURES & RATIONALE:
 * 1. Every script is handed to vm whole and unchanged, under its own path.
 * 2. The elements keep a tree, so a redraw removes the old controls and
 *    getElementById finds only what is on the page.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const { fillCatalogue } = require('../../lib/product/products.cjs');

const UI = shared('ui');
const EDITOR = path.join(UI, 'shortcut_sequences_editor');
const BRIDGE = 'shortcut_sequences_bridge';
const CORE_FILES = [
	path.join(UI, '_generated', 'shortcut_sequences_data.js'),
	path.join(UI, 'shortcut_sequences.js')
];
const ENGINE_FILE = path.join(UI, 'shortcut_sequences_engine.js');
const RECORDER_FILE = path.join(UI, 'shortcut_sequences_recorder.js');
const PAGE_FILES = [
	path.join(UI, 'host_bridge.js'),
	path.join(UI, '_generated', 'key_names.js'),
	path.join(UI, 'key_names.js'),
	path.join(UI, '_generated', 'config_keys.js'),
	...CORE_FILES,
	RECORDER_FILE,
	path.join(EDITOR, 'words.js'),
	path.join(EDITOR, 'step_controls.js'),
	path.join(EDITOR, 'script.js')
];

const STRINGS = fillCatalogue(
	JSON.parse(fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'en.json'), 'utf8'))
);

/** The English text of a key with its placeholders filled; throws on a missing key. */
function T(key, values = {}) {
	if (typeof STRINGS[key] !== 'string') throw new Error('no English text for ' + key);
	return STRINGS[key].replace(/\{(\w+)\}/g, (whole, name) =>
		name in values ? String(values[name]) : whole
	);
}

/** Runs one whole source file in a sandbox. */
function run(sandbox, file) {
	vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: file });
}

/** A sandbox whose window is itself, with the files run in order. */
function sandboxOf(files, globals = {}) {
	const sandbox = { ...globals };
	sandbox.window = sandbox;
	vm.createContext(sandbox);
	for (const file of files) run(sandbox, file);
	return sandbox;
}

/** A value of the sandbox as plain data of this realm. */
const plain = (value) => (value === undefined ? value : JSON.parse(JSON.stringify(value)));

/** One element of the small DOM. */
class Node {
	constructor(document, tag) {
		this.document = document;
		this.tagName = tag.toUpperCase();
		this.id = '';
		this.className = '';
		this.type = '';
		this.hidden = false;
		this.disabled = false;
		this.checked = false;
		this.selected = false;
		this.open = false;
		this.attributes = {};
		this.children = [];
		this.listeners = {};
		this.parent = null;
		this.focused = 0;
		this.ownText = '';
		this.ownValue = '';
	}
	get textContent() {
		return this.ownText + this.children.map((child) => child.textContent).join('');
	}
	set textContent(value) {
		this.ownText = String(value);
		this.children = [];
	}
	get firstChild() {
		return this.children[0] || null;
	}
	get value() {
		if (this.tagName !== 'SELECT') return this.ownValue;
		const chosen = this.children.filter((child) => child.selected).pop() || this.children[0];
		return chosen ? chosen.ownValue : '';
	}
	set value(next) {
		if (this.tagName !== 'SELECT') {
			this.ownValue = String(next);
			return;
		}
		for (const child of this.children) child.selected = child.ownValue === String(next);
	}
	appendChild(child) {
		child.parent = this;
		this.children.push(child);
		return child;
	}
	setAttribute(name, value) {
		this.attributes[name] = String(value);
		if (name === 'id') this.id = String(value);
	}
	getAttribute(name) {
		return name in this.attributes ? this.attributes[name] : null;
	}
	addEventListener(type, handler) {
		(this.listeners[type] = this.listeners[type] || []).push(handler);
	}
	focus() {
		this.focused += 1;
		this.document.activeElement = this;
	}
	/** Fires an event on this element and returns it. */
	fire(type, extra = {}) {
		const event = makeEvent(type, this, extra);
		for (const handler of this.listeners[type] || []) handler(event);
		return event;
	}
	/** Every element under this one, in document order. */
	all() {
		return this.children.flatMap((child) => [child, ...child.all()]);
	}
	/** Elements under this one with a tag name. */
	byTag(tag) {
		return this.all().filter((node) => node.tagName === tag.toUpperCase());
	}
}

/** An event that records what the page did with it. */
function makeEvent(type, target, extra) {
	const event = {
		type,
		target,
		timeStamp: 0,
		prevented: false,
		stopped: false,
		preventDefault() {
			event.prevented = true;
		},
		stopPropagation() {
			event.stopped = true;
		},
		...extra
	};
	return event;
}

/** The document of the editor's index.html: every element with an id, flat under body. */
function makeDocument() {
	const document = { listeners: {} };
	document.body = new Node(document, 'body');
	document.activeElement = null;
	document.createElement = (tag) => new Node(document, tag);
	// As in a browser, the empty id names no element.
	document.getElementById = (id) =>
		(id && document.body.all().find((node) => node.id === id)) || null;
	document.addEventListener = (type, handler) => {
		(document.listeners[type] = document.listeners[type] || []).push(handler);
	};
	document.fire = (type, extra = {}) => {
		const event = makeEvent(type, document.body, extra);
		for (const handler of document.listeners[type] || []) handler(event);
		return event;
	};
	const html = fs.readFileSync(path.join(EDITOR, 'index.html'), 'utf8');
	for (const match of html.matchAll(/<(\w+)([^>]*?)\bid="([^"]+)"([^>]*)>/g)) {
		const node = new Node(document, match[1]);
		node.id = match[3];
		const attributes = match[2] + match[4];
		node.hidden = /\shidden\b/.test(attributes);
		node.disabled = /\sdisabled\b/.test(attributes);
		document.body.appendChild(node);
	}
	return document;
}

/** A state a host sends, with the given fields replaced. */
function hostState(changes = {}) {
	const { settings, ...rest } = changes;
	return {
		session: 'session-1',
		platform: 'linux',
		bindings: [],
		settings: {
			double_tap_window_ms: 300,
			next_key_timeout_ms: 1500,
			hint_delay_ms: 500,
			unknown_continuation: 'pass',
			show_hints: true,
			leader: '',
			...settings
		},
		presets: {
			double_tap_window_ms: [200, 300, 400],
			next_key_timeout_ms: [1000, 1500, 2000],
			hint_delay_ms: [0, 500]
		},
		groups: {},
		claimed: [],
		free_roles: ['shift', 'alt'],
		layout_switch: { pairs: [], stopped: false },
		slots: [],
		...rest
	};
}

/** One binding as the host lists it. */
function binding(trigger, changes = {}) {
	return {
		trigger,
		action: 'act',
		label: 'Do the thing',
		swallow: false,
		scope: 'all',
		apps: [],
		shipped: false,
		changed: true,
		...changes
	};
}

/**
 * Loads the editor page. `state` (when given) is delivered as the host's answer.
 * @returns {object} The page: sandbox, messages, el, text, send, click, keys, clock.
 */
function loadEditor(state, { strings = STRINGS } = {}) {
	const messages = [];
	const timers = new Map();
	let nextTimer = 0;
	const document = makeDocument();
	const page = sandboxOf(PAGE_FILES, {
		document,
		console,
		setTimeout: (fn, ms) => {
			timers.set(++nextTimer, { fn, ms });
			return nextTimer;
		},
		clearTimeout: (id) => timers.delete(id),
		_i18n_strings: strings,
		webkit: {
			messageHandlers: { [BRIDGE]: { postMessage: (message) => messages.push(plain(message)) } }
		}
	});
	const el = (id) => {
		const node = document.getElementById(id);
		if (!node) throw new Error('no element ' + id);
		return node;
	};
	const api = {
		window: page,
		document,
		messages,
		timers,
		el,
		find: (id) => document.getElementById(id),
		text: (id) => el(id).textContent,
		/** The text of each child of an element. */
		items: (id) => el(id).children.map((child) => child.textContent),
		send: (next) => page.receiveShortcutSequences(next),
		last: () => messages[messages.length - 1],
		/** Changes a control's value and fires its change event. */
		choose(id, value) {
			el(id).value = value;
			return el(id).fire('change');
		},
		check(id, value) {
			el(id).checked = value;
			return el(id).fire('change');
		},
		click: (id) => el(id).fire('click'),
		/** Runs the pending timers. */
		elapse() {
			const due = [...timers.values()];
			timers.clear();
			for (const timer of due) timer.fn();
		}
	};
	if (state) api.send(state);
	return api;
}

module.exports = {
	STRINGS,
	T,
	CORE_FILES,
	ENGINE_FILE,
	RECORDER_FILE,
	sandboxOf,
	plain,
	hostState,
	binding,
	loadEditor
};
