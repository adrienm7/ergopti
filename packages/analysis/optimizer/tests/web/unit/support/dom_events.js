// packages/analysis/optimizer/tests/web/unit/support/dom_events.js

/**
 * ==============================================================================
 * MODULE: DOM Events
 * DESCRIPTION:
 * What hears events on a page: listeners, and events that bubble up from a target.
 * ==============================================================================
 */

'use strict';

/** What hears events: elements, the document and the window. */
class Target {
	constructor() {
		Object.defineProperty(this, 'heard', { value: new Map() });
	}

	addEventListener(type, listener) {
		if (typeof listener !== 'function') throw new TypeError(`page_dom: no listener for ${type}`);
		if (!this.heard.has(type)) this.heard.set(type, new Set());
		this.heard.get(type).add(listener);
	}

	removeEventListener(type, listener) {
		if (this.heard.has(type)) this.heard.get(type).delete(listener);
	}

	/** Runs the listeners from the target up; returns false once default is prevented. */
	dispatchEvent(event) {
		event.target = this;
		event.defaultPrevented = false;
		let stopped = false;
		event.preventDefault = () => {
			event.defaultPrevented = true;
		};
		event.stopPropagation = () => {
			stopped = true;
		};
		for (let node = this; node && !stopped; node = event.bubbles ? node.eventParent : null) {
			event.currentTarget = node;
			for (const listener of [...(node.heard.get(event.type) || [])]) listener.call(node, event);
		}
		return !event.defaultPrevented;
	}
}

module.exports = { Target };
