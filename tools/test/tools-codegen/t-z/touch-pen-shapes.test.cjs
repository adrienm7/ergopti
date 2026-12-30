// tools/test/tools-codegen/t-z/touch-pen-shapes.test.cjs

/**
 * ==============================================================================
 * MODULE: Plain Shapes Of The Letters Behavior
 * DESCRIPTION:
 * pen-shapes.cjs holds one shape of each letter and digit. The Android build
 * compares two readers on them, so each shape must be whole and read right by the
 * weights of the repository (pen.json).
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { Net, featuresOf } = require('../../../codegen/touch-keyboard/pen-net.cjs');
const shapes = require('../../../codegen/touch-keyboard/pen-shapes.cjs');

const kept = require(
	repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common', 'pen.json')
);
const ALL = kept.letters + kept.digits;
const strokesOf = (character) => shapes[character].map((stroke) => stroke.split(' ').map(Number));

test('each letter without an accent and each digit has a shape, that nobody can change', () => {
	assert.equal(Object.keys(shapes).join(''), '0123456789abcdefghijklmnopqrstuvwxyz');
	assert.ok(Object.isFrozen(shapes));
});

test('each stroke is two points or more', () => {
	for (const character of Object.keys(shapes))
		for (const stroke of strokesOf(character)) {
			assert.ok(stroke.length >= 4 && stroke.length % 2 === 0, `${character}: ${stroke}`);
			assert.ok(stroke.every(Number.isInteger), `${character}: ${stroke}`);
		}
});

test('each shape is read as its letter', () => {
	const net = Net.of(kept);
	for (const character of Object.keys(shapes)) {
		const [from, to] = net.setOf(ALL.indexOf(character));
		const scores = net.scores(net.middle(featuresOf(strokesOf(character)))).subarray(from, to);
		assert.equal(ALL[from + scores.indexOf(Math.max(...scores))], character);
	}
});
