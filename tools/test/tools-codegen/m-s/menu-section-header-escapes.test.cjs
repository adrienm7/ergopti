// tools/test/tools-codegen/m-s/menu-section-header-escapes.test.cjs

/**
 * ==============================================================================
 * MODULE: Menu Section Header Lua Escapes
 * DESCRIPTION:
 * A frame becomes a Lua string literal. LuaJIT reads no \uXXXX escape, so each
 * one the JSON serializer writes becomes a decimal byte escape or the character.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

const { literal } = load('menu/codegen-menu-section-header.cjs', { expose: ['literal'] }).internals;

test('a control character is written as a three-digit decimal escape', () => {
	assert.equal(literal('a\u0001b\u001fc'), '"a\\001b\\031c"');
});

test('a code point above one byte is written as itself', () => {
	assert.equal(literal('\ud800'), '"\ud800"');
});
