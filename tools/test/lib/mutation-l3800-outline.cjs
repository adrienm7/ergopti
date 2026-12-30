// tools/test/lib/mutation-l3800-outline.cjs

/**
 * ==============================================================================
 * MODULE: Outline of a Layout Editor Panel
 * DESCRIPTION:
 * A panel written as one line per element: its tag, its attributes and its own
 * words. It states what a panel is made of, as a screen reader and the
 * stylesheet meet it (headings, lists, labels, landmarks, classes, names).
 * ==============================================================================
 */

'use strict';

/** The words written in the element itself, outside its child elements. */
const ownText = (element) =>
	Array.from(element.childNodes)
		.filter((node) => node.nodeType === 3)
		.map((node) => node.textContent)
		.join('');

function line(element) {
	const attributes = Array.from(element.attributeMap, ([name, value]) =>
		value === '' ? name : `${name}=${value}`
	);
	const words = ownText(element);
	return [element.localName, ...attributes, words ? JSON.stringify(words) : '']
		.filter(Boolean)
		.join(' ');
}

/**
 * The outline of an element and what it holds, indented by depth.
 * @param {object} element - A node of the booted page.
 * @param {string[]} [closed] - Tags whose children are left out.
 * @returns {string[]} One line per element.
 */
function outline(element, closed = [], depth = 0) {
	const own = `${'  '.repeat(depth)}${line(element)}`;
	if (closed.includes(element.localName)) return [own];
	const below = Array.from(element.childNodes)
		.filter((node) => node.nodeType === 1)
		.flatMap((child) => outline(child, closed, depth + 1));
	return [own, ...below];
}

module.exports = { outline };
