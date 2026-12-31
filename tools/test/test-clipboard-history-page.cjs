// tools/test/test-clipboard-history-page.cjs

/**
 * ==============================================================================
 * MODULE: Clipboard History Page Tests
 * DESCRIPTION:
 * Executes the shipped clipboard history (common/ui/clipboard_history) with a
 * small DOM and the real host bridge, as the three hosts load it: the page asks
 * the host for its copies, shows the pinned one first and a sensitive one
 * hidden, pastes with Enter, a digit or a second click, pastes several with the
 * chosen join, offers the parts of a copy and a link without its trackers, asks
 * before forgetting everything, steps back with Escape one level at a time,
 * closes when the window loses the focus and refuses another session's message.
 * Every key the page names exists in the 21 locales.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');
const { loadSearchStatus } = require('./support/search-status-page.cjs');

const { fillCatalogue } = require('../lib/product/products.cjs');
const { abs } = require('../lib/repo-paths.cjs');
const Dom = require('./support/listbox-page-dom.cjs');

const UI = abs('ergoptia.shared', 'ui');
const PAGE = path.join(UI, 'clipboard_history');
const LOCALES = abs('ergoptia.shared', 'core/i18n/data/locales');
const HTML = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
const SCRIPTS = [...HTML.matchAll(/<script src="([a-z_/]+\.js)"/g)].map((match) => match[1]);
const RULES = JSON.parse(
	fs.readFileSync(abs('clipboard.package', 'catalog', 'common', 'clipboard.json'), 'utf8')
);
const STRINGS = fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES, 'en.json'), 'utf8')));
const SESSION = 'clipboard_history-1';
const TRACKED = 'https://example.com/a?utm_source=mail&id=42';

/** One copy as the host sends it. */
const clip = (id, text, more = {}) => ({
	id,
	at: Date.now() - id * 60000,
	pinned: false,
	name: '',
	group: '',
	rank: 0,
	sensitive: false,
	app: 'browser',
	label: 'Browser',
	length: text.length,
	text,
	...more
});

const CLIPS = [
	clip(1, `See ${TRACKED} or write to me@example.com`),
	clip(2, TRACKED),
	clip(3, 'by the sea', { app: 'notes', label: 'Notes' }),
	clip(4, 'hunter2-secret', { sensitive: true }),
	clip(5, 'Best regards', { pinned: true, name: 'Signature' }),
	clip(6, '', { length: 0, picture: { mime: 'image/png', bytes: 2048 } })
];

/** The page's elements: those of its HTML by id, then the rows it adds. */
function elementsOf(documentOf) {
	const elements = {};
	const made = (tag) => Dom.element(tag, documentOf);
	for (const [whole, tag, id] of HTML.matchAll(/<(\w+)[^>]*?\bid="([^"]+)"[^>]*>/g)) {
		elements[id] = made(tag);
		elements[id].id = id;
		elements[id].hidden = /\shidden[\s>]/.test(whole);
	}
	const row = (id) => elements.copies.children.find((child) => child.id === id) || null;
	return { elements, made, found: (id) => elements[id] || row(id) };
}

/** The realm of a page: what a WebView gives it, with its messages and listeners kept. */
function realm({ messages, listeners, documentOf }) {
	const { elements, made, found } = elementsOf(documentOf);
	const listen = (where) => (name, callback) =>
		(listeners[where][name] = listeners[where][name] || []).push(callback);
	const sandbox = {
		document: {
			body: made('body'),
			documentElement: {},
			readyState: 'complete',
			getElementById: found,
			createElement: made,
			querySelector: () => null,
			querySelectorAll: () => [],
			addEventListener: listen('document')
		},
		navigator: {},
		console,
		TextDecoder,
		Intl,
		atob: (value) => Buffer.from(value, 'base64').toString('binary'),
		addEventListener: listen('window'),
		_i18n_strings: STRINGS,
		_i18n_locale: 'en',
		__i18n_base: 'https://preview/data/locales/',
		fetch: () => Promise.resolve({ ok: true, json: () => Promise.resolve(STRINGS) }),
		webkit: {
			messageHandlers: {
				clipboard_history_bridge: {
					postMessage: (message) => messages.push(JSON.parse(JSON.stringify(message)))
				}
			}
		}
	};
	sandbox.window = sandbox;
	return { sandbox, elements };
}

/** Loads the shipped page in a realm of its own and hands it one state. */
function open(state = {}) {
	const messages = [];
	const listeners = { document: {}, window: {} };
	const { sandbox, elements } = realm({
		messages,
		listeners,
		documentOf: () => sandbox.document
	});
	vm.createContext(sandbox);
	const settle = loadSearchStatus(sandbox);
	for (const file of ['host_bridge.js', 'page_locale.js', 'i18n.js'])
		vm.runInContext(fs.readFileSync(path.join(UI, file), 'utf8'), sandbox, { filename: file });
	for (const file of SCRIPTS)
		vm.runInContext(fs.readFileSync(path.join(PAGE, file), 'utf8'), sandbox, { filename: file });
	const receive = (more) =>
		sandbox.receiveClipboardHistory({
			session: SESSION,
			clips: CLIPS,
			usage: { count: CLIPS.length, letters: 90, pictures: 1, bytes: 2048, stored: true },
			clean: false,
			undo: 0,
			keys: { modifier: 'ctrl', modifier_label: 'Ctrl+' },
			...more
		});
	const asked = messages.slice();
	receive({ rules: RULES, ...state });
	const fire = (list, event) =>
		(list || []).forEach((callback) => callback({ preventDefault() {}, ...event }));
	const bubble = (type, event) => fire(listeners.document[type], event);
	return {
		el: elements,
		messages,
		asked,
		receive,
		sandbox,
		settle,
		last: () => messages[messages.length - 1],
		rows: () => elements.copies.children,
		/** Presses a key in the field, then lets it reach the document, as a browser does. */
		key(key, more = {}) {
			const event = { key, target: elements.search, ...more };
			fire(elements.search.listeners.keydown, { ...event, currentTarget: elements.search });
			bubble('keydown', event);
		},
		click(node, more = {}) {
			for (let at = node; at; at = at.parent)
				fire(at.listeners.click, { ...more, target: node, currentTarget: at });
			bubble('click', { ...more, target: node });
		},
		type(text) {
			elements.search.value = text;
			fire(elements.search.listeners.input, { target: elements.search });
		},
		blur: () => fire(listeners.window.blur, {})
	};
}

const paste = (items, join = '') => ({ action: 'paste', session: SESSION, items, join });

test('the page asks the host, then lists the pinned copy first and hides a sensitive one', () => {
	const page = open();
	assert.deepEqual(page.asked, ['ready']);
	const texts = page.rows().map((row) => row.textContent);
	assert.equal(texts.length, CLIPS.length);
	assert.match(texts[0], /^Signature/);
	assert.ok(!texts.some((text) => text.includes('hunter2')), 'a sensitive copy is not readable');
	page.type('hunter2');
	assert.equal(page.rows().length, 0, 'nor does the search tell what it holds');
	page.type('');
	page.click(page.rows()[4]);
	assert.ok(!page.el['detail-text'].textContent.includes('hunter2'));
	page.click(page.el.show);
	assert.equal(page.el['detail-text'].textContent, 'hunter2-secret');
});

test('the list comes after a heading that counts it, so that Orca can leave it', () => {
	const main = HTML.slice(HTML.indexOf('<main>')).replace(/<!--[\s\S]*?-->/g, '');
	const [first, second] = [...main.matchAll(/<\w+[^>]*?\bid="([^"]+)"/g)].map((match) => match[1]);
	assert.deepEqual([first, second], ['copies-title', 'copies']);
	const page = open();
	assert.equal(page.el['copies-title'].textContent, `Copies: ${CLIPS.length}`);
	page.type('sea');
	assert.equal(page.el['copies-title'].textContent, 'Copies: 1');
});

test('Enter, a digit and a second click paste one copy, once', () => {
	const enter = open();
	enter.key('ArrowDown');
	enter.key('Enter');
	enter.key('Enter');
	assert.deepEqual(enter.messages.slice(1), [paste([{ id: 1 }])]);

	const digit = open();
	digit.key('3', { code: 'Digit3', ctrlKey: true });
	assert.deepEqual(digit.last(), paste([{ id: 2 }]));

	const click = open();
	click.click(click.rows()[3]);
	assert.equal(click.messages.length, 1, 'the first click only shows the copy');
	click.click(click.rows()[3]);
	assert.deepEqual(click.last(), paste([{ id: 3 }]));
});

test('several copies are pasted together, in the order chosen, with the chosen join', () => {
	const page = open();
	page.key('ArrowDown');
	page.key('ArrowDown');
	page.key('Enter', { shiftKey: true });
	page.click(page.rows()[3], { ctrlKey: true });
	assert.equal(page.el.chosen.hidden, false);
	const join = RULES.joins.find((one) => one.id === 'comma');
	page.click(page.el['join-list'].children.find((one) => one.dataset.value === join.id));
	page.key('Enter');
	assert.deepEqual(page.last(), paste([{ id: 2 }, { id: 3 }], join.text));
});

test('a part is pasted alone, and a link without its trackers when asked', () => {
	const page = open();
	page.key('ArrowDown');
	const parts = page.el['part-list'].children;
	assert.deepEqual(
		parts.map((part) => part.dataset.text),
		[TRACKED, 'me@example.com']
	);
	page.click(parts[1]);
	assert.deepEqual(page.last(), paste([{ text: 'me@example.com' }]));

	const cleaned = open({ clean: true });
	cleaned.key('3', { code: 'Digit3', ctrlKey: true });
	assert.deepEqual(cleaned.last(), paste([{ text: 'https://example.com/a?id=42' }]));
});

test('forgetting everything is asked twice', () => {
	const page = open();
	page.click(page.el.forget);
	assert.equal(page.messages.length, 1);
	page.key('Escape');
	assert.equal(page.el.confirm.hidden, true);
	assert.equal(page.messages.length, 1, 'Escape leaves the question, not the window');
	page.click(page.el.forget);
	page.click(page.el['forget-now']);
	assert.deepEqual(page.last(), { action: 'forget', session: SESSION });
});

test('Escape steps back one level, and leaving the window closes it once', () => {
	const page = open();
	page.type('sea');
	page.key('Escape');
	assert.equal(page.el.search.value, '');
	assert.equal(page.messages.length, 1);
	page.key('Escape');
	page.blur();
	assert.deepEqual(page.messages.slice(1), [{ action: 'cancel', session: SESSION }]);
});

test('another session is refused, and memory only is said', () => {
	const page = open({ usage: { count: 1, letters: 1, pictures: 0, bytes: 0, stored: false } });
	assert.equal(page.el['memory-only'].hidden, false);
	page.receive({ session: 'clipboard_history-0', clips: [] });
	assert.equal(page.rows().length, CLIPS.length);
	page.receive({ clips: [] });
	assert.equal(page.rows().length, 0);
	assert.equal(page.el.status.textContent, STRINGS['clipboard_history.empty']);
});

test('every key the page names exists in every locale', () => {
	const sources = [HTML, ...SCRIPTS.map((file) => fs.readFileSync(path.join(PAGE, file), 'utf8'))];
	const named = new Set(
		sources.flatMap((source) => source.match(/clipboard_history(?:\.[a-z_]+)+(?![a-z_.])/g) || [])
	);
	assert.ok(named.size > 30, `only ${named.size} keys found: the search went blind`);
	for (const file of fs.readdirSync(LOCALES).filter((name) => name.endsWith('.json'))) {
		const strings = JSON.parse(fs.readFileSync(path.join(LOCALES, file), 'utf8'));
		for (const key of named) assert.ok(strings[key], `${file}: ${key}`);
		for (const join of RULES.joins) assert.ok(strings[`clipboard_history.join.${join.id}`]);
	}
});
