// tools/test/lib/comparer-dom.cjs

/**
 * ==============================================================================
 * MODULE: Small DOM for the Comparer's Tests
 * DESCRIPTION:
 * The part of the DOM the Comparer's page uses, written by hand so its real
 * scripts run under Node without a browser: a tree parsed from the page's own
 * markup, the selectors it queries, the events its controls listen to and the
 * state of its form elements.
 *
 * FEATURES & RATIONALE:
 * 1. Refuses what it does not implement: an unknown selector throws, so a test
 *    cannot pass because a query silently matched nothing.
 * 2. No layout: every box is empty unless a test sets `element.rect`.
 * 3. A click on a button, a checkbox or a radio does what a browser does (the
 *    default action, then its events); a disabled control does nothing.
 * ==============================================================================
 */

'use strict';

const { Event, CustomEvent, EventTarget } = require('./comparer-dom-events.cjs');
const { Node, Text, Fragment } = require('./comparer-dom-nodes.cjs');
const { Element, HTML_NS, SVG_NS } = require('./comparer-dom-element.cjs');
const { parse, serialize } = require('./comparer-dom-markup.cjs');
require('./comparer-dom-forms.cjs');

class Document extends Node {
	constructor() {
		super(null);
		this.ownerDocument = this;
		this.nodeType = 9;
		this.idHolders = new Map();
		this.focused = null;
		this.defaultView = null;
		// The width every shown box has, 0 until a test lays the page out.
		this.boxWidth = 0;
		this.readyState = 'complete';
		this.downloads = [];
		// Told each node that joins the tree (a script's load).
		this.onInsert = null;
		this.documentElement = new Element(this, 'html');
		this.head = new Element(this, 'head');
		this.body = new Element(this, 'body');
		this.documentElement.append(this.head, this.body);
		this.childNodes.push(this.documentElement);
		this.documentElement.parentNode = this;
		this.fonts = Object.assign(new EventTarget(), {
			ready: Promise.resolve(),
			status: 'loaded',
			load: () => Promise.resolve([]),
			check: () => true
		});
	}

	get activeElement() {
		return this.focused || this.body;
	}

	/** A browser refuses a name that is not one (InvalidCharacterError). */
	#checkName(name) {
		if (!/^[A-Za-z][A-Za-z0-9-]*$/.test(name))
			throw new Error(`InvalidCharacterError: « ${name} » is not an element's name`);
	}

	createElement(name) {
		this.#checkName(name);
		return new Element(this, name.toLowerCase(), HTML_NS);
	}

	createElementNS(namespace, name) {
		this.#checkName(name);
		return new Element(this, name, namespace);
	}

	createTextNode(text) {
		return new Text(this, String(text));
	}

	createDocumentFragment() {
		return new Fragment(this);
	}

	/** Remembers an element given an id, for getElementById. */
	noteId(id, element) {
		if (!this.idHolders.has(id)) this.idHolders.set(id, new Set());
		this.idHolders.get(id).add(element);
	}

	getElementById(id) {
		// The page asks for its ids thousands of times: the one element in the
		// tree that was given this id answers, else a walk in document order.
		const held = [...(this.idHolders.get(id) || [])].filter(
			(element) => element.attributeMap.get('id') === id && element.getRootNode() === this
		);
		if (held.length === 1) return held[0];
		const find = (node) => {
			for (const child of node.childNodes) {
				if (child.nodeType !== 1) continue;
				if (child.attributeMap.get('id') === id) return child;
				const found = find(child);
				if (found) return found;
			}
			return null;
		};
		return find(this);
	}

	elementFromPoint() {
		return this.pointed || null;
	}
}

module.exports = {
	Document,
	Element,
	Event,
	CustomEvent,
	EventTarget,
	parse,
	serialize,
	SVG_NS
};
