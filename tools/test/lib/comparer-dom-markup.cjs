// tools/test/lib/comparer-dom-markup.cjs

/**
 * ==============================================================================
 * MODULE: Markup of the Comparer's Test DOM
 * DESCRIPTION:
 * Parses the page's markup strings into nodes and writes nodes back, and gives
 * elements their innerHTML.
 * ==============================================================================
 */

'use strict';

const { Text, Comment, Fragment } = require('./comparer-dom-nodes.cjs');
const { Element, HTML_NS, SVG_NS } = require('./comparer-dom-element.cjs');

const VOID = new Set(
	'area base br col embed hr img input link meta source track wbr param'.split(' ')
);
const RAW = new Set(['script', 'style']);
// The end tags HTML lets a list or a table leave out.
const IMPLIED = { li: ['li'], option: ['option'], tr: ['tr'], td: ['td', 'th'], th: ['td', 'th'] };
const TOKEN =
	/<!--([\s\S]*?)-->|<![^>]*>|<\?[^>]*>|<\/([a-zA-Z][\w:-]*)\s*>|<([a-zA-Z][\w:-]*)((?:\s+[^\s"'>/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+))?)*)\s*(\/?)>/g;
const ATTRIBUTE = /([^\s"'>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?/g;
const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00a0' };

const decode = (text) =>
	text.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (whole, body) => {
		if (body[0] !== '#') return ENTITIES[body] === undefined ? whole : ENTITIES[body];
		const hex = body[1] === 'x' || body[1] === 'X';
		return String.fromCodePoint(parseInt(body.slice(hex ? 2 : 1), hex ? 16 : 10));
	});
const escapeText = (text) =>
	text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
const escapeAttr = (text) => escapeText(text).replace(/"/g, '&quot;');

/** The element a start tag opens, under the open element's namespace. */
function elementOf(document, parent, opening, attributeText) {
	const inherited = parent.nodeType === 1 ? parent.namespaceURI : parent.namespace;
	const svg = opening === 'svg' || inherited === SVG_NS;
	const name = svg ? opening : opening.toLowerCase();
	const element = new Element(document, name, svg ? SVG_NS : inherited);
	for (const [, key, double, single, bare] of (attributeText || '').matchAll(ATTRIBUTE))
		element.setAttribute(key, decode(double ?? single ?? bare ?? ''));
	return element;
}

/** Closes the innermost open element of a name, and all it holds. */
function close(stack, name) {
	for (let i = stack.length - 1; i > 0; i--)
		if (stack[i].localName.toLowerCase() === name.toLowerCase()) {
			stack.length = i;
			return;
		}
}

/** Opens a start tag; returns where the reading goes on. */
function open(document, stack, html, match) {
	const [, , , opening, attributeText, selfClosing] = match;
	const after = match.index + match[0].length;
	const element = elementOf(document, stack[stack.length - 1], opening, attributeText);
	const name = element.localName;
	if (IMPLIED[name] && IMPLIED[name].includes(stack[stack.length - 1].localName)) stack.pop();
	stack[stack.length - 1].appendChild(element);
	if (!RAW.has(name)) {
		if (!selfClosing && !VOID.has(name)) stack.push(element);
		return after;
	}
	const end = html.indexOf(`</${name}`, after);
	const stop = end < 0 ? html.length : end;
	element.textContent = html.slice(after, stop);
	return html.indexOf('>', stop) + 1 || html.length;
}

/** Parses a markup string into nodes of a document. */
function parse(document, html, namespace) {
	const root = new Fragment(document);
	root.namespace = namespace || HTML_NS;
	const stack = [root];
	const pattern = new RegExp(TOKEN);
	let at = 0;
	let match;
	const text = (to) => {
		if (to <= at) return;
		stack[stack.length - 1].appendChild(new Text(document, decode(html.slice(at, to))));
	};
	while ((match = pattern.exec(html))) {
		text(match.index);
		at = pattern.lastIndex;
		const [, comment, closing, opening] = match;
		if (comment !== undefined) stack[stack.length - 1].appendChild(new Comment(document, comment));
		else if (closing) close(stack, closing);
		else if (opening) at = pattern.lastIndex = open(document, stack, html, match);
	}
	text(html.length);
	const nodes = root.childNodes.slice();
	for (const node of nodes) node.remove();
	return nodes;
}

function serialize(node) {
	if (node.nodeType === 3) return escapeText(node.data);
	if (node.nodeType === 8) return `<!--${node.data}-->`;
	if (node.nodeType !== 1) return node.childNodes.map(serialize).join('');
	const attributes = node.attributes
		.map(({ name, value }) => ` ${name}="${escapeAttr(value)}"`)
		.join('');
	if (VOID.has(node.localName)) return `<${node.localName}${attributes}>`;
	return `<${node.localName}${attributes}>${node.innerHTML}</${node.localName}>`;
}

Object.defineProperties(Element.prototype, {
	innerHTML: {
		configurable: true,
		get() {
			return this.childNodes.map(serialize).join('');
		},
		set(html) {
			this.replaceChildren();
			for (const node of parse(this.ownerDocument, String(html), this.namespaceURI))
				this.appendChild(node);
		}
	},
	outerHTML: {
		configurable: true,
		get() {
			return serialize(this);
		}
	}
});

module.exports = { parse, serialize };
