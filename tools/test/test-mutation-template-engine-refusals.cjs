// tools/test/test-mutation-template-engine-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine, Refusals the Other Engines Give
 * DESCRIPTION:
 * The editor must refuse what the Lua and AutoHotkey engines refuse, or it
 * saves a hotstring that then does not expand. Names every JavaScript object
 * inherits (`constructor`, `toString`) are no calculator function, time unit or
 * modifier, and only the six ASCII blanks separate or end a calculation and an
 * address.
 * ==============================================================================
 */

'use strict';

const {
	parses,
	nodeOf,
	refusesParse,
	refusesRender,
	types
} = require('./lib/mutation-template-engine-harness.cjs');
const assert = require('node:assert');

const INHERITED = ['constructor', 'toString', 'valueOf', 'hasOwnProperty'];
// Blanks of Unicode that Lua's `%s` and the AutoHotkey engine do not hold.
const WIDE_BLANKS = ['\u00a0', '\u202f', '\u2003', '\ufeff'];
const ASCII_BLANKS = [' ', '\t', '\r', '\n', '\f', '\v'];

function inheritedNames() {
	for (const name of INHERITED) {
		refusesParse(`{calc:${name}(5)}`, 'bad_expression', 1, 'calc');
		refusesParse(`{wait:5${name}}`, 'bad_duration', 1);
		refusesParse(`{key:${name}+a}`, 'bad_key', 1, name);
		refusesParse(`{key:${name}}`, 'bad_key', 1, name);
	}
	refusesParse('{key:__proto__+a}', 'bad_key', 1, '__proto__');
}

function blanks() {
	for (const blank of ASCII_BLANKS) {
		types(`{calc:1${blank}+${blank}1}`, '2');
		refusesParse(`{open:http://a${blank}b}`, 'bad_argument', 1);
		refusesRender('{user|open}', 'bad_url', 'user', {
			values: { 'user:': `http://a${blank}b` }
		});
	}
	for (const blank of WIDE_BLANKS) {
		refusesParse(`{calc:1${blank}000+1}`, 'bad_expression', 1, 'calc');
		assert.strictEqual(nodeOf(`{open:http://a${blank}b}`).url, `http://a${blank}b`);
		parses(`{open:https://a/${blank}}`);
	}
}

inheritedNames();
blanks();
console.log('template engine refusals shared with the other engines: ok');
