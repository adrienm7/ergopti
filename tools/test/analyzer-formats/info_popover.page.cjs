// tools/test/analyzer-formats/info_popover.page.cjs

/**
 * ==============================================================================
 * MODULE: Page for the Info Popover Tests
 * DESCRIPTION:
 * Loads info_popover.js around the small DOM of dom.cjs, with the real engine
 * and analysis data, and drives it as a reader does, mouse and keyboard.
 *
 * FEATURES & RATIONALE:
 * 1. dom.cjs has no capture phase; the document's capture listeners run first
 *    here, as in a browser.
 * 2. Enter on a button nothing cancelled activates it, as a browser does.
 * ==============================================================================
 */

'use strict';

const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');

const DATA = load('_generated/analysis_data.js', 'LAYOUT_ANALYSIS_DATA');
const ENGINE = load('analysis_engine.js', 'LAYOUT_ANALYSIS', { LAYOUT_ANALYSIS_DATA: DATA });

/** The popover fixture: sources of its own, so every link is known. */
const SOURCES = {
	repository: { host: 'forge.test', owner: 'me', repo: 'layouts', branch: 'main' },
	items: {
		sfb: ['paper', 'doc'],
		shortcut_left: ['doc', 'study'],
		shortcut_letters: ['study', 'paper'],
		ideal_finger_load: ['doc'],
		weights: ['doc'],
		fingering: ['section']
	},
	references: {
		paper: { title: 'The paper', url: 'https://example.test/paper', checked: true },
		doc: { title: 'The doc', path: 'notes-a.md', checked: true },
		study: { title: 'The study', url: 'https://example.test/study', checked: false },
		section: { title: 'The section', path: 'notes-b.md', anchor: 'angle', checked: true }
	}
};

/** dom.cjs has no parentElement; the popover walks up with it. */
function addParentElement(document) {
	const proto = Object.getPrototypeOf(document.body);
	if (!Object.getOwnPropertyDescriptor(proto, 'parentElement'))
		Object.defineProperty(proto, 'parentElement', {
			configurable: true,
			get() {
				return this.parentNode && this.parentNode.nodeType === 1 ? this.parentNode : null;
			}
		});
}

/** Makes the page's queries and creations refuse an empty value. */
function refuseBlanks(document) {
	const proto = Object.getPrototypeOf(document.body);
	// A browser refuses an empty tag or selector; dom.cjs would answer them.
	const refuseBlank = (owner, name) => {
		const answer = owner[name];
		if (answer.refusesBlank) return;
		owner[name] = function (value, ...rest) {
			if (value === '') throw new SyntaxError(`${name}: empty`);
			return answer.call(this, value, ...rest);
		};
		owner[name].refusesBlank = true;
	};
	refuseBlank(proto, 'querySelector');
	refuseBlank(proto, 'querySelectorAll');
	refuseBlank(document, 'querySelectorAll');
	refuseBlank(document, 'createElement');
}

/** Keeps the document's capture listeners apart and returns them by type. */
function captureListeners(document) {
	const capture = new Map();
	const bubble = document.addEventListener;
	document.addEventListener = (type, listener, useCapture) => {
		if (!useCapture) return bubble.call(document, type, listener);
		capture.set(type, [...(capture.get(type) || []), listener]);
	};
	return capture;
}

/** Sends one event: the document's capture listeners, then the bubbling. */
function sender(capture) {
	return (node, type, fields) => {
		const event = {
			type,
			bubbles: true,
			defaultPrevented: false,
			stopped: false,
			preventDefault: () => (event.defaultPrevented = true),
			stopPropagation: () => (event.stopped = true),
			...fields
		};
		event.target = node;
		for (const listener of capture.get(type) || []) listener(event);
		if (!event.stopped) node.dispatchEvent(event);
		return event;
	};
}

/**
 * @param {object} [options] - strings, lang, host, loading, before(document),
 *   items (replaces SOURCES.items), globals (extra page globals).
 */
function page(options = {}) {
	const document = createDocument();
	addParentElement(document);
	refuseBlanks(document);
	const capture = captureListeners(document);
	document.documentElement.lang = options.lang ?? 'en';
	document.documentElement.clientWidth = 1000;
	if (options.loading) document.readyState = 'loading';
	if (options.before) options.before(document);
	const listeners = new Map();
	const window = {
		_i18n_strings: options.strings || {},
		LAYOUT_ANALYSIS: ENGINE,
		LAYOUT_ANALYSIS_DATA: {
			...DATA,
			sources: { ...SOURCES, items: options.items || SOURCES.items }
		},
		LAYOUT_ANALYSIS_HOST: options.host,
		scrollX: 0,
		scrollY: 0,
		addEventListener: (type, listener) =>
			listeners.set(type, [...(listeners.get(type) || []), listener])
	};
	const warnings = [];
	const INFO = load('info_popover.js', 'LAYOUT_ANALYSIS_INFO', {
		window,
		document,
		console: { warn: (text) => warnings.push(text) },
		...options.globals
	});

	const send = sender(capture);
	const click = (node) => (node.disabled ? null : send(node, 'click'));
	const key = (node, name, fields) => {
		const event = send(node, 'keydown', { key: name, ...fields });
		if (name === 'Enter' && !event.defaultPrevented && node.localName === 'button') click(node);
		return event;
	};
	const popover = () => document.getElementById('la-popover');
	const part = (selector) => popover().querySelector(selector);
	return {
		INFO,
		DATA: window.LAYOUT_ANALYSIS_DATA,
		ENGINE,
		window,
		document,
		warnings,
		send,
		click,
		key,
		popover,
		part,
		resize: () => (listeners.get('resize') || []).forEach((listener) => listener()),
		/** A new element in the body, or in `parent`. */
		make(tag, attributes = {}, parent = document.body) {
			const node = document.createElement(tag);
			for (const [name, value] of Object.entries(attributes)) node.setAttribute(name, value);
			parent.append(node);
			return node;
		}
	};
}

const STRINGS = {
	'layout_analysis.info.button': 'Where from?',
	'layout_analysis.info.close': 'Close',
	'layout_analysis.info.sources': 'Sources:',
	'layout_analysis.info.unchecked': 'to verify',
	// {pinky} belongs to the ideal load's explanation alone.
	'layout_analysis.info.sfb': 'About SFB {pinky}',
	'layout_analysis.info.shortcut_left': 'About the left hand',
	'layout_analysis.info.shortcut_letters': 'About the letters',
	'layout_analysis.info.ideal_finger_load': 'P {pinky} R {ring} M {middle} I {index}',
	'layout_analysis.info.weights': 'About weights',
	'layout_analysis.info.fingering': 'About fingering',
	'layout_analysis.metric.sfb': 'Same-finger bigrams (SFB)',
	'layout_analysis.metric.shortcut_left': 'Left shortcuts',
	'layout_analysis.table.score': 'Score',
	'layout_analysis.formula.label': 'Formula:',
	'layout_analysis.formula.bigrams': 'bigram share',
	'layout_analysis.formula.shortcut_left': 'ease',
	'layout_analysis.formula.score': 'sum; cap {cap}, key {key}, {zero} to {full}',
	'layout_analysis.unit.mm': 'mm',
	'layout_analysis.percentile.chip': 'P{percent}',
	'layout_analysis.percentile.label': '{percent} on {metric}, better, of {count}',
	'layout_analysis.percentile.label_neutral': '{percent} on {metric}, higher, of {count}',
	'layout_analysis.percentile.explain': 'P{percent} of {metric} is better than {count}',
	'layout_analysis.percentile.explain_neutral': 'P{percent} of {metric} ranks in {count}'
};

/** Whether the popover shows. */
const open = (p) => p.popover().hasAttribute('open') && !p.popover().hidden;
/** The explanations the popover shows. */
const texts = (p) => p.part('.la-popover-texts').children.map((n) => n.textContent);

module.exports = { page, open, texts, STRINGS, DATA, ENGINE };
