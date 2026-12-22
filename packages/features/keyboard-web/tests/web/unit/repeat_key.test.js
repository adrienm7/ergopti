// packages/features/keyboard-web/tests/web/unit/repeat_key.test.js

/**
 * ==============================================================================
 * MODULE: Repeat and Magic Key Tests
 * DESCRIPTION:
 * What the shared corpora do not cover: a delimiter the user enabled ends a
 * word for the repeat (linux/tests/unit/hotstrings/engine/engine/
 * test_repeat_key.lua, PAR-8), characters beyond the Basic Multilingual Plane
 * are doubled whole, the magic key replaces the consumed slot of the default
 * delimiters, and malformed arguments throw.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
	DEFAULT_MAGIC_KEY,
	MAGIC_KEY_MARKER,
	defaultDelimiterChars,
	layoutMagicKey,
	repeatKey
} from '../../../src/web/index.js';

// ==========================
// ======= 1/ Tests =========
// ==========================

const STAR = MAGIC_KEY_MARKER;
const plain = { delimiterChars: defaultDelimiterChars(STAR) };

test('a user delimiter ends a word for the repeat', () => {
	assert.equal(repeatKey(`ab1${STAR}`, STAR, plain).fires, true);
	const custom = { delimiterChars: new Set([...plain.delimiterChars, '1']) };
	assert.equal(repeatKey(`ab1${STAR}`, STAR, custom).fires, false);
	assert.equal(repeatKey(`1a${STAR}`, STAR, custom).fires, false);
});

test('a character beyond the BMP is doubled whole', () => {
	assert.deepEqual(repeatKey(`a𐐀${STAR}`, STAR, plain), {
		fires: true,
		replacement: '𐐀',
		backspaceCount: 1
	});
	assert.equal(repeatKey(`𐐀${STAR}`, STAR, plain).fires, false);
});

test('the configured magic key holds the consumed delimiter slot', () => {
	assert.ok(defaultDelimiterChars('ù').has('ù'));
	assert.equal(defaultDelimiterChars('ù').has(STAR), false);
});

test('the manifest default answers an unknown layout', () => {
	assert.equal(
		layoutMagicKey(() => null),
		DEFAULT_MAGIC_KEY
	);
});

test('refusals: malformed buffer, magic key, delimiters or boundary', () => {
	assert.throws(() => repeatKey(null, STAR, plain), TypeError);
	assert.throws(() => repeatKey('ab', '', plain), TypeError);
	assert.throws(() => repeatKey('ab', STAR, {}), TypeError);
	assert.throws(() => repeatKey('ab', STAR, { ...plain, startIsWordBoundary: 'no' }), TypeError);
	assert.throws(() => layoutMagicKey({}), TypeError);
});
