// tools/test/mutation/lib/onboarding-dom.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Mutation Harness
 * DESCRIPTION:
 * Runs the first-run wizard's page scripts, from the tree the test sits in,
 * against a small DOM and fake host, in a context that carries `process` so a
 * mutation run can switch its mutants on. The catalogue, the import sources and
 * the reading preferences are fixtures the caller chooses.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../../lib/repo-paths.cjs');

const PAGE = repoPaths.abs('ergoptia.shared', 'ui/onboarding');
const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
const SCRIPTS = [
	'widgets_step.js',
	'import_step_view.js',
	'import_step.js',
	'control_example.js',
	'practice_step_view.js',
	'practice_step.js',
	'script.js'
].map((name) => {
	const filename = path.join(PAGE, name);
	return new vm.Script(fs.readFileSync(filename, 'utf8'), { filename });
});

/** A DOM element, as far as the wizard uses one. */
class El {
	constructor(tag, id) {
		this.tag = tag;
		this.id = id || '';
		this.kids = [];
		this.own = '';
		this.listeners = {};
		this.attrs = {};
		this.dataset = {};
		this.names = new Set();
		this.flags = {};
		this.scrollTop = 0;
		this.focused = 0;
		this.scrolled = [];
		const names = this.names;
		this.classList = {
			add: (...list) => list.forEach((name) => names.add(name)),
			remove: (...list) => list.forEach((name) => names.delete(name)),
			contains: (name) => names.has(name),
			toggle: (name, force) => {
				const on = force === undefined ? !names.has(name) : !!force;
				if (on) names.add(name);
				else names.delete(name);
				return on;
			}
		};
	}

	get children() {
		return this.kids;
	}

	get textContent() {
		return this.own + this.kids.map((kid) => kid.textContent).join('');
	}

	set textContent(value) {
		this.kids = [];
		this.own = String(value);
	}

	set innerHTML(value) {
		this.textContent = value;
		this.raw = undefined;
	}

	get className() {
		return [...this.names].join(' ');
	}

	set className(value) {
		this.names.clear();
		String(value)
			.split(/\s+/)
			.filter(Boolean)
			.forEach((name) => this.names.add(name));
	}

	// A select shows its first option until told otherwise, and nothing for a
	// value none of its options has.
	get value() {
		if (this.raw !== undefined) return this.raw;
		return this.tag === 'select' && this.kids.length > 0 ? this.kids[0].value : '';
	}

	set value(value) {
		const text = String(value);
		if (this.tag !== 'select') this.raw = text;
		else this.raw = this.kids.some((kid) => kid.value === text) ? text : '';
	}

	addEventListener(type, fn) {
		(this.listeners[type] = this.listeners[type] || []).push(fn);
	}

	fire(type) {
		(this.listeners[type] || []).slice().forEach((fn) => fn({ target: this }));
	}

	appendChild(child) {
		this.kids.push(child);
		return child;
	}

	setAttribute(name, value) {
		this.attrs[name] = String(value);
	}

	removeAttribute(name) {
		delete this.attrs[name];
	}

	querySelectorAll(selector) {
		const wanted = selector.split('.').filter(Boolean);
		return this.kids.flatMap((kid) => [
			...(wanted.every((name) => kid.names.has(name)) ? [kid] : []),
			...kid.querySelectorAll(selector)
		]);
	}

	querySelector(selector) {
		return this.querySelectorAll(selector)[0] || null;
	}

	focus() {
		this.focused += 1;
	}

	scrollIntoView(options) {
		this.scrolled.push(JSON.parse(JSON.stringify(options)));
	}
}

// As in a real DOM, these properties read back as booleans.
for (const flag of ['checked', 'disabled', 'indeterminate']) {
	Object.defineProperty(El.prototype, flag, {
		get() {
			return this.flags[flag] === true;
		},
		set(value) {
			this.flags[flag] = !!value;
		}
	});
}

/**
 * Everything an element shows, without its defaults, for exact comparisons.
 * @param {El} el
 * @returns {object}
 */
function snap(el) {
	const out = { tag: el.tag };
	if (el.names.size) out.class = el.className;
	for (const key of ['id', 'type', 'name', 'htmlFor', 'src', 'alt', 'placeholder', 'maxLength']) {
		if (el[key] !== undefined && el[key] !== '') out[key] = el[key];
	}
	if (el.raw !== undefined) out.value = el.raw;
	if (el.own !== '') out.text = el.own;
	if (Object.keys(el.dataset).length) out.data = { ...el.dataset };
	if (Object.keys(el.attrs).length) out.attrs = { ...el.attrs };
	for (const flag of Object.keys(el.flags)) out[flag] = el.flags[flag];
	if (el.kids.length) out.kids = el.kids.map(snap);
	return out;
}

/**
 * A configuration page of the catalogue.
 * @param {string} id
 * @param {object} [extra]
 * @returns {object}
 */
function makePage(id, extra) {
	return {
		id,
		title_key: id + '.title',
		description_key: id + '.desc',
		question_key: id + '.question',
		groups: [],
		...extra
	};
}

const SOURCES = [
	{ id: 'alpha', name: 'Alpha' },
	{ id: 'mine', name: 'Mine', own: true },
	{ id: 'beta', name: 'Beta', own: false },
	{ id: '5', name: 'Five' }
];

/** The preferences module the page reads, with two values per list. */
function fakePrefs(stored) {
	const prefs = {
		current: stored || {},
		received: [],
		PREFERENCES: {
			font: { values: ['default', 'dyslexic'] },
			spacing: { values: ['default', 'wide'] }
		},
		read: () => ({ ...prefs.current }),
		receiveHost: (choices) => prefs.received.push({ ...choices })
	};
	return prefs;
}

/**
 * Loads the wizard's scripts into a fresh page, before any host data.
 * @param {{readyState?: string, catalogue?: object, sources?: Array<object>,
 *   prefs?: object}} [options]
 * @returns {object} The page handle.
 */
function load(options = {}) {
	const elements = new Map();
	for (const match of html.matchAll(/<(\w+)\b([^<>]*?)\sid="([^"]+)"([^<>]*)>/g)) {
		const el = new El(match[1], match[3]);
		const attributes = match[2] + ' ' + match[4];
		const classes = attributes.match(/class="([^"]*)"/);
		if (classes) el.className = classes[1];
		elements.set(match[3], el);
	}
	const messages = [];
	const locales = [];
	const bridges = [];
	const documentListeners = {};
	const document = {
		readyState: options.readyState || 'complete',
		title: '',
		getElementById: (id) => elements.get(id) || null,
		createElement: (tag) => new El(tag),
		addEventListener: (type, fn) => {
			documentListeners[type] = fn;
		}
	};
	const window = {
		ONBOARDING_CATALOGUE: options.catalogue,
		ErgoptiA11yPrefs: options.prefs || fakePrefs(),
		matchMedia: () => ({ matches: false, addEventListener() {} }),
		paintWidget: () => {},
		setPageLocale: (code) => locales.push(code)
	};
	const context = vm.createContext({
		process,
		window,
		document,
		WIDGET_EXAMPLES: [],
		HOTSTRING_IMPORT_SOURCES: { sources: options.sources || SOURCES },
		makeHostBridge: (name) => {
			bridges.push(name);
			return (message) => messages.push(JSON.parse(JSON.stringify(message)));
		}
	});
	for (const script of SCRIPTS) script.runInContext(context);
	const el = (id) => elements.get(id);
	return {
		context,
		window,
		document,
		documentListeners,
		elements,
		messages,
		locales,
		bridges,
		el,
		click: (id) => el(id).fire('click'),
		next: () => el('btn-next').fire('click'),
		back: () => el('btn-back').fire('click'),
		hidden: (id) => el(id).names.has('hidden'),
		text: (id) => el(id).textContent,
		taken: () => messages.splice(0)
	};
}

/**
 * Opens the wizard as a host does, on a one-platform catalogue.
 * @param {{pages?: Array<object>, data?: object, practice?: object,
 *   texts?: object, sources?: Array<object>, prefs?: object}} [options]
 * @returns {object} The page handle, its messages emptied.
 */
function open(options = {}) {
	const pages = options.pages || [
		makePage('hotstrings', { master: { path: 'hs', default: false } })
	];
	const practice = options.practice || {
		page: pages[0].id,
		path: 'practice.path',
		trigger: 'tt★',
		marker: '★',
		output: 'total'
	};
	const catalogue = {
		schema_version: 1,
		value_separator: '→',
		texts: options.texts || {},
		platforms: { linux: { pages, practice } }
	};
	const page = load({ catalogue, sources: options.sources, prefs: options.prefs });
	page.window.initData(hostData(options.data));
	page.taken();
	return page;
}

/** The least a host sends, plus the caller's fields. */
function hostData(extra) {
	return {
		platform: 'linux',
		empty_config_dir: '/empty/',
		capabilities: { gesture_registration: false },
		...extra
	};
}

/**
 * Moves forward to the first configuration page, then `extra` steps further, the one
 * that shows the widgets left out: it asks nothing the next ones depend on.
 * @param {object} page
 * @param {number} [extra]
 */
function toPage(page, extra = 0) {
	for (let i = 0; i < 2 + extra; i++) {
		page.next();
		if (!page.hidden('step-widgets')) page.next();
	}
	page.taken();
}

/**
 * Answers the shown page's question.
 * @param {object} page
 * @param {boolean} yes
 */
function answer(page, yes) {
	page.el('page-yes').checked = yes;
	page.el('page-no').checked = !yes;
	page.el(yes ? 'page-yes' : 'page-no').fire('change');
}

/**
 * Finishes the wizard from wherever it stands.
 * @param {object} page
 * @returns {object} The answers posted.
 */
function finish(page) {
	page.taken();
	for (let i = 0; i < 20; i++) {
		page.next();
		const done = page.messages.find((message) => message.action === 'finish');
		if (done) return done.answers;
	}
	throw new Error('the wizard never finished');
}

/**
 * A plain copy, in this realm, of a value made by the page.
 * @param {*} value
 * @returns {*}
 */
const plain = (value) => JSON.parse(JSON.stringify(value));

module.exports = {
	El,
	snap,
	plain,
	load,
	open,
	hostData,
	makePage,
	fakePrefs,
	toPage,
	answer,
	finish
};
