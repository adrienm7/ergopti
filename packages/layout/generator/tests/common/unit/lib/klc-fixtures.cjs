// packages/layout/generator/tests/common/unit/lib/klc-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: KLC Test Fixtures
 * DESCRIPTION:
 * Builds the smallest KLC text the reader accepts, so a test states only the
 * lines it is about, encodes a text the ways a KLC file is found on disk, and
 * checks a refusal by its reason and its line.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { fromKlc, KlcError } = require('../../../../src/common/kbd-dll/klc.cjs');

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

const read = (parts) => fromKlc(text(klcLines(parts)));
const keysOf = (layout, columns) => read({ layout, columns }).keys;

/** The line is the one-based position of the last occurrence of `offending`. */
function refused(lines, offending, reason) {
	const line = lines.lastIndexOf(offending) + 1;
	assert.ok(line > 0, `the fixture does not hold ${offending}`);
	assert.throws(
		() => fromKlc(text(lines)),
		(error) => {
			assert.ok(error instanceof KlcError, `${error}`);
			assert.equal(error.name, 'KlcError');
			assert.equal(error.code, 'klc_invalid');
			assert.equal(error.reason, reason);
			assert.equal(error.line, line);
			assert.equal(error.message, `klc ${reason} (line ${line})`);
			return true;
		}
	);
}

const refusedRow = (row, reason, columns) =>
	refused(klcLines({ layout: [row], columns }), row, reason);

const modelRefuses = (lines, code, path, options) =>
	assert.throws(() => fromKlc(text(lines), options), { name: 'ModelError', code, path });

module.exports = { klcLines, keysOf, modelRefuses, read, refused, refusedRow, text, utf16, utf8 };
