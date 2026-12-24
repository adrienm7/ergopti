// apps/ergotype/tests/web/unit/page-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page Fixture
 * DESCRIPTION:
 * Opens the real page.js in a Node vm context, over a minimal DOM written here,
 * with the page's real dependency scripts in the order of index.html: the host
 * bridge, the library, the strings, the corpus files, the words per minute, the
 * typist and the engine. The tests drive it as a visitor or a host does.
 *
 * FEATURES & RATIONALE:
 * 1. The DOM keeps the browser's rules the page relies on: a disabled field
 *    takes no focus and loses the one it has, a select refuses a value it does
 *    not list, setting textContent replaces the children, an empty class name
 *    or an unknown selector throws.
 * 2. Time is the test's: advance() runs the timers, frame() the animation
 *    frames, paint() both as a browser does after a key.
 * 3. The library, corpora and random source are small and chosen here, so each
 *    text is known; the real library is replayed by test-ergotype.cjs.
 * 4. The strings are the real English keys, each worded as its own key and
 *    placeholders (« typing_trainer.next char=a »), so an assertion reads the
 *    key and the values and not a wording a translator may change.
 * 5. keyviz's drawing is replaced by a recorder of what the page asks it (its
 *    labels and geometries are the real bundle's); the browser test draws it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { repoPaths, shared } = require('../integration/repo.cjs');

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
// ======= 2/ Strings =========
// ============================

const ENGLISH = JSON.parse(
	fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
);
const PLACEHOLDER = /\{(\w+)\}/g;

/** The strings of a page, each worded as its key and its placeholders. */
const STRINGS = Object.fromEntries(
	Object.entries(ENGLISH)
		.filter(([key]) => /^(typing_trainer|keyviz|layout_analysis)\./.test(key))
		.map(([key, text]) => {
			const names = [...new Set([...text.matchAll(PLACEHOLDER)].map((match) => match[1]))].sort();
			return [key, `«${[key, ...names.map((name) => `${name}={${name}}`)].join(' ')}»`];
		})
);

/**
 * What the page writes for a key.
 * @param {string} key - A locale key; one that starts with a dot is the trainer's.
 * @param {object} [values] - Its placeholders.
 * @returns {string}
 */
function say(key, values) {
	const full = key.startsWith('.') ? `typing_trainer${key}` : key;
	if (!STRINGS[full]) throw new Error(`fixture: no locale key ${full}`);
	return STRINGS[full].replace(PLACEHOLDER, (hole, name) =>
		values && name in values ? String(values[name]) : hole
	);
}

// ============================
// ======= 3/ DOM =============
// ============================

const VOID_TAGS = new Set(['input']);
const TAG = /<(\/?)([a-z0-9]+)((?:\s+[\w-]+(?:="[^"]*")?)*)\s*\/?>|([^<]+)/g;
const ATTRIBUTE = /([\w-]+)(?:="([^"]*)")?/g;
const FLAGS = ['hidden', 'disabled', 'checked'];

/** A dataset property's attribute name. */
const dataName = (property) =>
	`data-${String(property).replace(/[A-Z]/g, (letter) => `-${letter.toLowerCase()}`)}`;

/** A text node. */
class FakeText {
	constructor(text) {
		this.textContent = text;
		this.parentNode = null;
	}
}

/** Whether a node answers one simple selector: #id, .class, tag or [attribute]. */
function answers(node, selector) {
	const match = /^(?:#([\w-]+)|\.([\w-]+)|([a-z0-9]+)|\[([\w-]+)\])$/.exec(selector);
	if (!match) throw new SyntaxError(`« ${selector} » is not a selector of this DOM`);
	const [, id, name, tag, attribute] = match;
	if (id) return node.id === id;
	if (name) return node.classList.contains(name);
	if (tag) return node.tagName === tag.toUpperCase();
	return node.getAttribute(attribute) !== null;
}

/** An element, with what the page reads and writes. */
class FakeElement {
	constructor(tag, document) {
		this.tagName = tag.toUpperCase();
		this.ownerDocument = document;
		this.childNodes = [];
		this.parentNode = null;
		this.attributes = new Map();
		this.listeners = new Map();
		this.animations = [];
		this.focusCalls = 0;
		this.offsetWidth = 0;
		this.hidden = false;
		this.checked = false;
		this.isDisabled = false;
		this.typedValue = '';
		this.picked = undefined;
		const names = new Set();
		const checked = (name) => {
			if (name === '') throw new SyntaxError('an empty class name');
			return name;
		};
		this.classList = {
			names,
			contains: (name) => names.has(name),
			add: (name) => names.add(checked(name)),
			remove: (name) => names.delete(checked(name)),
			toggle: (name, on) => (on ? names.add(checked(name)) : names.delete(checked(name)))
		};
		this.dataset = new Proxy(
			{},
			{
				get: (_, property) => this.getAttribute(dataName(property)) ?? undefined,
				set: (_, property, value) => (this.setAttribute(dataName(property), value), true),
				deleteProperty: (_, property) => (this.removeAttribute(dataName(property)), true)
			}
		);
	}

	get id() {
		return this.getAttribute('id') ?? '';
	}

	set id(value) {
		this.setAttribute('id', value);
	}

	get className() {
		return [...this.classList.names].join(' ');
	}

	set className(value) {
		this.classList.names.clear();
		for (const name of String(value).split(/\s+/).filter(Boolean)) this.classList.names.add(name);
	}

	get children() {
		return this.childNodes.filter((node) => node instanceof FakeElement);
	}

	get lastChild() {
		return this.childNodes[this.childNodes.length - 1] ?? null;
	}

	get textContent() {
		return this.childNodes.map((node) => node.textContent).join('');
	}

	set textContent(value) {
		const text = value === null ? '' : String(value);
		this.replaceChildren(...(text === '' ? [] : [new FakeText(text)]));
	}

	get isConnected() {
		for (let node = this; node; node = node.parentNode)
			if (node === this.ownerDocument.documentElement) return true;
		return false;
	}

	get disabled() {
		return this.isDisabled;
	}

	// The browser takes the focus from a control that is disabled.
	set disabled(value) {
		this.isDisabled = Boolean(value);
		if (this.isDisabled && this.ownerDocument.activeElement === this)
			this.ownerDocument.activeElement = this.ownerDocument.body;
	}

	get options() {
		return this.children.flatMap((child) =>
			child.tagName === 'OPTGROUP' ? child.children : [child]
		);
	}

	// A select shows its first option until one is picked, and nothing for a
	// value it does not list.
	get value() {
		if (this.tagName !== 'SELECT') return this.typedValue;
		const shown = this.picked === undefined ? this.options[0] : this.picked;
		return shown ? shown.value : '';
	}

	set value(value) {
		if (this.tagName !== 'SELECT') this.typedValue = String(value);
		else this.picked = this.options.find((node) => node.value === String(value)) ?? null;
	}

	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}

	getAttribute(name) {
		return this.attributes.get(name) ?? null;
	}

	removeAttribute(name) {
		this.attributes.delete(name);
	}

	append(...nodes) {
		for (const node of nodes) {
			node.parentNode = this;
			this.childNodes.push(node);
		}
	}

	replaceChildren(...nodes) {
		for (const node of this.childNodes) node.parentNode = null;
		this.childNodes = [];
		this.picked = undefined;
		this.append(...nodes);
	}

	remove() {
		this.parentNode.childNodes = this.parentNode.childNodes.filter((node) => node !== this);
		this.parentNode = null;
	}

	set innerHTML(markup) {
		this.replaceChildren();
		let parent = this;
		for (const [, closes, tag, attributes, text] of markup.matchAll(TAG)) {
			if (text !== undefined) parent.append(new FakeText(text));
			else if (closes) {
				if (parent.tagName !== tag.toUpperCase()) throw new Error(`unexpected </${tag}>`);
				parent = parent.parentNode;
			} else {
				const node = new FakeElement(tag, this.ownerDocument);
				for (const [, name, value] of attributes.matchAll(ATTRIBUTE)) {
					if (name === 'class') node.className = value;
					else if (FLAGS.includes(name)) node[name] = true;
					else node.setAttribute(name, value ?? '');
				}
				parent.append(node);
				if (!VOID_TAGS.has(tag)) parent = node;
			}
		}
		if (parent !== this) throw new Error(`<${parent.tagName}> is not closed`);
	}

	querySelectorAll(selector) {
		return this.children.flatMap((child) => [
			...(answers(child, selector) ? [child] : []),
			...child.querySelectorAll(selector)
		]);
	}

	querySelector(selector) {
		return this.querySelectorAll(selector)[0] ?? null;
	}

	closest(selector) {
		for (let node = this; node; node = node.parentNode) if (answers(node, selector)) return node;
		return null;
	}

	addEventListener(type, listener) {
		if (!this.listeners.has(type)) this.listeners.set(type, []);
		this.listeners.get(type).push(listener);
	}

	/**
	 * Sends an event to the element's listeners.
	 * @returns {{defaultPrevented: boolean, results: any[]}} The event, and what
	 *   each listener returned (an async listener's promise).
	 */
	dispatch(type, init) {
		const event = {
			type,
			target: this,
			defaultPrevented: false,
			preventDefault() {
				this.defaultPrevented = true;
			},
			...init
		};
		event.results = (this.listeners.get(type) ?? []).map((listener) => listener(event));
		return event;
	}

	focus() {
		this.focusCalls += 1;
		const document = this.ownerDocument;
		const before = document.activeElement;
		if (this.isDisabled || before === this) return;
		document.activeElement = this;
		if (before instanceof FakeElement) before.dispatch('blur');
		this.dispatch('focus');
	}

	animate(frames, timing) {
		this.animations.push({ frames, timing });
	}
}

/** A document with its html, head and body. */
function fakeDocument() {
	const document = {
		readyState: 'complete',
		title: '',
		currentScript: null,
		listeners: new Map(),
		createElement: (tag) => new FakeElement(tag, document),
		createTextNode: (text) => new FakeText(text),
		getElementById: (id) => document.documentElement.querySelector(`#${id}`),
		addEventListener: FakeElement.prototype.addEventListener,
		dispatch: FakeElement.prototype.dispatch
	};
	document.documentElement = new FakeElement('html', document);
	document.documentElement.lang = 'en';
	document.head = new FakeElement('head', document);
	document.body = new FakeElement('body', document);
	document.documentElement.append(document.head, document.body);
	document.activeElement = document.body;
	return document;
}

// ============================
// ======= 4/ Data ============
// ============================

const FINGERS = ['lp', 'lr', 'lm', 'li', 'lt', 'rt', 'ri', 'rm', 'rr', 'rp'];

/** The Lab's data the page reads: a small library, two fingerings and the corpora. */
function sampleData() {
	const text = (name) => ({
		path: `texts/${name}.txt`,
		sha256: '0',
		bytes: 1,
		format: 'text',
		restore_dead_key_pairs: false,
		strip_sentence_numbers: false
	});
	const literature = (id, title, extra) => ({
		id,
		title,
		language: 'fr',
		kind: 'literature',
		licence: 'Public domain',
		source: `${title}'s shelf`,
		script: `_generated/corpus_${id}.js`,
		text: text(id),
		...extra
	});
	const words = (id, extra) => ({
		id,
		title: id,
		language: 'fr',
		kind: 'words',
		licence: 'CC BY 3.0',
		script: `_generated/corpus_${id}.js`,
		...extra
	});
	return {
		schema_version: 1,
		scancodes: { KeyA: 30 },
		model: {
			fingers: FINGERS,
			fingerings: {
				standard: {
					KeyQ: 'lp',
					KeyA: 'lp',
					KeyS: 'lr',
					KeyD: 'lm',
					KeyF: 'li',
					Space: 'lt',
					AltRight: 'rt',
					KeyJ: 'ri',
					KeyK: 'rm',
					Period: 'rr'
				},
				// A fingering without the left index, for the finger drill's default.
				right: { KeyD: 'rp', KeyJ: 'ri', KeyK: 'rm', Space: 'rt' }
			}
		},
		geometry: Object.fromEntries(
			Object.entries({
				KeyQ: 2,
				KeyA: 3,
				KeyS: 3,
				KeyD: 3,
				KeyF: 3,
				KeyJ: 3,
				KeyK: 3,
				Period: 4
			}).map(([code, row]) => [code, { iso: { row } }])
		),
		corpora: [
			literature('fr_swann', 'Swann'),
			words('fr_other_words'),
			words('fr_books_words'),
			literature('fr_bovary', 'Bovary'),
			literature('en_alice', 'Alice', { language: 'en' }),
			literature('fr_shared', 'Shared', { licence: 'CC BY-SA 4.0' }),
			literature('fr_news', 'News', { kind: 'news' }),
			literature('fr_counts', 'Counts', { text: undefined })
		],
		layouts: [
			{
				id: 'ergopti',
				name: 'Ergopti',
				origin: 'registry',
				fingering: 'standard',
				rows: {
					KeyQ: ['b', 'B', null, null],
					KeyA: ['a', 'A', 'æ', 'Æ'],
					KeyS: ['s', 'S', null, null],
					KeyD: ['e', 'E', '€', null],
					KeyF: ['t', 'T', null, null],
					KeyJ: ['n', 'N', null, null],
					KeyK: [{ dead: 'circ' }, "'", null, null],
					Period: ['.', ':', null, null],
					// A key no finger is given, and one whose AltGr level types.
					IntlRo: ['z', 'Z', null, null],
					Tab: [null, null, 'x', null],
					Space: [' ', ' ', null, null]
				},
				dead: { circ: { ' ': '^', e: 'ê', a: 'â' } }
			},
			{
				id: 'zeta',
				name: 'Zeta',
				origin: 'registry',
				fingering: 'right',
				geometry: 'ansi',
				rows: {
					KeyD: ['a', 'A', null, null],
					KeyJ: ['e', 'E', null, null],
					KeyK: ['s', 'S', null, null]
				}
			},
			{
				id: 'azerty',
				name: 'Azerty',
				origin: 'reference',
				fingering: 'standard',
				geometry: 'iso',
				rows: { KeyQ: ['a', 'A', null, null], KeyD: ['e', 'E', null, null] }
			},
			// Only names, as the site gives most of the library until one is chosen.
			{ id: 'thin', name: 'Thin', origin: 'library' },
			{ id: 'slim', name: 'Slim', origin: 'library' }
		]
	};
}

/** What the site's layouts script gives the layouts that are only names. */
const WHOLE = [
	{ id: 'thin', fingering: 'standard', rows: { KeyA: ['e', 'E', null, null] } },
	{ id: 'slim', fingering: 'standard', rows: { KeyA: ['s', 'S', null, null] } }
];

/** The words corpus's tables: « ba » is the most frequent, and not the first listed. */
const TABLES = {
	words: { se: 3, ba: 9, sa: 5 },
	bigrams: { se: 2, ba: 8 },
	chars: { s: 1, a: 9, t: 1 }
};

// ============================
// ======= 5/ Page ============
// ============================

/** Lets every promise already settled run its reactions. */
async function settle() {
	for (let turn = 0; turn < 3; turn++) await new Promise((resolve) => setImmediate(resolve));
}

/** The timers and animation frames of a page, moved by the test. */
function fakeClock() {
	const timers = new Map();
	let frames = [];
	let next = 0;
	const clock = {
		now: 1000,
		timers,
		pendingFrames: () => frames.length,
		intervals: () => [...timers.values()].filter((timer) => timer.every !== null).length,
		add(run, delay, repeats) {
			const wait = Number(delay) || 0;
			timers.set(++next, { run, at: clock.now + wait, every: repeats ? wait : null });
			return next;
		},
		clear: (id) => timers.delete(id),
		request: (run) => frames.push(run),
		/** Moves the time on, running each timer when it is due. */
		advance(ms) {
			const end = clock.now + ms;
			for (;;) {
				const due = [...timers].filter(([, timer]) => timer.at <= end);
				if (!due.length) break;
				const [id, timer] = due.reduce((a, b) => (b[1].at < a[1].at ? b : a));
				clock.now = Math.max(clock.now, timer.at);
				if (timer.every === null) timers.delete(id);
				else timer.at += timer.every;
				timer.run();
			}
			clock.now = end;
		},
		/** Runs the animation frames asked for so far. */
		frame() {
			const ready = frames;
			frames = [];
			for (const run of ready) run(clock.now);
		}
	};
	return clock;
}

/** An attribute observer that reports what its options ask, when told to. */
function observerClass(observers) {
	return class {
		constructor(callback) {
			this.callback = callback;
		}

		observe(target, options) {
			if (options.attributeFilter && options.attributes === false)
				throw new TypeError('an attribute filter needs attributes');
			observers.push({ target, options, callback: this.callback });
		}
	};
}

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
	const clock = fakeClock();
	const observers = [];
	const listeners = [];
	const stored = new Map();
	const board = { mounts: [], updates: [] };
	const errors = [];
	const texts = { 'texts/fr_swann.txt': 'ab.', 'texts/fr_bovary.txt': 'sa.' };
	const fetched = [];
	const prefs = { ...(options.text === undefined ? {} : { drill: 'text' }), ...options.prefs };
	const page = { document, root, clock, board, errors, texts, fetched, random: () => 0 };
	if (options.text !== undefined) texts['texts/fr_swann.txt'] = options.text;
	if (typeof options.prefs === 'string') stored.set('ergopti.typing_trainer.v1', options.prefs);
	else if (Object.keys(prefs).length)
		stored.set('ergopti.typing_trainer.v1', JSON.stringify(prefs));
	page.calm = options.calm ?? true;
	const refused = () => {
		throw new Error('the storage is blocked');
	};

	const globals = {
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
		localStorage: {
			getItem: options.blockedStorage ? refused : (key) => stored.get(key) ?? null,
			setItem: options.blockedStorage ? refused : (key, value) => stored.set(key, value)
		},
		addEventListener: (type, listener, how) =>
			listeners.push({ type, listener, once: Boolean(how && how.once) }),
		fetch: async (url) => {
			fetched.push(url);
			const body = await texts[url.slice(ORIGIN.length)];
			return { ok: body !== undefined, text: async () => body };
		},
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
	const context = vm.createContext(globals);
	vm.runInContext('var window = globalThis;', context);
	context.pageRandom = () => page.random();
	vm.runInContext('Math.random = () => pageRandom();', context);
	const run = ({ url, script }) => {
		document.currentScript = { src: options.inlined ? '' : url };
		script.runInContext(context);
		document.currentScript = null;
	};
	// The popover's own markup waits for DOMContentLoaded: this page never opens one.
	document.readyState = 'loading';
	DEPENDENCIES.forEach(run);
	document.readyState = 'complete';

	const $ = (id) => {
		const node = document.getElementById(id);
		if (!node) throw new Error(`fixture: the page has no #${id}`);
		return node;
	};
	Object.assign(page, {
		window: context,
		$,
		field: () => $('tr-input'),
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
		/** The keyviz options last given to the board. */
		drawn: () => (board.updates.at(-1) ?? board.mounts.at(-1).config).options,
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
			context.LAYOUT_ANALYSIS_LIBRARY.fill(plain(WHOLE));
			node.onload();
			await settle();
		},
		start: () => run(PAGE)
	});
	if (options.before) options.before(context, page);
	page.start();
	if (options.wait !== false) await settle();
	return page;
}

/** A value of the page's context as one of this realm, undefined entries dropped. */
const plain = (value) => JSON.parse(JSON.stringify(value));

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

/** A framing page's document, for the trainer the site frames. */
function framingDocument() {
	return fakeDocument();
}

module.exports = {
	DEFAULT_LABELS,
	ORIGIN,
	STRINGS,
	TABLES,
	framingDocument,
	getGeometry,
	openPage,
	plain,
	say,
	settle,
	uncaught
};
