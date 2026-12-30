// tools/test/outside_lots/support/page_nodes.cjs

/**
 * ==============================================================================
 * MODULE: Page Nodes
 * DESCRIPTION:
 * Nodes that record what a page does to them.
 * ==============================================================================
 */

'use strict';

/** A node that records what a page does to it. */
function node(tag) {
	return {
		tag,
		children: [],
		dataset: {},
		attributes: {},
		listeners: {},
		set textContent(text) {
			this.text = text;
			this.children = [];
		},
		get textContent() {
			return this.text;
		},
		appendChild(child) {
			this.children.push(child);
		},
		append(child) {
			this.children.push(child);
		},
		setAttribute(name, value) {
			this.attributes[name] = value;
		},
		removeAttribute(name) {
			delete this.attributes[name];
		},
		addEventListener(type, call) {
			this.listeners[type] = call;
		}
	};
}

const entries = (...ids) => ids.map((id) => ({ id }));

module.exports = { entries, node };
