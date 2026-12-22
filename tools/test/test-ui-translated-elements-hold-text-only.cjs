// tools/test/test-ui-translated-elements-hold-text-only.cjs

/**
 * ==============================================================================
 * MODULE: Translated Elements Hold Text Only
 * DESCRIPTION:
 * In every shared page that loads i18n.js, an element carrying data-i18n must
 * hold no other element.
 *
 * ROOT CAUSE ENCODED:
 * i18n.js writes the translation as the element's whole text. Eleven cards of
 * the typing dashboard were <h2 data-i18n><button>, so applying the
 * translations removed their information button without any error.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { shared } = require('../lib/paths.cjs');
const { stripHtmlComments } = require('./lib/html-scan.cjs');

const VOID = new Set('area base br col embed hr img input link meta source track wbr'.split(' '));
const RAW = /<(script|style)\b[\s\S]*?<\/\1>/gi;
const TAG = /<(\/?)([A-Za-z][A-Za-z0-9-]*)((?:"[^"]*"|'[^']*'|[^"'>])*)>/g;
const KEY = /\sdata-i18n="([^"]+)"/;

/**
 * The translated elements of a page that hold another element.
 * @param {string} html A page.
 * @returns {string[]} « key holds <tag> » lines.
 */
function translatedParents(html) {
	const found = [];
	const open = [];
	for (const [, closing, name, attributes] of stripHtmlComments(html)
		.replace(RAW, '')
		.matchAll(TAG)) {
		const tag = name.toLowerCase();
		if (closing) {
			const start = open.map((entry) => entry.tag).lastIndexOf(tag);
			if (start >= 0) open.length = start;
			continue;
		}
		for (const { key } of open) if (key) found.push(`${key} holds <${tag}>`);
		if (!VOID.has(tag) && !attributes.endsWith('/'))
			open.push({ tag, key: KEY.exec(attributes)?.[1] });
	}
	return found;
}

/** Every page below a folder. */
function pagesOf(folder) {
	return fs
		.readdirSync(folder, { recursive: true })
		.map(String)
		.filter((file) => file.endsWith('.html'))
		.map((file) => path.join(folder, file));
}

assert.deepEqual(translatedParents('<h2 data-i18n="a"><button></button></h2>'), [
	'a holds <button>'
]);
assert.deepEqual(
	translatedParents('<h2><b data-i18n="a"></b><!-- <h2 data-i18n="b"><i> --><i></i></h2>'),
	[]
);

const pages = pagesOf(shared('ui')).filter((file) =>
	/<script[^>]*src="[^"]*\bi18n\.js"/.test(fs.readFileSync(file, 'utf8'))
);
assert.ok(pages.length > 10, `only ${pages.length} translated page(s) found`);
const defects = pages.flatMap((file) =>
	translatedParents(fs.readFileSync(file, 'utf8')).map(
		(line) => `${path.relative(shared('ui'), file)}: ${line}`
	)
);
assert.deepEqual(defects, [], 'give the words their own element beside the child');
console.log(`[OK] translated elements hold text only, on ${pages.length} pages.`);
