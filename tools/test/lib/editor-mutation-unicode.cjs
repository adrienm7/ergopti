// tools/test/lib/editor-mutation-unicode.cjs

/**
 * ==============================================================================
 * MODULE: Unicode Names Test Fixtures
 * DESCRIPTION:
 * Small tables encoded the way codegen-unicode-names.cjs encodes the real one,
 * and a fresh decoder of the package over each.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { runScript, SRC } = require('./layout-editor-package.cjs');

const DECODER = path.join(SRC, 'web', 'layout_editor', 'unicode_names.js');
const DIGITS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

/** A number as the table holds it: 5 bits per digit, low first, 32..63 continue. */
function encodeNumber(value) {
	let out = '';
	let rest = value;
	while (rest >= 32) {
		out += DIGITS[32 + (rest % 32)];
		rest = Math.floor(rest / 32);
	}
	return out + DIGITS[rest];
}

/** A table of the codegen's shape from [[point, name]] in code point order. */
function tableOf({ names = [], rules = [], aliases = [], blocks = [], padding = 0 } = {}) {
	// Unused words first, so that word numbers need more than one digit.
	const words = Array.from({ length: padding }, (_, i) => `W${i}`);
	let encoded = '';
	let previous = -1;
	for (const [point, name] of names) {
		encoded += encodeNumber(point - previous - 1);
		for (const word of name.split(' ')) {
			if (!words.includes(word)) words.push(word);
			encoded += encodeNumber(words.indexOf(word) + 1);
		}
		encoded += encodeNumber(0);
		previous = point;
	}
	return { version: '9.9.9', words: words.join(' '), names: encoded, rules, aliases, blocks };
}

/** A fresh decoder over a table (none when data is undefined). */
function load(data) {
	if (data === undefined) delete globalThis.UNICODE_NAMES_DATA;
	else globalThis.UNICODE_NAMES_DATA = data;
	runScript(DECODER);
	return globalThis.UnicodeNames;
}

const found = (answer) => answer.results.map((r) => r.point);

module.exports = { encodeNumber, tableOf, load, found };
