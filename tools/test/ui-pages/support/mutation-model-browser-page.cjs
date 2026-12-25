// tools/test/ui-pages/support/mutation-model-browser-page.cjs

/**
 * ==============================================================================
 * MODULE: Model Selector Page Harness
 * DESCRIPTION:
 * Runs the real model selector script (with the real host bridge) in a vm
 * context over a small DOM, for the behaviour tests of that page.
 *
 * FEATURES & RATIONALE:
 * 1. Markup written through innerHTML is parsed into elements, so the page's own
 *    queries find the controls it wrote while tests can still pin the markup.
 * 2. The active mutant is carried into the context, which has no process.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { appPath } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const BRIDGE_SOURCE = fs.readFileSync(appPath('_shared/ui/host_bridge.js'), 'utf8');
const SCRIPT_PATH = appPath('_shared/ui/model_browser/script.js');
const SCRIPT_SOURCE = fs.readFileSync(SCRIPT_PATH, 'utf8');

/** Distinct texts per key, so an assertion names exactly which key the page read. */
const STRINGS = {
	'model_browser.col_current': 'H-current',
	'model_browser.col_name': 'H-name',
	'model_browser.col_disk': 'H-disk',
	'model_browser.col_ram': 'H-ram',
	'model_browser.col_params': 'H-params',
	'model_browser.col_status': 'H-status',
	'model_browser.col_actions': 'H-actions',
	'model_browser.search_placeholder': 'Search models',
	'model_browser.unit_gb': '{n} GB',
	'model_browser.unit_params': '{n} B',
	'model_browser.unit_params_moe': '{active} of {total} B',
	'model_browser.kind_local': 'Local',
	'model_browser.kind_remote': 'Remote',
	'model_browser.filter_all': 'All backends',
	'model_browser.count_label': '{n}/{total}',
	'model_browser.current_label': 'Now: {model}',
	'model_browser.current_none': 'none',
	'model_browser.install_running_percent': 'Installing {name} {n}%',
	'model_browser.install_running': 'Installing {name}',
	'model_browser.install_installed': 'Installed <{name}>',
	'model_browser.install_checking': 'Checking {name}',
	'model_browser.install_runtime': 'Install %s',
	'model_browser.add_model_placeholder_ollama': 'Ollama id',
	'model_browser.add_model_placeholder_mlx': 'MLX id',
	'model_browser.invalid_identifier_ollama': 'Bad Ollama id',
	'model_browser.invalid_identifier_mlx': 'Bad MLX id',
	'model_browser.add_model_button': 'Add model',
	'model_browser.add_provider_label': 'Provider',
	'model_browser.add_provider_button': 'Add provider',
	'model_browser.chip_custom': 'custom',
	'model_browser.chip_default': 'default',
	'model_browser.type_completion': 'completion',
	'model_browser.status_downloading_percent': 'Downloading {n}%',
	'model_browser.status_downloading': 'Downloading',
	'model_browser.inventory_unavailable': 'Unknown',
	'model_browser.status_remote': 'Online',
	'model_browser.status_installed': 'Installed',
	'model_browser.status_available': 'Available',
	'model_browser.use_button': 'Use',
	'model_browser.download_button': 'Download',
	'model_browser.remove_button': 'Remove',
	'model_browser.delete_button': 'Delete',
	'model_browser.source_button': 'Source "page"',
	'reason.off': 'Runtime off',
	'reason.arch': 'No {name} on this machine',
	'reason.failed': '{name} failed',
	'hint.small': 'Small & fast'
};

const PAGE_IDS = [
	'toolbar',
	'search',
	'backend-filter',
	'backend-filter-label',
	'count',
	'current',
	'models',
	'head-row',
	'empty',
	'btn-disable',
	'btn-use'
];

const VOID_TAGS = new Set(['br', 'input', 'img']);

/** Whether an element matches one simple selector: tag, .class and [attr]. */
function matchesOne(el, selector) {
	const parsed = /^([a-z0-9]*)((?:\.[a-z-]+)*)((?:\[[a-z-]+\])*)$/i.exec(selector.trim());
	if (!parsed || selector.trim() === '') return false;
	const [, tag, classes, attributes] = parsed;
	if (tag && el.tagName !== tag.toUpperCase()) return false;
	for (const name of classes.split('.').filter(Boolean)) {
		if (!el.className.split(/\s+/).includes(name)) return false;
	}
	for (const [, name] of attributes.matchAll(/\[([a-z-]+)\]/g)) {
		if (el.getAttribute(name) === null) return false;
	}
	return true;
}

/** Whether an element matches a comma separated selector list. */
function matches(el, selector) {
	return selector.split(',').some((one) => matchesOne(el, one));
}

/** One element of the DOM: only what the page and the tests use. */
class Element {
	constructor(tag, doc) {
		this.tagName = tag.toUpperCase();
		this.ownerDocument = doc;
		this.children = [];
		this.attributes = {};
		this.listeners = {};
		this.markup = '';
		this.className = '';
		this.textContent = '';
		this.hidden = false;
		this.disabled = false;
		this.value = '';
		this.style = {};
		this.parentNode = null;
		this.focusCount = 0;
		this.classList = {
			toggle: (name, on) => {
				const set = new Set(this.className.split(/\s+/).filter(Boolean));
				if (on) set.add(name);
				else set.delete(name);
				this.className = [...set].join(' ');
			}
		};
	}
	get innerHTML() {
		return this.markup;
	}
	set innerHTML(html) {
		this.markup = String(html);
		this.children = [];
		const open = [this];
		for (const [, closing, tag, raw] of this.markup.matchAll(/<(\/?)([a-z0-9]+)([^>]*)>/gi)) {
			if (closing) {
				open.pop();
				continue;
			}
			const child = new Element(tag, this.ownerDocument);
			for (const [, name, value] of raw.matchAll(/([a-z-]+)="([^"]*)"/g)) {
				child.setAttribute(name, value);
				if (name === 'class') child.className = value;
			}
			open[open.length - 1].appendChild(child);
			if (!VOID_TAGS.has(tag)) open.push(child);
		}
	}
	setAttribute(name, value) {
		this.attributes[name] = String(value);
	}
	getAttribute(name) {
		return Object.hasOwn(this.attributes, name) ? this.attributes[name] : null;
	}
	addEventListener(type, fn) {
		(this.listeners[type] = this.listeners[type] || []).push(fn);
	}
	dispatch(type, event) {
		for (const fn of this.listeners[type] || []) fn(event || { target: this });
	}
	appendChild(child) {
		child.parentNode = this;
		this.children.push(child);
		return child;
	}
	removeChild(child) {
		this.children = this.children.filter((c) => c !== child);
		child.parentNode = null;
	}
	focus() {
		this.focusCount++;
		this.ownerDocument.activeElement = this;
		if (this.onfocus) this.onfocus();
	}
	closest(selector) {
		for (let el = this; el; el = el.parentNode) if (matches(el, selector)) return el;
		return null;
	}
	descendants() {
		return this.children.flatMap((c) => [c, ...c.descendants()]);
	}
	querySelectorAll(selector) {
		return this.descendants().filter((el) => matches(el, selector));
	}
}

/** A structured clone into this realm, so deepStrictEqual compares values. */
function plain(value) {
	return value === undefined ? value : JSON.parse(JSON.stringify(value));
}

/** Reads what the last render drew, and types into the tools above it. */
function tableQueries(byId) {
	const table = byId.models;
	/** The tbodies the last render drew. */
	const bodies = () => table.children.filter((c) => c.tagName === 'TBODY');
	const group = (id) => bodies().find((b) => b.getAttribute('data-group') === id);
	const headRow = (id) => group(id).children[0];
	const cell = (id) => headRow(id).children[0];
	const toggle = (id) => cell(id).children[0].children[0];
	const paragraph = (id, cls) => cell(id).children.find((c) => c.className === cls);
	const rows = () => table.querySelectorAll('tr[data-key]');
	const names = () => rows().map((tr) => tr.getAttribute('data-key').split('\u0000')[1]);
	const row = (name) =>
		rows().find((tr) => tr.getAttribute('data-key').split('\u0000')[1] === name);
	const sectionToggle = (key) =>
		table
			.querySelectorAll('button[data-section]')
			.find((b) => b.getAttribute('data-section') === key);
	const search = (text) => {
		byId.search.value = text;
		byId.search.dispatch('input');
	};
	const filterTo = (id) => {
		byId['backend-filter'].value = id;
		byId['backend-filter'].dispatch('change');
	};
	return {
		bodies,
		group,
		headRow,
		cell,
		toggle,
		paragraph,
		rows,
		names,
		row,
		sectionToggle,
		search,
		filterTo
	};
}

/**
 * Loads the page.
 * @param {object} [options]
 * @param {object|null} [options.strings] Locale table; null leaves it unloaded.
 * @param {string} [options.readyState] The document's state at load.
 * @param {string[]} [options.ids] Elements the document has.
 * @param {Function} [options.decorate] Called with every element createElement makes.
 * @param {Function} [options.apply] A window.i18n_apply defined before the script.
 * @returns {object} The page and the helpers to drive it.
 */
function loadPage(options = {}) {
	const { strings = STRINGS, readyState = 'complete', ids = PAGE_IDS, decorate, apply } = options;
	const byId = {};
	const messages = [];
	const listeners = {};
	const document = {
		readyState,
		activeElement: null,
		getElementById: (id) => byId[id] || null,
		createElement(tag) {
			const el = new Element(tag, document);
			if (decorate) decorate(el);
			return el;
		},
		querySelectorAll: (selector) => (byId.models ? byId.models.querySelectorAll(selector) : []),
		addEventListener(type, fn) {
			(listeners[type] = listeners[type] || []).push(fn);
		}
	};
	for (const id of ids) byId[id] = new Element(id === 'models' ? 'table' : 'div', document);
	const window = {
		webkit: {
			messageHandlers: {
				model_browser_bridge: { postMessage: (message) => messages.push(plain(message)) }
			}
		}
	};
	if (strings) window._i18n_strings = strings;
	if (apply) window.i18n_apply = apply;
	const context = vm.createContext(withMutant({ console, window, document }));
	vm.runInContext(BRIDGE_SOURCE, context);
	vm.runInContext(SCRIPT_SOURCE, context, { filename: SCRIPT_PATH });

	const fire = (type, event) => (listeners[type] || []).forEach((fn) => fn(event));
	return {
		context,
		window,
		document,
		byId,
		table: byId.models,
		messages,
		listeners,
		fire,
		inject: (payload) => context.injectModels(payload),
		...tableQueries(byId),
		take: () => messages.splice(0)
	};
}

/** A keyboard or mouse event that records what the page did with it. */
function event(properties = {}) {
	const ev = {
		prevented: 0,
		stopped: 0,
		preventDefault() {
			ev.prevented++;
		},
		stopPropagation() {
			ev.stopped++;
		},
		...properties
	};
	return ev;
}

/** The backends the page tests declare. */
const OLLAMA = { id: 'ollama', brand: 'Ollama', emoji: '🦙', kind: 'local', available: true };
const MLX = { id: 'mlx', brand: 'MLX', emoji: '🍎', kind: 'local', available: true };
const API = { id: 'api', brand: 'API', emoji: '☁', kind: 'remote', available: true };

const API2 = { id: 'api2', brand: 'Other', kind: 'remote', available: true };

/** Loads a page and injects one payload over the three backends. */
function pageWith(payload, options) {
	const page = loadPage(options);
	page.inject({ backend: 'ollama', models: [], backends: [OLLAMA, MLX, API], ...payload });
	return page;
}

/** Loads a page, injects one payload and forgets the ready message. */
function quietPage(payload, options) {
	const page = pageWith(payload, options);
	page.take();
	return page;
}

const expanded = (toggle) => toggle.getAttribute('aria-expanded') === 'true';
const open = (page, id) => expanded(page.toggle(id));

/** A local backend with two provider sections, opened. */
function sectionPage(payload = {}) {
	const page = quietPage({
		models: [
			{ name: 'a1', backend: 'ollama', provider: 'a', installed: true },
			{ name: 'b1', backend: 'ollama', provider: 'b', installed: true }
		],
		...payload
	});
	page.toggle('ollama').onclick();
	const a = () => page.sectionToggle('ollama\u0000a');
	const b = () => page.sectionToggle('ollama\u0000b');
	return { page, a, b };
}

const LOCAL = { id: 'ollama', brand: 'Ollama', emoji: '🦙', kind: 'local', available: true };
const REMOTE = { id: 'api', brand: 'API', emoji: '☁', kind: 'remote', available: true };

/** Loads a page holding the given rows on a local and a remote backend. */
function pageOfRows(models, extra = {}) {
	const page = loadPage();
	page.inject({ backend: 'ollama', backends: [LOCAL, REMOTE], models, ...extra });
	return page;
}

module.exports = {
	LOCAL,
	REMOTE,
	pageOfRows,
	open,
	expanded,
	sectionPage,
	quietPage,
	API,
	API2,
	MLX,
	OLLAMA,
	pageWith,
	Element,
	STRINGS,
	PAGE_IDS,
	loadPage,
	event,
	plain
};
