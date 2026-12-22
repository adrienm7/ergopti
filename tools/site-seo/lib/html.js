// tools/site-seo/lib/html.js

/**
 * ==============================================================================
 * MODULE: Prerendered HTML Reader
 * DESCRIPTION:
 * A small tolerant HTML tokenizer and tree builder for the site's prerendered
 * output. The SEO generators and the post-build gate read pages the build has
 * already written, whatever framework wrote them, so they need the document
 * tree (head metadata, headings, links, images, JSON-LD) without a browser and
 * without a parser dependency the site does not otherwise ship.
 *
 * FEATURES & RATIONALE:
 * 1. Raw-text elements (script, style, textarea, title) keep their content
 *    verbatim, so a `<` inside JSON-LD or inline code never opens a tag.
 * 2. Void elements and self-closing syntax never take children; an unmatched
 *    end tag closes up to its nearest open ancestor, as browsers recover.
 * 3. Entities are decoded in text and attribute values (named subset,
 *    decimal and hexadecimal), since titles and descriptions are compared
 *    by their visible characters.
 * ==============================================================================
 */

const VOID_ELEMENTS = new Set([
	'area',
	'base',
	'br',
	'col',
	'embed',
	'hr',
	'img',
	'input',
	'link',
	'meta',
	'param',
	'source',
	'track',
	'wbr'
]);

const RAW_TEXT_ELEMENTS = new Set(['script', 'style', 'textarea', 'title']);

// Elements whose text is not part of the visible reading content.
const HIDDEN_TEXT_ELEMENTS = new Set(['script', 'style', 'template', 'noscript', 'svg', 'head']);

const NAMED_ENTITIES = {
	amp: '&',
	lt: '<',
	gt: '>',
	quot: '"',
	apos: "'",
	nbsp: '\u00a0',
	rsquo: '\u2019',
	lsquo: '\u2018',
	rdquo: '\u201d',
	ldquo: '\u201c',
	laquo: '\u00ab',
	raquo: '\u00bb',
	hellip: '\u2026',
	mdash: '\u2014',
	ndash: '\u2013',
	copy: '\u00a9',
	eacute: '\u00e9',
	egrave: '\u00e8',
	agrave: '\u00e0',
	ccedil: '\u00e7'
};

/**
 * Decodes the HTML character references of a text or attribute value.
 * @param {string} text Raw text.
 * @returns {string} The decoded text.
 */
export function decodeEntities(text) {
	return text.replace(/&(#x[0-9a-f]+|#[0-9]+|[a-z][a-z0-9]*);/gi, (whole, ref) => {
		if (ref[0] === '#') {
			const code =
				ref[1] === 'x' || ref[1] === 'X' ? parseInt(ref.slice(2), 16) : parseInt(ref.slice(1), 10);
			return Number.isFinite(code) && code <= 0x10ffff ? String.fromCodePoint(code) : whole;
		}
		const named = NAMED_ENTITIES[ref.toLowerCase()];
		return named === undefined ? whole : named;
	});
}

/**
 * Escapes text for an HTML text node or a double-quoted attribute value.
 * @param {string} text Plain text.
 * @returns {string} Escaped text.
 */
export function escapeHtml(text) {
	return String(text)
		.replace(/&/g, '&amp;')
		.replace(/</g, '&lt;')
		.replace(/>/g, '&gt;')
		.replace(/"/g, '&quot;');
}

function parseAttributes(source) {
	const attributes = {};
	const pattern = /([^\s"'>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g;
	for (const match of source.matchAll(pattern)) {
		const name = match[1].toLowerCase();
		if (Object.hasOwn(attributes, name)) continue;
		const value = match[2] ?? match[3] ?? match[4] ?? '';
		attributes[name] = decodeEntities(value);
	}
	return attributes;
}

/**
 * Parses an HTML document into a light element tree.
 * @param {string} html The document source.
 * @returns {{type: 'root', children: Array<object>}} The root node; elements
 *   are `{type: 'element', tag, attrs, children, parent}` and text nodes
 *   `{type: 'text', text, parent}`.
 */
export function parseHtml(html) {
	const root = { type: 'root', tag: '#root', attrs: {}, children: [], parent: null };
	const stack = [root];
	const current = () => stack[stack.length - 1];
	let index = 0;
	const length = html.length;
	const pushText = (text) => {
		if (text)
			current().children.push({ type: 'text', text: decodeEntities(text), parent: current() });
	};
	while (index < length) {
		const open = html.indexOf('<', index);
		if (open === -1) {
			pushText(html.slice(index));
			break;
		}
		if (open > index) pushText(html.slice(index, open));
		if (html.startsWith('<!--', open)) {
			const end = html.indexOf('-->', open + 4);
			index = end === -1 ? length : end + 3;
			continue;
		}
		if (html[open + 1] === '!' || html[open + 1] === '?') {
			const end = html.indexOf('>', open);
			index = end === -1 ? length : end + 1;
			continue;
		}
		const endTag = /^<\/([a-zA-Z][\w:-]*)\s*>/.exec(html.slice(open, open + 200));
		if (endTag) {
			const tag = endTag[1].toLowerCase();
			const at = stack.findLastIndex((node) => node.tag === tag);
			if (at > 0) stack.length = at;
			index = open + endTag[0].length;
			continue;
		}
		const startTag =
			/^<([a-zA-Z][\w:-]*)((?:\s+[^\s"'>/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'=<>`]+))?)*)\s*(\/?)>/.exec(
				html.slice(open)
			);
		if (!startTag) {
			pushText('<');
			index = open + 1;
			continue;
		}
		const tag = startTag[1].toLowerCase();
		const element = {
			type: 'element',
			tag,
			attrs: parseAttributes(startTag[2]),
			children: [],
			parent: current()
		};
		current().children.push(element);
		index = open + startTag[0].length;
		if (VOID_ELEMENTS.has(tag) || startTag[3] === '/') continue;
		if (RAW_TEXT_ELEMENTS.has(tag)) {
			const close = html.toLowerCase().indexOf(`</${tag}`, index);
			const end = close === -1 ? length : close;
			const raw = html.slice(index, end);
			if (raw) {
				element.children.push({
					type: 'text',
					text: tag === 'script' || tag === 'style' ? raw : decodeEntities(raw),
					parent: element
				});
			}
			const closeEnd = close === -1 ? length : html.indexOf('>', close) + 1;
			index = closeEnd > 0 ? closeEnd : length;
			continue;
		}
		stack.push(element);
	}
	return root;
}

/**
 * Lists every element below a node, in document order.
 * @param {object} node A tree node.
 * @param {(element: object) => boolean} [predicate] Keeps only matching elements.
 * @returns {Array<object>} The elements.
 */
export function findAll(node, predicate = () => true) {
	const out = [];
	const walk = (parent) => {
		for (const child of parent.children) {
			if (child.type !== 'element') continue;
			if (predicate(child)) out.push(child);
			walk(child);
		}
	};
	walk(node);
	return out;
}

/**
 * The first element below a node with the given tag, or null.
 * @param {object} node A tree node.
 * @param {string} tag Lowercase tag name.
 * @returns {object | null} The element.
 */
export function findFirst(node, tag) {
	return findAll(node, (element) => element.tag === tag)[0] ?? null;
}

/**
 * The text content of a node, whitespace collapsed.
 * @param {object} node A tree node.
 * @param {{visibleOnly?: boolean}} [options] Skips script, style, svg and
 *   similar non-reading content when visibleOnly is true.
 * @returns {string} The text.
 */
export function textContent(node, { visibleOnly = false } = {}) {
	const parts = [];
	const walk = (current) => {
		for (const child of current.children) {
			if (child.type === 'text') parts.push(child.text);
			else if (!(visibleOnly && (HIDDEN_TEXT_ELEMENTS.has(child.tag) || isHidden(child))))
				walk(child);
		}
	};
	if (node.type === 'text') return node.text.replace(/\s+/g, ' ').trim();
	walk(node);
	return parts.join(' ').replace(/\s+/g, ' ').trim();
}

/**
 * Whether an element is hidden from every reader by its own attributes.
 * @param {object} element An element.
 * @returns {boolean} True for `hidden` or `aria-hidden="true"`.
 */
export function isHidden(element) {
	return Object.hasOwn(element.attrs, 'hidden') || element.attrs['aria-hidden'] === 'true';
}
