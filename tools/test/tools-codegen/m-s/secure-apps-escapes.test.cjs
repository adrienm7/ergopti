// tools/test/tools-codegen/m-s/secure-apps-escapes.test.cjs

/**
 * ==============================================================================
 * MODULE: Secure Apps Codegen, Lua Escapes
 * DESCRIPTION:
 * JSON spells control characters and lone surrogates as \uXXXX, which Lua does
 * not read: each becomes a decimal escape, or the character itself.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

const { literal } = load('app/codegen-secure-apps.cjs', { expose: ['literal'] }).internals;

test('a control character becomes its decimal escape', () => {
	assert.equal(literal('a\u001bb'), '"a\\027b"');
	assert.equal(literal('\u001f'), '"\\031"');
});

test('a code unit above a byte is written as itself, not as a decimal escape', () => {
	assert.equal(literal('\ud800'), '"\ud800"');
});
