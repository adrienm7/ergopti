// tools/test/lib/editor-mutation-composer-build.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Build Test Fixtures
 * DESCRIPTION:
 * The hand-written sources, key tables and declarations the composer build
 * mutation tests compose layouts from.
 *
 * FEATURES & RATIONALE:
 * 1. One definition of each fixture for every file of the build tests.
 * ==============================================================================
 */

'use strict';

const { Composer } = require('./editor-mutation-composer.cjs');

const clone = (value) => JSON.parse(JSON.stringify(value));
const text = (value) => ({ text: value });
const dead = (action) => ({ dead: { action } });

const DIGITS = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'];
const DIGIT_CODES = DIGITS.map((digit) => `Digit${digit}`);
const EDGE_CODES = ['Backquote', 'Minus', 'Equal'];
const SYMBOLS = ['&', '~', '"', "'", '(', '-', '#', '_', '^', '@'];
const deadCell = (source, action) => ({ dead: { source, action } });

/** A source with only the machinery its cells need. */
function source(cells, machinery = {}) {
	return {
		id: 'x',
		name: 'X',
		cells,
		actions: {},
		terminators: {},
		compositions: {},
		ambiguous: new Set(),
		...machinery
	};
}
const cellsOf = (base, shift, altgr, shiftAltgr, command) => ({
	base,
	shift,
	altgr,
	shift_altgr: shiftAltgr,
	command
});
const tableOf = (codes) => ({ keys: codes.map((code, mac) => ({ code, mac })) });
const declare = (changes = {}) => ({
	schema_version: 1,
	name: 'Test',
	keycode_convention: 'iso',
	layers: { base: { source: 'one' } },
	...changes
});
const out = (output) => ({ output });

module.exports = {
	Composer,
	clone,
	text,
	dead,
	DIGITS,
	DIGIT_CODES,
	EDGE_CODES,
	SYMBOLS,
	deadCell,
	source,
	cellsOf,
	tableOf,
	declare,
	out
};
