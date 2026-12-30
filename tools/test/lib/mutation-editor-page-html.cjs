// tools/test/lib/mutation-editor-page-html.cjs

/**
 * ==============================================================================
 * MODULE: Small Page Tree — HTML
 * DESCRIPTION:
 * Reads the markup of index.html and of the strings the editor assigns to
 * innerHTML into nodes, and writes nodes back as markup. An unknown entity or an
 * unbalanced closing tag throws: markup the editor writes must be well formed.
 * ==============================================================================
 */

'use strict';

const VOID = new Set(['br', 'hr', 'img', 'input', 'link', 'meta']);
const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', '#039': "'", nbsp: '\u00a0' };

const TOKEN =
	/<!--[\s\S]*?-->|<!doctype[^>]*>|<\/([a-zA-Z][\w-]*)\s*>|<([a-zA-Z][\w-]*)((?:\s+[^\s"'=<>/]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'>]+))?)*)\s*\/?>|([^<]+|<)/g;
const ATTRIBUTE = /([^\s"'=<>/]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/g;

/** Decodes the entities of a text. */
function decode(text) {
	return text.replace(/&(#?\w+);/g, (whole, name) => {
		if (!(name in ENTITIES)) throw new Error('unknown entity: ' + whole);
		return ENTITIES[name];
	});
}

/**
 * Appends the nodes a markup describes to an element.
 * @param {object} root - The element.
 * @param {string} html - The markup.
 */
function parseInto(root, html) {
	const doc = root.ownerDocument;
	const stack = [root];
	for (const [, closing, opening, attributes, text] of html.matchAll(TOKEN)) {
		const top = stack[stack.length - 1];
		if (closing) {
			if (stack.length < 2 || top.tagName !== closing.toUpperCase())
				throw new Error('unbalanced </' + closing + '> in: ' + html.slice(0, 200));
			stack.pop();
		} else if (opening) {
			const element = doc.createElement(opening);
			for (const [, name, a, b, c] of attributes.matchAll(ATTRIBUTE))
				element.setAttribute(name, decode(a ?? b ?? c ?? ''));
			top.appendChild(element);
			if (!VOID.has(opening.toLowerCase())) stack.push(element);
		} else if (text !== undefined) {
			const data = decode(text);
			const last = top.childNodes[top.childNodes.length - 1];
			if (last && last.nodeType === 3) last.data += data;
			else top.appendChild(doc.createTextNode(data));
		}
	}
}

const escape = (value, attribute) =>
	value
		.replace(/&/g, '&amp;')
		.replace(/</g, '&lt;')
		.replace(/>/g, '&gt;')
		.replace(/\u00a0/g, '&nbsp;')
		.replace(/"/g, attribute ? '&quot;' : '"');

/**
 * @param {object} node - A node.
 * @returns {string} Its markup, as a browser's innerHTML writes it.
 */
function serialize(node) {
	if (node.nodeType === 3) return escape(node.data, false);
	const tag = node.tagName.toLowerCase();
	const attributes = [...node.attributes]
		.map(([name, value]) => ` ${name}="${escape(value, true)}"`)
		.join('');
	if (VOID.has(tag)) return `<${tag}${attributes}>`;
	return `<${tag}${attributes}>${node.childNodes.map(serialize).join('')}</${tag}>`;
}

module.exports = { parseInto, serialize };
