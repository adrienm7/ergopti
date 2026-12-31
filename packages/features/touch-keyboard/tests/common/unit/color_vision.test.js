// packages/features/touch-keyboard/tests/common/unit/color_vision.test.js

/**
 * ==============================================================================
 * MODULE: Shared Color Vision
 * DESCRIPTION:
 * Checks color_vision.json, which the suites of the phones replay before they
 * judge a theme with it: a wrong matrix would pass colors nobody can tell apart.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const vision = require('./color_vision.json');

const EYES = ['protanopia', 'deuteranopia', 'tritanopia', 'achromatopsia'];

test('every eye keeps white white: each line of its matrix adds up to one', () => {
	assert.deepEqual(Object.keys(vision.eyes), EYES);
	for (const [eye, matrix] of Object.entries(vision.eyes)) {
		assert.equal(matrix.length, 9, eye);
		for (let line = 0; line < 9; line += 3)
			assert.ok(Math.abs(matrix[line] + matrix[line + 1] + matrix[line + 2] - 1) < 1e-5, eye);
	}
});

test('the cases cover every eye, and some colors only some eyes tell apart', () => {
	for (const seen of vision.seen)
		for (const eye of EYES) assert.match(seen[eye], /^#[0-9a-f]{6}$/u, seen.color);
	for (const { achromatopsia } of vision.seen)
		assert.match(achromatopsia, /^#(..)\1\1$/u, 'an eye without color sees grays');
	for (const eye of EYES)
		assert.ok(
			vision.contrasts.some((pair) => pair[eye] < 3) &&
				vision.contrasts.some((pair) => pair[eye] >= 3),
			eye
		);
});
