// packages/layout/generator/tests/common/unit/lib/klc-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: KLC Test Fixtures
 * DESCRIPTION:
 * Builds the smallest KLC text the reader accepts, so a test states only the
 * lines it is about, and encodes a text the ways a KLC file is found on disk.
 * ==============================================================================
 */

'use strict';

/**
 * A KLC as an array of lines, so a test can name the line a refusal is on.
 * @param {{columns?: string[], layout?: string[], extra?: string[]}} [parts]
 * @returns {string[]}
 */
function klcLines({ columns = ['0', '1'], layout = [], extra = [] } = {}) {
	return [
		'KBD\ttest\t"Test layout"',
		'LOCALENAME\t"fr-FR"',
		'LOCALEID\t"0000040c"',
		'SHIFTSTATE',
		...columns,
		'LAYOUT',
		...layout,
		...extra,
		'ENDKBD'
	];
}

const text = (lines) => `${lines.join('\n')}\n`;

/** The text as UTF-16LE bytes behind its byte order mark, as MSKLC saves it. */
function utf16(value) {
	return new Uint8Array(Buffer.concat([Buffer.from([0xff, 0xfe]), Buffer.from(value, 'utf16le')]));
}

const utf8 = (value) => new Uint8Array(Buffer.from(value, 'utf8'));

module.exports = { klcLines, text, utf16, utf8 };
