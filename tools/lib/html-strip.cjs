// tools/lib/html-strip.cjs

/**
 * ==============================================================================
 * MODULE: HTML Strip
 * DESCRIPTION:
 * Reads the text of HTML or XML the tools hold: the repository's own pages and
 * components, or pages a corpus import downloaded. It drops comments, chosen
 * elements with their content, and tags, never to render the result, only to
 * read or count its words.
 *
 * FEATURES & RATIONALE:
 * 1. One left-to-right scan: each removal resumes after the part it removed
 *    and the result is never scanned again, so removing one block cannot
 *    splice its neighbours into a new "<script" or "<!--" that a later pass
 *    would read, which a chain of regular-expression replacements can.
 * 2. HTML rules, not lookalikes: tag names match in any case, an end tag may
 *    carry whitespace or attributes before its ">", a tag the scan keeps is
 *    kept whole (a "<" inside it starts nothing), raw text inside a removed
 *    element hides any "<!--" or tag it holds, and a comment closes at "-->",
 *    "--!>", or abruptly at "<!-->" and "<!--->", as the HTML tokenizer reads
 *    them.
 * 3. Fail fast: an unclosed comment, removed element or tag is refused
 *    instead of hiding the rest of the text from the reader.
 * ==============================================================================
 */

'use strict';

// =========================================
// =========================================
// ======= 1/ Scanning helpers =============
// =========================================
// =========================================

const COMMENT_OPEN = '<!--';
const COMMENT_CLOSE = /--!?>/g;
const NAME_END = /[\s/>]/;
// "<" then a letter, or "</" then a letter: where the HTML tokenizer opens a tag.
const TAG_START = /^<\/?[A-Za-z]/;
// Elements whose content is raw text, which "/>" never closes.
const RAW_TEXT = new Set(['script', 'style']);

/**
 * The offset just after the comment that starts at `start`.
 * @param {string} html Text.
 * @param {number} start Offset of "<!--".
 * @returns {number} Offset after the comment.
 * @throws {Error} When the comment is never closed.
 */
function commentEnd(html, start) {
	const body = start + COMMENT_OPEN.length;
	if (html.startsWith('>', body)) return body + 1;
	if (html.startsWith('->', body)) return body + 2;
	COMMENT_CLOSE.lastIndex = body;
	const end = COMMENT_CLOSE.exec(html);
	if (!end) throw new Error(`unclosed HTML comment at offset ${start}`);
	return end.index + end[0].length;
}

/**
 * The lower-case name of the tag that starts at `at` with the given prefix
 * ("<" or "</"), when one of the wanted names follows it.
 * @param {string} html Text.
 * @param {number} at Offset of "<".
 * @param {string} prefix "<" or "</".
 * @param {Iterable<string>} names Lower-case element names.
 * @returns {string|null} The matched name, or null.
 */
function tagNameAt(html, at, prefix, names) {
	if (!html.startsWith(prefix, at)) return null;
	const from = at + prefix.length;
	for (const name of names) {
		const after = from + name.length;
		if (after >= html.length || !NAME_END.test(html[after])) continue;
		if (html.slice(from, after).toLowerCase() === name) return name;
	}
	return null;
}

/**
 * The offset of the ">" that closes the tag starting at `at`.
 * @param {string} html Text.
 * @param {number} at Offset of "<".
 * @returns {number} Offset of ">".
 * @throws {Error} When the tag is never closed.
 */
function tagClose(html, at) {
	const close = html.indexOf('>', at);
	if (close === -1) throw new Error(`unclosed tag at offset ${at}`);
	return close;
}

/**
 * The offset just after the first end tag of `name` from `from` on.
 * @param {string} html Text.
 * @param {number} from Offset to search from.
 * @param {string} name Lower-case element name.
 * @param {number} start Offset of the element, for the error message.
 * @returns {number} Offset after the end tag.
 * @throws {Error} When the element is never closed.
 */
function endTagEnd(html, from, name, start) {
	for (let at = html.indexOf('</', from); at !== -1; at = html.indexOf('</', at + 2)) {
		if (tagNameAt(html, at, '</', [name])) return tagClose(html, at) + 1;
	}
	throw new Error(`unclosed <${name}> element at offset ${start}`);
}

// =====================================
// =====================================
// ======= 2/ Public API ===============
// =====================================
// =====================================

/**
 * Removes every comment of an HTML text.
 * @param {string} html Page text.
 * @returns {string} The text without its comments.
 * @throws {Error} When a comment is never closed.
 */
function stripHtmlComments(html) {
	return stripHtmlBlocks(html, []);
}

/**
 * Removes the comments and the chosen elements, start tag to first end tag,
 * of an HTML text.
 * @param {string} html Page text.
 * @param {string[]|function(string, string): boolean} select Lower-case
 *   element names, or a predicate given the lower-case name and the raw start
 *   tag of every element.
 * @param {{blank?: boolean, names?: string[]}} [options] blank: replace each
 *   removed character but line breaks with a space, so offsets and line
 *   numbers stay; names: the element names a predicate is asked about.
 * @returns {string} The remaining text.
 * @throws {Error} When a comment, a chosen element or its start tag is never closed.
 */
function stripHtmlBlocks(html, select, options = {}) {
	const names = Array.isArray(select) ? select : options.names;
	if (!Array.isArray(names)) throw new TypeError('stripHtmlBlocks needs the element names');
	const chosen = Array.isArray(select) ? () => true : select;
	const parts = [];
	const drop = (from, to) => {
		if (options.blank) parts.push(html.slice(from, to).replace(/[^\n]/g, ' '));
	};
	let position = 0;
	let at = html.indexOf('<', position);
	while (at !== -1) {
		let end = -1;
		if (html.startsWith(COMMENT_OPEN, at)) end = commentEnd(html, at);
		else {
			const name = tagNameAt(html, at, '<', names);
			const close = name ? tagClose(html, at) : html.indexOf('>', at);
			if (name && chosen(name, html.slice(at, close + 1)))
				end =
					html[close - 1] === '/' && !RAW_TEXT.has(name)
						? close + 1
						: endTagEnd(html, close + 1, name, at);
			// Any other tag is kept whole: a "<" inside it belongs to its name or
			// attributes, as HTML reads it, and starts no element.
			else if (TAG_START.test(html.slice(at, at + 3)) && close !== -1) {
				at = html.indexOf('<', close + 1);
				continue;
			}
		}
		if (end === -1) {
			at = html.indexOf('<', at + 1);
			continue;
		}
		parts.push(html.slice(position, at));
		drop(at, end);
		position = end;
		at = html.indexOf('<', position);
	}
	parts.push(html.slice(position));
	return parts.join('');
}

/**
 * Removes every tag of an HTML or XML fragment, keeping the text between them.
 * The result holds no "<".
 * @param {string} html Fragment text, whose literal "<" is written "&lt;".
 * @returns {string} The fragment's text, entities left as written.
 * @throws {Error} When a tag is never closed.
 */
function stripTags(html) {
	const parts = [];
	let position = 0;
	for (let at = html.indexOf('<'); at !== -1; at = html.indexOf('<', position)) {
		parts.push(html.slice(position, at));
		position = tagClose(html, at) + 1;
	}
	parts.push(html.slice(position));
	return parts.join('');
}

module.exports = { stripHtmlBlocks, stripHtmlComments, stripTags };
