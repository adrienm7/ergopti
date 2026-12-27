// tools/test/test-mutation-import-readers-rtf.cjs

/**
 * ==============================================================================
 * MODULE: Import RTF Reader Test
 * DESCRIPTION:
 * Calls the RTF flattener of the import library with bodies written the way
 * the macOS and Windows writers write them, and reads the text it answers.
 *
 * ROOT CAUSE ENCODED:
 * macOS writes a line break as a backslash at the end of the line, and \uc0
 * says no fallback character follows \uN: reading neither glued the lines of a
 * snippet and ate the character after a euro sign.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadReaders } = require('./support/mutation-import-readers.cjs');

const { Import } = loadReaders();
const read = (rtf, expected, message) => assert.equal(Import.rtfToText(rtf), expected, message);

// ====================================
// ======= 1/ Text and breaks =========
// ====================================

read('', '');
read('abc', 'abc', 'the last character is read, and nothing after it');
read('{\\rtf1 Hello}', 'Hello');
read('{\\rtf1\nHel\r\nlo}', 'Hello', 'a raw line break of the file is not text');
read('{\\rtf1 one\\par two\\line three\\tab four}', 'one\ntwo\nthree\tfour');
read('{\\rtf1 one\\\ntwo\\\r\nthree}', 'one\ntwo\nthree', 'the break macOS writes');
read('{\\rtf1 end\\par\\par\n}', 'end', 'trailing breaks are not typed');
read('{\\rtf1 a\\par\\par b}', 'a\n\nb');
read('{\\rtf1 \\f0\\fs24\\cf0 x\\fi-360 y}', 'xy', 'formatting words write nothing');
read('{\\rtf1 a\\b  b}', 'a b', 'one space ends a control word, the next one is text');
read('{\\rtf1 1\\{2\\}3\\\\4}', '1{2}3\\4');
read('a\\', 'a', 'a lone backslash at the end writes nothing');

// ====================================
// ======= 2/ Characters ==============
// ====================================

read("{\\rtf1 caf\\'e9 \\'80 \\'C9t\\'e9}", 'café € Été');
read('{\\rtf1 a\\~b\\-c\\_d}', 'a\u00a0bc\u2011d', 'non-breaking and optional marks');
read('{\\rtf1 \\lquote a\\rquote \\ldblquote b\\rdblquote \\emdash\\endash\\bullet}', '‘a’“b”—–•');
read('{\\rtf1 \\u233?t\\u233e}', 'été', 'the fallback character after \\u is not typed');
read('{\\rtf1 \\u-10179?\\u-8704?}', '😀', 'a negative code is a high surrogate');
read("{\\rtf1 \\u233\\'e9!}", 'é!', 'a fallback written as a byte is not typed either');
read('{\\rtf1 \\uc0\\u8364 5}', '€5', 'uc0: what follows is text');
read('{\\rtf1 {\\uc0\\u8364 5}\\u233?}', '€5é', 'a group gives its uc back when it ends');
read('{\\rtf1 \\uc2\\u233??x}', 'éx');
read('{\\rtf1 \\u233\n?x}', 'éx', 'a line break of the file is no fallback');
read('{\\rtf1 \\u233{y}}', 'éy', 'a group is never taken as the fallback');
read('{\\rtf1 \\u233\\par z}', 'é\nz', 'a control word is never taken as the fallback');
read('\\u233', 'é');
read('{\\rtf1 \\u233\r?x}', 'éx', 'nor a lone carriage return');
read('{\\rtf1 \\uc0 {{\\u8364 5}}}', '€5', 'every group inside inherits the uc of its parent');
read('}\\u233?', 'é', 'a brace too many leaves the body with its own fallback length');

// ====================================
// ======= 3/ Silent groups ===========
// ====================================

for (const group of ['fonttbl', 'colortbl', 'stylesheet', 'info', 'expandedcolortbl', 'pict'])
	read(`{\\rtf1 a{\\${group} Hidden;}b}`, 'ab', group);
read('{\\rtf1 a{\\*\\generator Word;}b}', 'ab', 'a destination the reader does not know');
read('{\\rtf1 a{\\fonttbl{\\f0 Helvetica;}\\par\\u233?}b}', 'ab', 'the groups inside are silent');
read('{\\rtf1{\\fonttbl\\f0\\fswiss Helvetica;}{\\colortbl;\\red255;}\nText\\par}', 'Text');

// What TextEdit writes for two lines with an accent and a euro sign.
read(
	[
		'{\\rtf1\\ansi\\ansicpg1252\\cocoartf2709',
		'\\cocoatextscaling0\\cocoaplatform0{\\fonttbl\\f0\\fswiss\\fcharset0 Helvetica;}',
		'{\\colortbl;\\red255\\green255\\blue255;}',
		'{\\*\\expandedcolortbl;;}',
		'\\pard\\tx560\\pardirnatural\\partightenfactor0',
		'',
		'\\f0\\fs24 \\cf0 Cordialement,\\',
		"Ren\\'e9 \\uc0\\u8364 }"
	].join('\n'),
	'Cordialement,\nRené €'
);

console.log('ok - import RTF reader');
