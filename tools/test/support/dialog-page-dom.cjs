// tools/test/support/dialog-page-dom.cjs

/**
 * ==============================================================================
 * MODULE: Dialog Page DOM
 * DESCRIPTION:
 * The minimal document the update-check window and the error dialog run over
 * outside a browser.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { createClassList } = require('./class-list.cjs');

/** One element: the few properties and methods the page touches. */
function element(id, tag, classes) {
	const classList = createClassList(classes);
	return {
		id,
		tagName: (tag || 'div').toUpperCase(),
		textContent: '',
		classList,
		className: '',
		type: '',
		disabled: false,
		hidden: false,
		listeners: {},
		childNodes: [],
		get firstChild() {
			return this.childNodes[0] || null;
		},
		appendChild(child) {
			this.childNodes.push(child);
			return child;
		},
		removeChild(child) {
			this.childNodes = this.childNodes.filter((node) => node !== child);
			return child;
		},
		addEventListener(type, handler) {
			(this.listeners[type] = this.listeners[type] || []).push(handler);
		},
		dispatch(type) {
			for (const handler of this.listeners[type] || []) handler({ target: this });
		}
	};
}

/**
 * Builds the document of index.html, element ids and states read from the real file.
 * @param {string} page - The page's folder.
 */
function makeDocument(page) {
	const html = fs.readFileSync(path.join(page, 'index.html'), 'utf8');
	const elements = {};
	for (const match of html.matchAll(/<(\w+)([^>]*)\bid="([^"]+)"([^>]*)>/g)) {
		const attributes = match[2] + match[4];
		const el = element(match[3], match[1], /\bclass="([^"]*)"/.exec(attributes)?.[1]);
		el.disabled = /\bdisabled\b/.test(attributes);
		el.hidden = /\bhidden\b/.test(attributes);
		elements[match[3]] = el;
	}
	const listeners = {};
	return {
		elements,
		listeners,
		body: element('body', 'body'),
		// a11y_prefs.js writes the reading preferences on the root (none here).
		documentElement: {
			// i18n.js gives the root the active locale (WCAG 3.1.1, ce1740a67a).
			lang: (/<html lang="([^"]+)"/.exec(html) || [])[1],
			setAttribute() {},
			removeAttribute() {},
			getAttribute: () => null
		},
		readyState: 'complete',
		addEventListener(type, handler) {
			(listeners[type] = listeners[type] || []).push(handler);
		},
		createElement: (tag) => element('', tag),
		getElementById(id) {
			return elements[id] || null;
		},
		querySelectorAll() {
			return [];
		}
	};
}

module.exports = { makeDocument };
