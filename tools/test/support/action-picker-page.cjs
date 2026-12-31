// tools/test/support/action-picker-page.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker Page Harness
 * DESCRIPTION:
 * Runs the shared picker page in a vm over a small DOM built from its own
 * index.html: a real tree, focus, bubbling events and the host's message
 * handler, so a test drives the page as a user does and reads what the user
 * sees and what the host receives.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { loadSearchStatus } = require('./search-status-page.cjs');
const { FakeElement, FakeDocument } = require('./action-picker-dom.cjs');
const { appPath } = require('../../lib/paths.cjs');

const UI = (...parts) => appPath('common', 'ui', ...parts);
const SCRIPT = UI('action_picker', 'script.js');
const HTML = fs.readFileSync(UI('action_picker', 'index.html'), 'utf8');
const VOCABULARY = JSON.parse(
	fs.readFileSync(appPath('common', 'shortcuts', 'data', 'actions', 'send_keys.json'), 'utf8')
);
const SOURCES = ['_generated/value_check.js', 'program_parameter.js', 'host_bridge.js'].map(
	(name) => ({
		name: UI(name),
		text: fs.readFileSync(UI(name), 'utf8')
	})
);

// ============================================================
// 1/ What a host sends
// ============================================================

const PARAMETER_STRINGS = {
	back: 'Back',
	save: 'Save',
	captureKey: 'Press a key',
	captureShortcut: 'Press a shortcut',
	prompts: { text: 'Text to type', key: 'Key to press', shortcut: 'Chord to press' },
	errors: {
		text: 'Bad text',
		key: 'Bad key',
		shortcut: 'Bad shortcut',
		llm_prompt: 'Bad prompt',
		llm_vision: 'Bad vision',
		llm_language: 'Bad language',
		program: 'Bad program'
	},
	promptLabel: 'Profile',
	countLabel: 'Predictions',
	countDefault: 'Menu ({1})',
	visionProviderLabel: 'Backend',
	visionModelLabel: 'Model',
	visionModelDefault: 'Default: {1}',
	visionModelRequired: 'Model needed',
	languageLabel: 'Language',
	programExecutableLabel: 'Program',
	programArgumentsLabel: 'Arguments',
	programAddLabel: 'Add argument',
	programRemoveLabel: 'Remove'
};

/** A catalogue with three levels of headings, a grayed row and a special row. */
const ITEMS = [
	{ type: 'heading', level: 1, text: 'Typing' },
	{ type: 'action', id: 'type_text', label: 'Type a text', parameter: 'text' },
	{ type: 'heading', level: 2, text: 'Keys' },
	{ type: 'action', id: 'backspace', label: 'Erase' },
	{ type: 'action', id: 'press_key', label: 'Press a key', parameter: 'key' },
	{ type: 'heading', level: 2, text: 'Chords' },
	{ type: 'action', id: 'press_chord', label: 'Press a chord', parameter: 'shortcut' },
	{ type: 'heading', level: 1, text: 'System' },
	{ type: 'action', id: 'lock', label: 'Lock screen' },
	{ type: 'action', id: 'sleep', label: 'Sleep', disabled: true, hint: 'Missing tool' }
];

/** The host's init payload, with every field named. */
function payload(overrides = {}) {
	return {
		title: 'Pick an action',
		label: 'Right click',
		current: 'lock',
		allowNative: false,
		nativeLabel: 'Native',
		noneLabel: 'Nothing',
		searchPlaceholder: 'Search an action',
		noResults: 'Nothing matches',
		cancelLabel: 'Cancel',
		editCurrentLabel: 'Edit',
		items: ITEMS,
		sendVocabulary: VOCABULARY,
		parameterStrings: PARAMETER_STRINGS,
		executableSyntax: 'posix',
		commandIsPrimary: false,
		...overrides
	};
}

// ============================================================
// 2/ The page
// ============================================================

/**
 * Loads the page and fires DOMContentLoaded.
 * @returns {Object} The handles a test drives the page with.
 */
function loadPage() {
	const document = new FakeDocument(HTML);
	const posted = [];
	const timers = [];
	const context = {
		document,
		console,
		setTimeout: (run, delay) => timers.push({ run, delay }),
		webkit: {
			messageHandlers: {
				action_picker_bridge: { postMessage: (message) => posted.push(message) }
			}
		}
	};
	vm.createContext(context);
	vm.runInContext('var window = this;', context);
	for (const source of SOURCES) vm.runInContext(source.text, context, { filename: source.name });
	const settle = loadSearchStatus(context);
	vm.runInContext(fs.readFileSync(SCRIPT, 'utf8'), context, { filename: SCRIPT });
	document.context = context;
	document.dispatch('DOMContentLoaded', {});
	const el = (id) => document.getElementById(id);
	const page = { context, document, posted, timers, el, settle };
	/** Messages posted since the last call, copied out of the page's realm. */
	page.sent = () => JSON.parse(JSON.stringify(posted.splice(0)));
	page.init = (overrides) => {
		context.init(payload(overrides));
		return page;
	};
	/** Sends a keydown from the focused element and returns the event. */
	page.press = (key, extra = {}) => {
		const target = extra.target || document.activeElement;
		const event = {
			key,
			keyCode: 0,
			preventDefault() {
				this.defaultPrevented = true;
			},
			defaultPrevented: false,
			...extra
		};
		target.dispatch('keydown', event);
		return event;
	};
	/** Types into a field: its value, the caret after it, then the input event. */
	page.typeInto = (id, value) => {
		el(id).type(value);
		el(id).dispatch('input', {});
	};
	page.rows = () => el('list').findAll((node) => node.attributes.role === 'option');
	page.row = (id) => page.rows().find((row) => row.dataset.id === id);
	page.labels = () => page.rows().map((row) => row.querySelector('.row-label').textContent);
	page.headings = () => el('list').findAll((node) => /^H\d$/.test(node.tagName));
	page.foldButton = (text) =>
		el('list').findAll((node) => node.tagName === 'BUTTON' && node.textContent === text)[0];
	page.active = () => page.rows().filter((row) => row.classList.contains('active'));
	/** Opens the editor of an action through a click on its row. */
	page.edit = (id) => {
		page.row(id).click();
		return page;
	};
	return page;
}

module.exports = { loadPage, payload, ITEMS, PARAMETER_STRINGS, VOCABULARY, FakeElement };
