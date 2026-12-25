// tools/test/lib/comparer-dom-events.cjs

/**
 * ==============================================================================
 * MODULE: Events of the Comparer's Test DOM
 * DESCRIPTION:
 * The events a page dispatches: capture, target and bubble phases, `once`
 * listeners and the `on<type>` property.
 * ==============================================================================
 */

'use strict';

class Event {
	constructor(type, init) {
		const options = init || {};
		this.type = String(type);
		this.bubbles = Boolean(options.bubbles);
		this.cancelable = Boolean(options.cancelable);
		this.defaultPrevented = false;
		this.stopped = false;
		this.stoppedNow = false;
		this.target = null;
		this.currentTarget = null;
		this.timeStamp = 0;
		for (const key of Object.keys(options))
			if (!['bubbles', 'cancelable'].includes(key)) this[key] = options[key];
	}

	preventDefault() {
		this.defaultPrevented = true;
	}

	stopPropagation() {
		this.stopped = true;
	}

	stopImmediatePropagation() {
		this.stopped = true;
		this.stoppedNow = true;
	}

	composedPath() {
		const path = [];
		for (let node = this.target; node; node = node.parentNode) path.push(node);
		return path;
	}
}

class CustomEvent extends Event {
	constructor(type, init) {
		super(type, init);
		if (!init || !('detail' in init)) this.detail = null;
	}
}

class EventTarget {
	constructor() {
		this.listeners = new Map();
	}

	addEventListener(type, handler, options) {
		if (!handler) return;
		const capture = options === true || Boolean(options && options.capture);
		const once = Boolean(options && options.once);
		const list = this.listeners.get(type) || [];
		if (list.some((l) => l.handler === handler && l.capture === capture)) return;
		list.push({ handler, capture, once });
		this.listeners.set(type, list);
	}

	removeEventListener(type, handler, options) {
		const capture = options === true || Boolean(options && options.capture);
		const list = this.listeners.get(type);
		if (!list) return;
		const at = list.findIndex((l) => l.handler === handler && l.capture === capture);
		if (at >= 0) list.splice(at, 1);
	}

	invoke(event, capture) {
		event.currentTarget = this;
		for (const entry of (this.listeners.get(event.type) || []).slice()) {
			if (capture !== null && entry.capture !== capture) continue;
			if (entry.once) this.removeEventListener(event.type, entry.handler, entry.capture);
			if (typeof entry.handler === 'function') entry.handler.call(this, event);
			else entry.handler.handleEvent(event);
			if (event.stoppedNow) return;
		}
		const property = this[`on${event.type}`];
		if (capture !== true && typeof property === 'function') property.call(this, event);
	}

	dispatchEvent(event) {
		event.target = this;
		const path = [];
		for (let node = this.parentNode; node; node = node.parentNode) path.push(node);
		if (this.ownerDocument && this.isConnected && this.ownerDocument.defaultView)
			path.push(this.ownerDocument.defaultView);
		else if (this.defaultView) path.push(this.defaultView);
		for (let i = path.length - 1; i >= 0 && !event.stopped; i--) path[i].invoke(event, true);
		if (!event.stopped) this.invoke(event, null);
		if (event.bubbles)
			for (let i = 0; i < path.length && !event.stopped; i++) path[i].invoke(event, false);
		event.currentTarget = null;
		return !event.defaultPrevented;
	}
}

module.exports = { Event, CustomEvent, EventTarget };
