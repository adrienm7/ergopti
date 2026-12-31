// tools/test/lib/onboarding-page.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Page Harness
 * DESCRIPTION:
 * Runs the shared first-run wizard page (common/ui/onboarding/) against a
 * minimal DOM holding every id its index.html declares, for the tests that
 * drive it through the protocol the three hosts speak.
 *
 * FEATURES & RATIONALE:
 * 1. The scripts are the page's own, in the order index.html loads them, so a
 *    script the page forgets to load is missing here too.
 * 2. The bridge records what the page posts (page.messages); the caller plays
 *    the host through page.window.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const { fillCatalogue } = require('../../lib/product/products.cjs');
const { LOCALE_COUNT } = require('../../lib/text/locale-set.cjs');

const PAGE = shared('ui', 'onboarding');
const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');

/** The page's scripts, in its order. */
const SCRIPTS = [...html.matchAll(/<script src="([^"?]+)/g)].map((match) => ({
	name: match[1],
	text: fs.readFileSync(path.join(PAGE, match[1]), 'utf8')
}));

/** The classes of a fake element. */
class FakeClassList {
	constructor() {
		this.names = new Set();
	}

	add(...names) {
		names.forEach((name) => this.names.add(name));
	}

	remove(...names) {
		names.forEach((name) => this.names.delete(name));
	}

	toggle(name, force) {
		const on = force === undefined ? !this.names.has(name) : !!force;
		if (on) this.names.add(name);
		else this.names.delete(name);
		return on;
	}

	contains(name) {
		return this.names.has(name);
	}
}

/** The part of a DOM element the wizard uses. */
class FakeElement {
	constructor(tag, id) {
		Object.assign(this, {
			tagName: tag.toUpperCase(),
			id,
			children: [],
			ownText: '',
			listeners: {}
		});
		Object.assign(this, { value: '', placeholder: '', type: '', name: '', src: '', alt: '' });
		Object.assign(this, { hidden: false, disabled: false, checked: false, indeterminate: false });
		Object.assign(this, { maxLength: -1, scrollTop: 0, style: {}, dataset: {}, attributes: {} });
		this.classList = new FakeClassList();
	}

	// As in a real DOM: an element's text is its children's, and setting it
	// replaces them.
	get textContent() {
		return this.children.length > 0
			? this.children.map((child) => child.textContent).join('')
			: this.ownText;
	}

	set textContent(value) {
		this.children = [];
		this.ownText = String(value);
	}

	get className() {
		return [...this.classList.names].join(' ');
	}

	set className(value) {
		this.classList.names = new Set(String(value).split(/\s+/).filter(Boolean));
	}

	addEventListener(type, fn) {
		(this.listeners[type] = this.listeners[type] || []).push(fn);
	}

	dispatch(type) {
		(this.listeners[type] || []).slice().forEach((fn) => fn({ target: this }));
	}

	click() {
		this.dispatch('click');
	}

	appendChild(child) {
		this.children.push(child);
		return child;
	}

	get innerHTML() {
		return '';
	}

	set innerHTML(_) {
		this.children = [];
	}

	querySelectorAll(selector) {
		const wanted = selector.split('.').filter(Boolean);
		return this.children.flatMap((child) => [
			...(wanted.every((name) => child.classList.contains(name)) ? [child] : []),
			...child.querySelectorAll(selector)
		]);
	}

	querySelector(selector) {
		return this.querySelectorAll(selector)[0] || null;
	}

	scrollIntoView() {}

	focus() {}

	append(...children) {
		children.forEach((child) => this.appendChild(child));
	}

	replaceChildren(...children) {
		this.children = children;
	}

	/** A text that always fits its box. */
	getComputedTextLength() {
		return 0;
	}

	setAttribute(name, value) {
		this.attributes[name] = String(value);
	}

	getAttribute(name) {
		return Object.hasOwn(this.attributes, name) ? this.attributes[name] : null;
	}

	removeAttribute(name) {
		delete this.attributes[name];
	}
}

/** Every element index.html gives an id, by that id. */
function declaredElements() {
	const elements = new Map();
	for (const match of html.matchAll(/<(\w+)([^>]*)\sid="([^"]+)"([^>]*)>/g)) {
		const el = new FakeElement(match[1], match[3]);
		const attributes = match[2] + ' ' + match[4];
		const classMatch = attributes.match(/class="([^"]*)"/);
		if (classMatch) el.className = classMatch[1];
		el.checked = /\schecked(\s|$|\/)/.test(attributes);
		elements.set(match[3], el);
	}
	return elements;
}

/**
 * Builds a fresh page with every id declared in index.html.
 * @returns {object} Page handle.
 */
function loadPage() {
	const elements = declaredElements();
	const messages = [];

	const document = {
		readyState: 'complete',
		title: '',
		getElementById: (id) => elements.get(id) || null,
		createElement: (tag) => new FakeElement(tag, ''),
		createElementNS: (_, tag) => new FakeElement(tag, ''),
		addEventListener() {},
		documentElement: new FakeElement('html', '')
	};
	document.documentElement.lang = 'en';
	document.documentElement.dir = '';
	document.documentElement.ownerDocument = document;
	const window = {
		addEventListener() {},
		matchMedia: () => ({ matches: false, addEventListener() {} }),
		webkit: {
			messageHandlers: {
				hsOnboarding: { postMessage: (m) => messages.push(JSON.parse(JSON.stringify(m))) }
			}
		}
	};
	const context = vm.createContext({ console, window, document, JSON });
	for (const script of SCRIPTS) vm.runInContext(script.text, context, { filename: script.name });
	return {
		window,
		document,
		elements,
		messages,
		el: (id) => elements.get(id),
		click: (id) => elements.get(id).click()
	};
}

const LOCALES = shared('core', 'i18n', 'data', 'locales');

/** One locale's strings, as a host sends them. */
const locale = (code) =>
	fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES, `${code}.json`), 'utf8')));

/**
 * Holds every locale to a step's texts, with the placeholders of the English ones.
 * @param {Array<string>} keys Locale keys the step reads.
 * @returns {number} Locales checked.
 */
function assertStepTexts(keys) {
	const holes = (text) => (text.match(/\{\w+\}/g) || []).sort();
	const english = locale('en');
	const codes = fs
		.readdirSync(LOCALES)
		.filter((name) => name.endsWith('.json'))
		.map((name) => name.slice(0, -'.json'.length));
	assert.equal(codes.length, LOCALE_COUNT);
	for (const code of codes) {
		const strings = locale(code);
		for (const key of keys) {
			assert.ok(strings[key], `${code}: ${key} is missing`);
			assert.deepEqual(holes(strings[key]), holes(english[key]), `${code}: ${key} placeholders`);
		}
	}
	return codes.length;
}

/**
 * Opens the wizard as a platform's host does, on a machine that never ran it.
 * @param {string} platform Driver name.
 * @param {object} strings The locale's strings.
 * @param {object} [extra] Extra initData fields.
 * @returns {object} Page handle, its messages emptied.
 */
function openPage(platform, strings, extra) {
	const page = loadPage();
	page.window.initData({
		locale: 'en',
		strings,
		default_config_dir: '/fixture/',
		empty_config_dir: '/fixture/',
		config_dir: '',
		current: {},
		metrics_path: '/fixture/metrics',
		platform,
		capabilities: { gesture_registration: platform === 'windows' },
		...extra
	});
	page.messages.splice(0);
	return page;
}

module.exports = { html, loadPage, openPage, locale, assertStepTexts };
