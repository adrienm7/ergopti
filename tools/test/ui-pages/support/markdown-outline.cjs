// tools/test/ui-pages/support/markdown-outline.cjs

/**
 * ==============================================================================
 * MODULE: Markdown Outline
 * DESCRIPTION:
 * Runs the shared Markdown renderer against a minimal DOM and writes the
 * resulting tree as one line, so a test states a whole rendering exactly.
 *
 * FEATURES & RATIONALE:
 * 1. The DOM keeps the platform's rules the renderer relies on: `children`
 *    holds elements only, a text node has neither `children` nor `childNodes`,
 *    tag names read upper case, and an empty tag or attribute name throws.
 * 2. Outline: `p("a ",strong("b"))`. A class follows a dot, attributes sit
 *    between brackets, and neighbouring text nodes read as one, as they do on
 *    screen. A well-formed link is `link<url>(…)`; any other anchor shows its
 *    raw attributes.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const paths = require('../../../lib/repo-paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const SOURCE = path.join(paths.REPO_ROOT, paths.rel('lab.ui'), 'markdown.js');

/** An element of the minimal DOM. */
class Element {
	/** @param {string} tag */
	constructor(tag) {
		if (!/^[a-z][a-z0-9]*$/.test(tag)) throw new Error(`invalid tag name "${tag}"`);
		this.nodeType = 1;
		this.tagName = tag.toUpperCase();
		this.className = '';
		this.childNodes = [];
		this.attributes = new Map();
		this.listeners = new Map();
	}

	get children() {
		return this.childNodes.filter((node) => node.nodeType === 1);
	}

	appendChild(node) {
		this.childNodes.push(node);
		return node;
	}

	replaceChildren() {
		this.childNodes = [];
	}

	setAttribute(name, value) {
		if (name === '') throw new Error('invalid attribute name');
		this.attributes.set(name, String(value));
	}

	addEventListener(type, handler) {
		this.listeners.set(type, [...(this.listeners.get(type) || []), handler]);
	}

	/** Runs the handlers of an event type. */
	dispatch(type, event) {
		for (const handler of this.listeners.get(type) || []) handler(event);
	}
}

/** The attributes of a link the page can activate, but its URL. */
const LINK_ATTRIBUTES = { role: 'link', tabindex: '0' };

/**
 * Writes the head of an element: its tag, class and attributes.
 * @param {Element} node
 * @returns {string}
 */
function head(node) {
	const attributes = Object.fromEntries(node.attributes);
	const { 'data-url': url, title, ...others } = attributes;
	if (
		node.tagName === 'A' &&
		url !== undefined &&
		title === url &&
		JSON.stringify(others) === JSON.stringify(LINK_ATTRIBUTES)
	) {
		return `link<${url}>`;
	}
	const list = Object.entries(attributes).map(([name, value]) => `${name}=${value}`);
	return (
		node.tagName.toLowerCase() +
		(node.className ? `.${node.className}` : '') +
		(list.length ? `[${list.join(' ')}]` : '')
	);
}

/**
 * Writes the children of a node on one line.
 * @param {Element} parent
 * @returns {string}
 */
function outline(parent) {
	const parts = [];
	let text = '';
	const flush = () => {
		if (text !== '') parts.push(JSON.stringify(text));
		text = '';
	};
	for (const node of parent.childNodes) {
		if (node.nodeType === 3) {
			text += node.data;
			continue;
		}
		flush();
		parts.push(`${head(node)}(${outline(node)})`);
	}
	flush();
	return parts.join(',');
}

const sandbox = withMutant({
	URL,
	document: {
		createElement: (tag) => new Element(tag),
		createTextNode: (data) => ({ nodeType: 3, data })
	}
});
sandbox.window = sandbox;
vm.runInContext(fs.readFileSync(SOURCE, 'utf8'), vm.createContext(sandbox), { filename: SOURCE });

const { renderMarkdownInto } = sandbox;

/** Options that let every https: link through. */
const OPEN_LINKS = { allow: () => true, open() {} };

/**
 * Renders a source and returns its outline.
 * @param {*} source
 * @param {object} [options] Renderer options; every https: link is live by default.
 * @returns {string}
 */
function render(source, options = OPEN_LINKS) {
	const root = new Element('div');
	renderMarkdownInto(root, source, options);
	return outline(root);
}

module.exports = { Element, OPEN_LINKS, outline, render, renderMarkdownInto };
