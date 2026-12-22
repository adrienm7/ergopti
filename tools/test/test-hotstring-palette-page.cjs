// tools/test/test-hotstring-palette-page.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Page Tests
 * DESCRIPTION:
 * Executes the shipped hotstring palette (_shared/ui/hotstring_palette) with a
 * small DOM and the real host bridge, as the three hosts load it: the first
 * opening lists the user's hotstrings first, the search keeps an exact trigger
 * first, Enter inserts once with the session and the history, → opens the
 * actions, the modifier with a digit inserts one of the first nine and lights
 * the keycaps, the up arrow recalls a past search, « # » offers pills that Tab
 * accepts, « pause 15 » is sent as a pause, a password manager's clipboard is
 * never shown, Escape steps back level by level, a blur closes the window and
 * a stale host message is refused. Every key the page names exists in the 21
 * locales.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/products.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const shared = require('../lib/repo-paths.cjs').abs('ergoptia.shared');
const page = path.join(shared, 'ui/hotstring_palette');
const html = fs.readFileSync(path.join(page, 'index.html'), 'utf8');
// The page's own scripts, in its order: search.js and its parts, then page/ and script.js.
const pageScripts = [...html.matchAll(/<script src="([a-z_/]+\.js)"/g)].map((m) => m[1]);
const script = pageScripts.map((file) => fs.readFileSync(path.join(page, file), 'utf8')).join('\n');
const LOCALES = path.join(shared, 'core/i18n/data/locales');
const strings = fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES, 'en.json'), 'utf8')));

let sandbox;

/** A minimal element: text, attributes, children, listeners, classes and focus. */
function element(tag) {
	const classes = new Set();
	const node = {
		tag,
		id: '',
		className: '',
		dataset: {},
		attributes: {},
		children: [],
		listeners: {},
		hidden: false,
		dir: '',
		text: '',
		value: '',
		type: '',
		tabIndex: 0,
		selectionStart: 0,
		classList: {
			add: (name) => classes.add(name),
			remove: (name) => classes.delete(name),
			contains: (name) => classes.has(name)
		},
		set textContent(value) {
			this.text = String(value);
			this.children = [];
		},
		get textContent() {
			return this.text + this.children.map((child) => child.textContent).join('');
		},
		get firstChild() {
			return this.children[0] || null;
		},
		setAttribute(name, value) {
			this.attributes[name] = String(value);
		},
		getAttribute(name) {
			return name in this.attributes ? this.attributes[name] : null;
		},
		removeAttribute(name) {
			delete this.attributes[name];
		},
		appendChild(child) {
			child.parent = this;
			this.children.push(child);
		},
		addEventListener(name, callback) {
			(this.listeners[name] = this.listeners[name] || []).push(callback);
		},
		focus() {
			sandbox.document.activeElement = this;
		},
		closest(selector) {
			for (let at = this; at; at = at.parent) {
				if (selector === 'li[role="option"]' && at.attributes.role === 'option') return at;
				if (selector === '[role="menuitem"]' && at.attributes.role === 'menuitem') return at;
				if (selector === 'button.pill' && at.tag === 'button' && /\bpill\b/.test(at.className))
					return at;
			}
			return null;
		}
	};
	return node;
}

const elements = {};
for (const match of html.matchAll(/<(\w+)[^>]*\bid="([^"]+)"[^>]*>/g)) {
	elements[match[2]] = element(match[1]);
	elements[match[2]].id = match[2];
	elements[match[2]].hidden = /\shidden[\s>]/.test(match[0]);
}
const body = element('body');
const documentListeners = {};
const windowListeners = {};
const messages = [];
sandbox = {
	document: {
		body,
		getElementById: (id) => elements[id],
		createElement: element,
		querySelector: () => null,
		readyState: 'complete',
		querySelectorAll: () => [],
		documentElement: {},
		addEventListener(name, callback) {
			(documentListeners[name] = documentListeners[name] || []).push(callback);
		}
	},
	navigator: {},
	console,
	TextDecoder,
	atob: (value) => Buffer.from(value, 'base64').toString('binary'),
	_i18n_strings: strings,
	__i18n_base: 'https://preview/data/locales/',
	_i18n_locale: 'en',
	fetch: () => Promise.resolve({ ok: true, json: () => Promise.resolve(strings) }),
	webkit: {
		messageHandlers: {
			hotstring_palette_bridge: { postMessage: (message) => messages.push(message) }
		}
	}
};
sandbox.window = sandbox;
sandbox.addEventListener = (name, callback) =>
	(windowListeners[name] = windowListeners[name] || []).push(callback);
vm.createContext(sandbox);
for (const file of ['host_bridge.js', 'page_locale.js', 'i18n.js'])
	vm.runInContext(fs.readFileSync(path.join(shared, 'ui', file), 'utf8'), sandbox);
for (const file of pageScripts)
	vm.runInContext(fs.readFileSync(path.join(page, file), 'utf8'), sandbox, { filename: file });

/** Fires one listener set of an element. */
function fire(node, name, event = {}) {
	for (const callback of node.listeners[name] || [])
		callback({ preventDefault() {}, currentTarget: node, target: node, ...event });
}
/** Presses a key in the search field, the caret at its end. */
function key(name, extra = {}) {
	elements.search.selectionStart = elements.search.value.length;
	fire(elements.search, 'keydown', { key: name, ...extra });
}
/** Presses a key anywhere on the page. */
function pageKey(event, kind = 'keydown') {
	for (const callback of documentListeners[kind] || []) callback({ preventDefault() {}, ...event });
}
/** Types a query into the search field. */
function type(text) {
	elements.search.value = text;
	fire(elements.search, 'input');
}
/** The last message the page posted, as plain data. */
const last = () => JSON.parse(JSON.stringify(messages[messages.length - 1]));
const rows = () => elements.results.children;
const triggers = () => rows().map((row) => row.children[0].text);
const activeTrigger = () =>
	rows().find((row) => row.attributes['aria-selected'] === 'true').children[0].text;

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
	},
	{
		id: 's3',
		trigger: 'sigle★',
		output: 'sigle',
		category: 'magickey',
		category_label: 'Magic key'
	}
];
/** The host's state for the session, with overrides. */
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
		clipboard: { concealed: true },
		...extra
	};
}
/** Makes the page ready for the next action, as a host refusal does. */
function release() {
	sandbox.receiveHotstringPalette(hostState({ notice: 'hotstring_palette.refused' }));
}

assert.deepEqual(messages, ['ready'], 'the page asks for its catalogue once loaded');
sandbox.receiveHotstringPalette(hostState());
assert.deepEqual(
	triggers(),
	[',sig', 'cv★', 'eme★', 'sigle★'],
	'the first opening lists the user’s hotstrings first'
);
assert.equal(sandbox.document.activeElement, elements.search, 'the field takes the keyboard');
assert.equal(rows()[0].children[3].text, 'Ctrl+1', 'the first nine results carry their keycap');
assert.equal(
	rows()[0].children[2].text,
	strings['hotstring_palette.personal'],
	'a personal row says so'
);
assert.match(elements.hint.text, /Ctrl\+1…9/, 'the hint names the host’s modifier');

// An exact trigger comes first, the rest keeps the host order.
type('sigle');
assert.deepEqual(triggers(), ['sigle★'], 'the trigger word finds « sigle★ »');
type('sig');
assert.deepEqual(triggers(), [',sig', 'sigle★'], '« sig » finds « ,sig » first');
type('eme');
assert.deepEqual(triggers(), ['eme★'], 'an unaccented search finds « ème »');

// Enter inserts the active result once, with its session and the history.
type('cv');
key('Enter');
assert.deepEqual(last(), { action: 'insert', session: SESSION, id: 's1', history: ['cv', 'sig'] });
const count = messages.length;
key('Enter');
assert.equal(messages.length, count, 'an action is sent once until the host answers');
release();
assert.equal(elements.status.text, strings['hotstring_palette.refused'], 'a refusal is announced');

// The arrows move the active result and the field then names it.
type('');
key('ArrowDown');
assert.equal(activeTrigger(), 'cv★');
assert.equal(elements.search.attributes['aria-activedescendant'], 'result-1');

// The list takes the focus with the same keys, and leaves the field named by itself.
assert.match(html, /id="results"[^>]*role="listbox"[^>]*tabindex="0"/, 'Tab reaches the list');
const listKey = (name) => fire(elements.results, 'keydown', { key: name });
fire(elements.search, 'focus');
listKey('End');
assert.equal(activeTrigger(), 'sigle★', 'End names the last result');
assert.equal(elements.results.attributes['aria-activedescendant'], 'result-3');
assert.equal(elements.search.attributes['aria-activedescendant'], undefined);
listKey('ArrowDown');
assert.equal(activeTrigger(), ',sig', 'the arrows wrap');
listKey('Home');
listKey('ArrowDown');
listKey(' ');
assert.deepEqual([last().action, last().id], ['insert', 's1'], 'Space inserts from the list');
release();

// → opens the actions of the active result; its items insert, copy, edit, share.
key('ArrowRight');
assert.equal(elements.actions.hidden, false, '→ opens the actions');
const items = elements['action-list'].children.map((item) => item.dataset.action);
assert.deepEqual(items, ['insert', 'copy', 'edit', 'share']);
assert.equal(sandbox.document.activeElement, elements['action-list'].children[0]);
fire(elements['action-list'], 'keydown', { key: 'ArrowDown' });
fire(elements['action-list'], 'keydown', {
	key: 'Enter',
	target: elements['action-list'].children[1]
});
assert.equal(last().action, 'copy');
assert.equal(last().id, 's1');
release();
pageKey({ key: 'Escape' });
assert.equal(elements.actions.hidden, true, 'Escape closes the actions first');
assert.equal(sandbox.document.activeElement, elements.search);

// The modifier lights the keycaps; with a digit it inserts that result.
type('');
pageKey({ key: 'Control', ctrlKey: true, code: 'ControlLeft' });
assert.equal(body.classList.contains('modifier-held'), true, 'the keycaps light up');
pageKey({ key: '&', ctrlKey: true, code: 'Digit2' });
assert.equal(last().action, 'insert');
assert.equal(last().id, 's1', 'the physical second digit inserts the second result');
pageKey({ key: 'Control', ctrlKey: false }, 'keyup');
assert.equal(body.classList.contains('modifier-held'), false, 'and go dark when it is released');
release();
pageKey({ key: '1', metaKey: true, code: 'Digit1' });
assert.equal(last().action, 'insert', 'the other modifier inserts nothing');
assert.equal(last().id, 's1');

// The up arrow in an empty field recalls the past searches.
type('');
key('ArrowUp');
assert.equal(elements.search.value, 'cv', 'the most recent search first');
key('ArrowUp');
assert.equal(elements.search.value, 'sig');
key('ArrowDown');
assert.equal(elements.search.value, 'cv');
key('ArrowDown');
assert.equal(elements.search.value, '', 'and back to an empty field');

// « # » offers the categories; Tab accepts the first.
type('#pe');
assert.equal(elements.pills.hidden, false);
assert.deepEqual(
	elements.pills.children.slice(1).map((pill) => pill.text),
	['#Personal']
);
key('Tab');
assert.equal(elements.search.value, '#personal ');
assert.deepEqual(triggers(), [',sig']);

// « pause 15 » is a command, sent as minutes.
type('pause 15');
assert.equal(rows().length, 1);
assert.match(rows()[0].text, /15/);
key('Enter');
assert.equal(last().action, 'pause');
assert.equal(last().minutes, 15);
release();

// A password manager's clipboard is never shown in the New form.
fire(elements['btn-new'], 'click');
assert.equal(elements.create.hidden, false);
assert.equal(elements['create-output'].value, '', 'the concealed text is not shown');
assert.equal(elements['create-note'].text, strings['hotstring_palette.new.concealed']);
fire(elements.create, 'submit');
assert.equal(last().action, 'pause', 'an empty form sends nothing');
elements['create-trigger'].value = 'brb';
elements['create-output'].value = 'be right back';
fire(elements.create, 'submit');
assert.deepEqual(
	{ action: last().action, trigger: last().trigger, output: last().output },
	{ action: 'create', trigger: 'brb', output: 'be right back' }
);
sandbox.receiveHotstringPalette(hostState({ notice: 'hotstring_palette.new.refused' }));
assert.equal(
	elements.status.text,
	strings['hotstring_palette.new.refused'],
	'a refused creation is announced'
);
pageKey({ key: 'Escape' });
sandbox.receiveHotstringPalette(hostState({ clipboard: { text: 'hello' } }));
fire(elements['btn-new'], 'click');
assert.equal(elements['create-output'].value, 'hello', 'a plain clipboard fills the text');
pageKey({ key: 'Escape' });
assert.equal(elements.create.hidden, true, 'Escape closes the form');

// A message from another session is refused.
sandbox.receiveHotstringPalette(hostState({ session: 'stale', entries: [] }));
type('');
assert.equal(rows().length, 4, 'a stale state is ignored');

// Escape clears the search, then closes; a blur closes too.
type('cv');
pageKey({ key: 'Escape' });
assert.equal(elements.search.value, '');
pageKey({ key: 'Escape' });
assert.equal(last().action, 'cancel');
release();
for (const callback of windowListeners.blur || []) callback({});
assert.equal(last().action, 'cancel', 'leaving the window closes it');

// A key the script builds from a prefix is listed whole below.
const keysNamed = new Set(
	[...script.matchAll(/'(hotstring_palette\.[a-z_.]+)'/g)]
		.map((m) => m[1])
		.filter((name) => !name.endsWith('.'))
);
for (const match of html.matchAll(/data-i18n(?:-placeholder)?="([^"]+)"/g)) keysNamed.add(match[1]);
for (const action of ['insert', 'copy', 'edit', 'share'])
	keysNamed.add(`hotstring_palette.action.${action}`);
for (const file of fs.readdirSync(LOCALES).filter((name) => name.endsWith('.json'))) {
	const catalogue = JSON.parse(fs.readFileSync(path.join(LOCALES, file), 'utf8'));
	for (const name of keysNamed)
		assert.equal(typeof catalogue[name], 'string', `${file} names ${name}`);
}
console.log(
	'PASS hotstring palette page (search, keys, actions, pills, history, pause, clipboard, 21 locales)'
);
