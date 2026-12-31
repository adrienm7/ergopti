// tools/test/lib/mutation-editor-tools-config.cjs

/**
 * ==============================================================================
 * MODULE: The « Delays and Colors » Window Under Node
 * DESCRIPTION:
 * Opens the real index.html of the hotstrings configuration window with its
 * shared scripts over the small DOM of comparer-dom.cjs, pushes a host state
 * and records every message the page posts.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const { Document, Element, Event, parse } = require('./comparer-dom.cjs');
const { Fragment } = require('./comparer-dom-nodes.cjs');
const { strings } = require('./mutation-editor-tools-page.cjs');

const PAGE = shared('ui', 'hotstrings_config_window');
const compiled = new Map();

// What an input answers to a refused value, which the small DOM has no notion of.
Element.prototype.setCustomValidity = function (message) {
	this.customMessage = message;
};
Element.prototype.reportValidity = function () {
	this.reported = (this.reported || 0) + 1;
};

/** Reads and compiles a script once. */
function script(file) {
	if (!compiled.has(file))
		compiled.set(file, new vm.Script(fs.readFileSync(file, 'utf8'), { filename: file }));
	return compiled.get(file);
}

/** The page's markup in a new document, its templates kept inert. */
function markup() {
	const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
	const document = new Document();
	const body = /<body[^>]*>([\s\S]*)<\/body>/.exec(html)[1];
	for (const node of parse(document, body.replace(/<script[\s\S]*?<\/script>/g, '')))
		document.body.appendChild(node);
	for (const template of document.querySelectorAll('template')) {
		const content = new Fragment(document);
		for (const child of template.childNodes.slice()) content.appendChild(child);
		template.content = content;
	}
	// A shallow import of a template's content is empty, as in a browser.
	document.importNode = (node, deep) => {
		const copy = new Fragment(document);
		for (const child of deep ? node.childNodes : []) copy.appendChild(child.cloneNode(true));
		return copy;
	};
	return document;
}

/** The state a host pushes, with what a test changes. */
function state(more = {}) {
	return {
		groups: [{ key: 'common', label: 'Commun' }],
		presets: [
			{ label: 'Gris', hex: '#808080' },
			{ label: 'Bleu', hex: '#0000FF' }
		],
		global_default_delay_ms: 750,
		disabled_entries: { title: 'Jamais', none: 'Aucun', entries: [] },
		categories: [],
		...more
	};
}

/** A category of the common group with one section. */
function category(more = {}) {
	return {
		name: 'cat',
		title: 'Category',
		group: 'common',
		sections: [{ name: 'sec', title: 'Section' }],
		...more
	};
}

/**
 * Opens the window.
 * @param {{readyState?: string, locale?: boolean}} [options]
 * @returns {Object} The page's handles.
 */
function openWindow({ readyState = 'complete', locale = true } = {}) {
	const document = markup();
	document.readyState = readyState;
	const sent = [];
	const context = vm.createContext({
		document,
		console,
		Event,
		webkit: {
			messageHandlers: {
				hotstrings_config_bridge: { postMessage: (message) => sent.push(message) }
			}
		}
	});
	context.window = context;
	if (locale) context._i18n_strings = strings('fr');
	for (const file of [
		shared('ui', 'host_bridge.js'),
		shared('ui', '_generated/value_check.js'),
		path.join(PAGE, 'script.js')
	])
		script(file).runInContext(context);
	const $ = (selector) => {
		const found = document.querySelector(selector);
		if (!found) throw new Error(`no element ${selector}`);
		return found;
	};
	const run = (code) => vm.runInContext(code, context);
	return {
		context,
		document,
		sent,
		$,
		run,
		all: (selector) => document.querySelectorAll(selector),
		t: (key) => context._i18n_strings[key],
		cards: () => document.querySelectorAll('#content .cat'),
		/** What the page posted since the last call. */
		take: () => JSON.parse(JSON.stringify(sent.splice(0))),
		/** Clicks a button whose action is in the markup. */
		press(element) {
			element.click();
			const code = element.getAttribute('onclick');
			if (code) run(code);
		},
		/** Chooses a value in a control and fires its change. */
		change(element, value) {
			if (value !== undefined) element.value = value;
			element.dispatchEvent(new Event('change', { bubbles: true }));
			const code = element.getAttribute('onchange');
			if (code) run(code);
		},
		push: (data) => context.setData(JSON.parse(JSON.stringify(data)))
	};
}

module.exports = { openWindow, state, category };
