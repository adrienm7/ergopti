// tools/test/svelte-site/support/site-static-tree.cjs

/**
 * ==============================================================================
 * MODULE: Site Static Tree
 * DESCRIPTION:
 * Elements that hold their children, for a page script that reads what it has
 * just drawn: the declared answers of site-static-page.cjs cannot follow it.
 *
 * FEATURES & RATIONALE:
 * 1. A selector is one tag, one class or one data attribute; any other throws.
 * 2. An event goes up from its target as in a page, so one listener on a figure
 *    hears every key.
 * ==============================================================================
 */

'use strict';

const { Element } = require('./site-static-page.cjs');

const camel = (name) => name.replace(/-(\w)/g, (_, letter) => letter.toUpperCase());

/** An element of a drawn tree. */
class TreeElement extends Element {
	constructor(tag, { classes = '', ...properties } = {}, ...children) {
		super(tag, properties);
		this.names = new Set(classes.split(' ').filter(Boolean));
		this.classList = {
			add: (name) => this.names.add(name),
			remove: (name) => this.names.delete(name),
			contains: (name) => this.names.has(name)
		};
		this.append(...children);
	}

	matches(selector) {
		const [, dot, name, data] = /^(?:(\.)?([\w-]+)|\[data-([\w-]+)\])$/.exec(selector) ?? [];
		if (data) return camel(data) in this.dataset;
		if (!name) throw new Error(`Unexpected selector: ${selector}`);
		return dot ? this.names.has(name) : this.tagName === name.toUpperCase();
	}

	querySelectorAll(selector) {
		return this.children.flatMap((child) => [
			...(child.matches(selector) ? [child] : []),
			...child.querySelectorAll(selector)
		]);
	}

	closest(selector) {
		return this.matches(selector) ? this : (this.parentNode?.closest?.(selector) ?? null);
	}

	removeAttribute(name) {
		delete this.attributes[name];
	}

	hasAttribute(name) {
		return name in this.attributes;
	}

	getAttribute(name) {
		return this.attributes[name] ?? null;
	}

	toggleAttribute(name, on) {
		if (on) this.setAttribute(name, '');
		else this.removeAttribute(name);
	}

	/** Deliver an event to this element and to those around it. */
	async dispatch(type, event = {}) {
		const sent = { target: this, preventDefault: () => (sent.prevented = true), ...event };
		for (let at = this; at; at = at.parentNode) await at.emit(type, sent);
		return sent;
	}
}

module.exports = { TreeElement };
