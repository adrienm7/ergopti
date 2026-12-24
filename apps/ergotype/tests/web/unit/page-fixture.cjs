// apps/ergotype/tests/web/unit/page-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page Fixture
 * DESCRIPTION:
 * Opens the real page.js in a Node vm context, over a minimal DOM,
 * with the page's real dependency scripts in the order of index.html: the host
 * bridge, the library, the strings, the corpus files, the words per minute, the
 * typist and the engine. The tests drive it as a visitor or a host does.
 *
 * FEATURES & RATIONALE:
 * 1. Time is the test's: advance() runs the timers, frame() the animation
 *    frames, paint() both as a browser does after a key.
 * 2. The document is page-dom.cjs's, the library, corpora and strings are
 *    page-data.cjs's; the real library is replayed by test-ergotype.cjs.
 * 3. keyviz's drawing is replaced by a recorder of what the page asks it (its
 *    labels and geometries are the real bundle's); the browser test draws it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { repoPaths, shared } = require('../integration/repo.cjs');
const { STRINGS, TABLES, WHOLE, sampleData, say, sayNext } = require('./page-data.cjs');
const { fakeClock, fakeDocument, observerClass } = require('./page-dom.cjs');

// ============================
// ======= 1/ Scripts =========
// ============================

const ORIGIN = 'https://trainer.test/';
const ENGINE = repoPaths.abs('ergotype.engine', 'src', 'common', 'engine');

/** Compiles one script once for every page of a test file. */
function compiled(file, url) {
	return { url, script: new vm.Script(fs.readFileSync(file, 'utf8'), { filename: file }) };
}

const DEPENDENCIES = [
	...[
		'host_bridge.js',
		'layout_analysis/board/library_layouts.js',
		'layout_analysis/info_popover.js',
		'layout_analysis/shortcut_typing/shortcut_typing.js',
		'layout_analysis/corpus_files.js',
		'metrics_wpm.js',
		'layout_try/typing.js'
	].map((name) => compiled(shared('ui', ...name.split('/')), `${ORIGIN}ui/${name}`)),
	...['keys.js', 'drills.js', 'session.js', 'stats.js', 'board.js'].map((name) =>
		compiled(path.join(ENGINE, name), `${ORIGIN}ui/ergotype/${name}`)
	)
];
const PAGE = compiled(
	path.join(__dirname, '../../../src/web/page.js'),
	`${ORIGIN}ui/ergotype/page.js`
);

const keyvizContext = vm.createContext({ console, process });
compiled(shared('ui', '_generated', 'keyviz_bundle.js')).script.runInContext(keyvizContext);
const { DEFAULT_LABELS, getGeometry } = vm.runInContext('KEYVIZ', keyvizContext);

// ============================
// ======= 2/ Globals =========
// ============================

const PREFS_KEY = 'ergopti.typing_trainer.v1';

/** Lets every promise already settled run its reactions. */
async function settle() {
	for (let turn = 0; turn < 3; turn++) await new Promise((resolve) => setImmediate(resolve));
}

/** A value of the page's context as one of this realm, undefined entries dropped. */
const plain = (value) => JSON.parse(JSON.stringify(value));

/** The visitor's storage, with the choices the test gives; it may be blocked. */
function storage(stored, { prefs, text, blockedStorage }) {
	const choices = { ...(text === undefined ? {} : { drill: 'text' }), ...prefs };
	if (typeof prefs === 'string') stored.set(PREFS_KEY, prefs);
	else if (Object.keys(choices).length) stored.set(PREFS_KEY, JSON.stringify(choices));
	const refused = () => {
		throw new Error('the storage is blocked');
	};
	return {
		getItem: blockedStorage ? refused : (key) => stored.get(key) ?? null,
		setItem: blockedStorage ? refused : (key, value) => stored.set(key, value)
	};
}

/** The browser's globals the page and its scripts read. */
function browserGlobals(page, options) {
	const { document, clock, listeners, observers, errors, fetched, texts } = page;
	return {
		process,
		console: { ...console, error: (...args) => errors.push(args) },
		document,
		location: { search: options.search ?? '', href: `${ORIGIN}ui/ergotype/index.html` },
		URL,
		URLSearchParams,
		TextDecoder,
		atob,
		crypto: globalThis.crypto,
		frameElement: null,
		innerWidth: 1200,
		innerHeight: 900,
		performance: { now: () => clock.now },
		setTimeout: (run, delay) => clock.add(run, delay, false),
		clearTimeout: clock.clear,
		setInterval: (run, delay) => clock.add(run, delay, true),
		clearInterval: clock.clear,
		requestAnimationFrame: clock.request,
		matchMedia: (query) => ({
			matches: query === '(prefers-reduced-motion: reduce)' && page.calm
		}),
		MutationObserver: observerClass(observers),
		localStorage: storage(page.stored, options),
		addEventListener: (type, listener, how) =>
			listeners.push({ type, listener, once: Boolean(how && how.once) }),
		fetch: async (url) => {
			fetched.push(url);
			const body = await texts[url.slice(ORIGIN.length)];
			return { ok: body !== undefined, text: async () => body };
		}
	};
}

/** The trainer's data and strings, and a board that writes down what it is asked. */
function trainerGlobals({ board }, options) {
	const globals = {
		KEYVIZ: {
			DEFAULT_LABELS,
			getGeometry,
			mountKeyviz(container, config) {
				board.mounts.push({ container, config });
				return { update: (change) => board.updates.push(change) };
			}
		},
		LAYOUT_ANALYSIS_DATA: sampleData(),
		LAYOUT_ANALYSIS_CORPORA:
			options.tables === null ? {} : { fr_books_words: options.tables ?? TABLES },
		_i18n_strings: { ...STRINGS }
	};
	globals.LAYOUT_ANALYSIS_DATA.layouts_script = '../layout_analysis/_generated/layouts.js';
	if (options.data) options.data(globals.LAYOUT_ANALYSIS_DATA);
	return globals;
}

// ============================
// ======= 3/ Handle ==========
// ============================

/** What a test reads on the page. */
function readings(page) {
	const { document, board, stored } = page;
	const $ = (id) => {
		const node = document.getElementById(id);
		if (!node) throw new Error(`fixture: the page has no #${id}`);
		return node;
	};
	return {
		$,
		field: () => $('tr-input'),
		/** The id of the control that holds the keyboard, « body » when none does. */
		holder: () => document.activeElement && (document.activeElement.id || 'body'),
		text: (id) => $(id).textContent,
		/** A saved choice, or all of them. */
		saved: () => JSON.parse(stored.get('ergopti.typing_trainer.v1')),
		/** What is typed, wrong, expected and left of the text. */
		progress: () => $('tr-text').childNodes.map((node) => node.textContent),
		/** The live measures, as shown. */
		stats: () =>
			$('tr-stats')
				.querySelectorAll('dd')
				.map((node) => node.textContent),
		/** The options of a list: [value, words]. */
		list: (id) => $(id).options.map((node) => [node.value, node.textContent]),
		/** Runs the scripts the page asked for, by address, as the browser loads them. */
		wanted: () => document.head.children.map((node) => node.src),
		script: (end) => document.head.children.find((node) => node.src.endsWith(end)),
		/** The keyviz options last given to the board. */
		drawn: () => (board.updates.at(-1) ?? board.mounts.at(-1).config).options,
		/** The classes the board was last asked to give each key. */
		marks: () =>
			Object.fromEntries(
				Object.entries(plain(page.drawn().keys))
					.filter(([, key]) => key.classes)
					.map(([code, key]) => [code, key.classes])
			)
	};
}

/** What a visitor, a driver or the browser does to the page. */
function gestures(page) {
	const { $, document, clock, listeners, observers } = page;
	return {
		/** Picks a value in a control, as the visitor does. */
		pick(id, value) {
			const node = $(id);
			if (typeof value === 'boolean') node.checked = value;
			else node.value = value;
			return node.dispatch('change');
		},
		click: (id) => $(id).dispatch('click'),
		/** Presses a key in the field. */
		down(code, how = {}) {
			const { mods = [], ...init } = how;
			return $('tr-input').dispatch('keydown', {
				code,
				key: code,
				isComposing: false,
				repeat: false,
				shiftKey: false,
				ctrlKey: false,
				altKey: false,
				metaKey: false,
				getModifierState: (name) => mods.includes(name),
				...init
			});
		},
		up: (code) => $('tr-input').dispatch('keyup', { code }),
		/** The text a system or a driver puts in the field. */
		insert: (data, inputType = 'insertText') =>
			$('tr-input').dispatch('beforeinput', { data, inputType }),
		/** Presses and releases a key per code. */
		press(...codes) {
			for (const code of codes) {
				page.down(code);
				page.up(code);
			}
		},
		/** Sends an event to the window's listeners. */
		windowEvent(type, init) {
			for (const entry of listeners.filter((item) => item.type === type)) {
				if (entry.once) listeners.splice(listeners.indexOf(entry), 1);
				entry.listener({ type, ...init });
			}
		},
		/** One painted frame: the animation frames, then the timers due at once. */
		paint() {
			clock.frame();
			clock.advance(0);
		},
		/** Changes an attribute of the root element and tells its observers. */
		rootAttribute(name, value) {
			document.documentElement.setAttribute(name, value);
			for (const { target, options: asked, callback } of observers)
				if (
					target === document.documentElement &&
					asked.attributes &&
					asked.attributeFilter.includes(name)
				)
					callback([]);
		},
		/** The layouts script arrives, its layouts complete the library. */
		async layoutsArrive() {
			const node = page.script('layouts.js');
			page.window.LAYOUT_ANALYSIS_LIBRARY.fill(plain(WHOLE));
			node.onload();
			await settle();
		}
	};
}

// ============================
// ======= 4/ Page ============
// ============================

/**
 * Opens the trainer.
 * @param {object} [options]
 * @param {string} [options.search] - The address's query.
 * @param {object|string} [options.prefs] - The visitor's stored choices.
 * @param {boolean} [options.blockedStorage] - A browser that refuses its storage.
 * @param {boolean} [options.inlined] - A host that inlines its scripts (no address).
 * @param {boolean} [options.calm] - prefers-reduced-motion.
 * @param {string} [options.text] - Drills this text, as « Swann ».
 * @param {function(object): void} [options.data] - Changes the Lab's data.
 * @param {object|null} [options.tables] - The words corpus's tables, null when not loaded.
 * @param {function(object): void} [options.before] - Changes the globals before page.js runs.
 * @param {boolean} [options.wait] - false: returns before the first text is ready.
 * @returns {Promise<object>} The page's handle.
 */
async function openPage(options = {}) {
	const document = fakeDocument();
	const root = document.createElement('main');
	root.id = 'typing-trainer';
	document.body.append(root);
	const page = {
		document,
		root,
		clock: fakeClock(),
		observers: [],
		listeners: [],
		stored: new Map(),
		board: { mounts: [], updates: [] },
		errors: [],
		fetched: [],
		texts: { 'texts/fr_swann.txt': options.text ?? 'ab.', 'texts/fr_bovary.txt': 'sa.' },
		calm: options.calm ?? true,
		random: () => 0
	};
	const context = vm.createContext({
		...browserGlobals(page, options),
		...trainerGlobals(page, options),
		pageRandom: () => page.random()
	});
	vm.runInContext('var window = globalThis; Math.random = () => pageRandom();', context);
	page.window = context;
	Object.assign(page, readings(page));
	Object.assign(page, gestures(page));
	const run = ({ url, script }) => {
		document.currentScript = { src: options.inlined ? '' : url };
		script.runInContext(context);
		document.currentScript = null;
	};
	// The popover's own markup waits for DOMContentLoaded: this page never opens one.
	document.readyState = 'loading';
	DEPENDENCIES.forEach(run);
	document.readyState = 'complete';
	if (options.before) options.before(context, page);
	run(PAGE);
	if (options.wait !== false) await settle();
	return page;
}

/**
 * Runs a step whose failure the page leaves to the browser's console: an async
 * function nobody waits for.
 * @param {function(): any} step
 * @returns {Promise<any[]>} The reasons of the promises left rejected.
 */
async function uncaught(step) {
	const runners = process.listeners('unhandledRejection');
	const reasons = [];
	const collect = (reason) => reasons.push(reason);
	process.removeAllListeners('unhandledRejection');
	process.on('unhandledRejection', collect);
	try {
		await step();
		await settle();
	} finally {
		process.removeListener('unhandledRejection', collect);
		for (const runner of runners) process.on('unhandledRejection', runner);
	}
	return reasons;
}

module.exports = {
	DEFAULT_LABELS,
	ORIGIN,
	TABLES,
	fakeDocument,
	getGeometry,
	openPage,
	plain,
	say,
	sayNext,
	settle,
	uncaught
};
