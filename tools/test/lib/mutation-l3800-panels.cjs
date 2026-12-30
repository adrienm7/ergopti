// tools/test/lib/mutation-l3800-panels.cjs

/**
 * ==============================================================================
 * MODULE: Panels of the Layout Editor as Their User Meets Them
 * DESCRIPTION:
 * A panel as its user and their screen reader meet it: each element with the
 * attributes it carries (its look comes from them), its words, and what a field
 * holds. A test states a whole panel in a few lines and fails on any change of
 * its structure, its names or its labels.
 * ==============================================================================
 */

'use strict';

const { Element } = require('./comparer-dom.cjs');
const { boot } = require('./mutation-layout-editor-page.cjs');

const HELD = new Set(['input', 'select']);
// A longer drop-down is stated by its first and last options and its length.
const SHORT_LIST = 8;

/** The head of one element: `tag attribute=value … holds:value !disabled`. */
function head(element) {
	const tag = element.localName;
	const parts = [tag];
	for (const { name, value } of element.attributes) parts.push(`${name}=${value}`);
	if (HELD.has(tag) && element.type !== 'checkbox') parts.push(`holds:${element.value}`);
	if (element.type === 'checkbox' && element.checked) parts.push('*checked');
	if (element.disabled) parts.push('!disabled');
	return parts.join(' ');
}

/** An element as [head, ...children]; a text node as its text. */
function outline(node) {
	if (node.nodeType !== 1) return node.textContent;
	const children = Array.from(node.childNodes, outline);
	if (node.localName !== 'select' || children.length <= SHORT_LIST)
		return [head(node), ...children];
	const count = `… ${children.length} in all`;
	return [head(node), ...children.slice(0, 2), count, children[children.length - 1]];
}

/**
 * Makes drop-downs shown as lists (size over 1) behave as a browser does: they
 * select nothing by themselves, where a closed drop-down selects its first.
 */
function listBoxesSelectNothing() {
	const selected = Object.getOwnPropertyDescriptor(Element.prototype, 'selected');
	Object.defineProperty(Element.prototype, 'selected', {
		...selected,
		get() {
			const select = this.closest('select');
			const list = select && Number(select.getAttribute('size')) > 1;
			if (list && !this.hasAttribute('selected') && this.chosen !== true) return false;
			return selected.get.call(this);
		}
	});
}

/** A page with one board key chosen. */
async function onKey(code, options) {
	const page = await boot(options);
	await page.selectKey(code);
	return page;
}

/** The [value, label] pairs of a drop-down. */
const choices = (page, selector) =>
	page.get(selector).options.map((option) => [option.value, option.textContent]);

/** The name the Undo button gives the last edit, without its shortcut. */
function undoStep(page) {
	const found = /^Undo: (.*) \([^()]*\)$/.exec(page.get('#le-undo').getAttribute('aria-label'));
	return found ? found[1] : '';
}

module.exports = { outline, listBoxesSelectNothing, onKey, choices, undoStep };
