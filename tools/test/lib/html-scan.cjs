// tools/test/lib/html-scan.cjs

/**
 * ==============================================================================
 * MODULE: HTML Scan
 * DESCRIPTION:
 * The few HTML readings the test harnesses make of the repository's own pages:
 * dropping comments, and listing script elements or resource tags.
 *
 * FEATURES & RATIONALE:
 * 1. HTML rules, not lookalikes: tag names match in any case, an end tag may
 *    carry whitespace before its ">", and a comment closes at "-->", "--!>",
 *    or abruptly at "<!-->" and "<!--->", as the HTML tokenizer reads them.
 * 2. One comment scanner: comments are removed by {tools.lib}/text/html-strip.cjs,
 *    the left-to-right scan the tools share, so removing one cannot splice
 *    its neighbours into a new "<!--", and an unclosed one is refused.
 * ==============================================================================
 */

'use strict';

const { stripHtmlComments } = require('../../lib/text/html-strip.cjs');

// A script element: the start tag, its raw text, then the first end tag, which
// HTML reads as "</script" followed by whitespace, "/" or ">".
const SCRIPT_ELEMENT = /<script(?=[\s/>])([^>]*)>([\s\S]*?)<\/script(?:[\s/][^>]*)?>/gi;

/**
 * Lists the script elements of an HTML text in document order.
 * @param {string} html Page text.
 * @returns {{attributes: string, body: string}[]} Raw attribute text and body.
 */
function scriptElements(html) {
	return [...html.matchAll(SCRIPT_ELEMENT)].map((match) => ({
		attributes: match[1],
		body: match[2]
	}));
}

/**
 * Lists the start tags of the named elements, outside comments.
 * @param {string} html Page text.
 * @param {string[]} names Lower-case element names.
 * @returns {{name: string, tag: string}[]} Lower-case name and raw tag text.
 */
function startTags(html, names) {
	const tag = /<([A-Za-z][A-Za-z0-9-]*)(?=[\s/>])[^>]*>/g;
	const wanted = new Set(names);
	const found = [];
	for (const match of stripHtmlComments(html).matchAll(tag)) {
		const name = match[1].toLowerCase();
		if (wanted.has(name)) found.push({ name, tag: match[0] });
	}
	return found;
}

module.exports = { stripHtmlComments, scriptElements, startTags };
