// tools/test/lib/mutation-editor-page-document.cjs

/**
 * ==============================================================================
 * MODULE: Small Page Tree — Document, Caret and Events
 * DESCRIPTION:
 * The document of the small page tree: element lookups, the focus, the caret and
 * selection, and events that travel as in a browser (capture from the window,
 * the target's inline attribute, then the bubble back up).
 * ==============================================================================
 */

'use strict';

const { Text, Element, Fragment } = require('./mutation-editor-page-dom.cjs');
const { Range, Selection } = require('./mutation-editor-page-range.cjs');

// Events that stay on their target.
const NO_BUBBLE = new Set(['focus', 'blur', 'toggle']);

/** A document. It listens like an element and holds the focus and the caret. */
class Document extends Element {
	constructor(run) {
		super(null, '#document');
		this.ownerDocument = this;
		this.run = run;
		this.documentElement = new Element(this, 'html');
		this.body = null;
		this.focused = null;
		this.selection = new Selection(this);
		this.view = null;
	}
	createElement(tag) {
		return new Element(this, tag);
	}
	createTextNode(data) {
		return new Text(this, data);
	}
	createDocumentFragment() {
		return new Fragment(this);
	}
	createRange() {
		return new Range(this);
	}
	getElementById(id) {
		return this.documentElement.querySelector('#' + id);
	}
	querySelector(selector) {
		return this.documentElement.querySelector(selector);
	}
	querySelectorAll(selector) {
		return this.documentElement.querySelectorAll(selector);
	}
	get activeElement() {
		return this.focused || this.body;
	}
	/** A removed subtree loses the focus without an event. */
	forgetFocusIn(node) {
		if (this.focused && node.contains(this.focused)) this.focused = null;
	}
	moveFocus(next) {
		const old = this.focused;
		if (old === next) return;
		this.focused = null;
		if (old) {
			this.dispatch(old, { type: 'blur' });
			this.dispatch(old, { type: 'focusout' });
		}
		this.focused = next;
		if (next) {
			this.dispatch(next, { type: 'focus' });
			this.dispatch(next, { type: 'focusin' });
		}
	}
	/** Sends an event to a target; false when a handler prevented its default. */
	dispatch(target, event) {
		const path = [];
		for (let node = target; node && node !== this.view && node !== this; node = node.parentNode)
			path.push(node);
		if (target !== this.view) path.push(this);
		path.push(this.view);
		Object.assign(event, {
			target,
			defaultPrevented: false,
			stopped: false,
			preventDefault: () => (event.defaultPrevented = true),
			stopPropagation: () => (event.stopped = true)
		});
		const call = (node, capture) => {
			event.currentTarget = node;
			for (const listener of [...node.listeners]) {
				if (listener.type !== event.type || listener.capture !== capture) continue;
				if (listener.once) node.removeEventListener(listener.type, listener.fn, { capture });
				listener.fn.call(node, event);
			}
		};
		for (let i = path.length - 1; i > 0 && !event.stopped; i -= 1) call(path[i], true);
		const bubbling = NO_BUBBLE.has(event.type) ? [path[0]] : path;
		for (const node of bubbling) {
			if (event.stopped) break;
			if (node === target) call(node, true);
			this.inline(node, event);
			call(node, false);
		}
		return !event.defaultPrevented;
	}
	/** Runs the on… attribute of a node, as the page's code. */
	inline(node, event) {
		const code = node.getAttribute && node.getAttribute('on' + event.type);
		if (!code) return;
		event.currentTarget = node;
		this.run(code, node, event);
	}
}

module.exports = { Document };
