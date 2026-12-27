// packages/features/touch-keyboard/tests/common/unit/pen.test.js

/**
 * ==============================================================================
 * MODULE: Letters Drawn With A Finger
 * DESCRIPTION:
 * Holds the weights that read a drawn letter: they are complete, small, and read a
 * plain shape of each letter wherever and however large it is drawn. How many letters
 * of real writers they read is measured by train-pen.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const { createRequire } = require('node:module');
const repoPaths = createRequire(path.join(process.cwd(), 'package.json'))('#paths');

const { INPUTS, Net, featuresOf } = require(
	repoPaths.abs('tools.codegen', 'touch-keyboard', 'pen-net.cjs')
);
const MODULE = path.join(__dirname, '..', '..', '..');
const read = (...at) => JSON.parse(fs.readFileSync(path.join(MODULE, ...at), 'utf8'));
const kept = read('catalog', 'common', 'pen.json');
const shapes = require(repoPaths.abs('tools.codegen', 'touch-keyboard', 'pen-shapes.cjs'));
const net = Net.of(kept);
const ALL = kept.letters + kept.digits;
const HEAVIEST = 16 * 1024;

const strokesOf = (character) => shapes[character].map((stroke) => stroke.split(' ').map(Number));

/** What the net reads of these strokes. */
function readAs(character, strokes) {
	const [from, to] = net.setOf(ALL.indexOf(character));
	const scores = net.scores(net.middle(featuresOf(strokes))).subarray(from, to);
	return ALL[from + scores.indexOf(Math.max(...scores))];
}

test('a plain shape of each letter and digit is read', () => {
	assert.equal(Object.keys(shapes).length, 36);
	for (const character of Object.keys(shapes))
		assert.equal(readAs(character, strokesOf(character)), character);
});

test('neither the place nor the size of a letter matters', () => {
	const moved = (strokes) =>
		strokes.map((stroke) => stroke.map((v, i) => 3.5 * v + (i % 2 ? 700 : 20)));
	for (const character of Object.keys(shapes))
		assert.equal(readAs(character, moved(strokesOf(character))), character);
});

test('the weights are whole and small', () => {
	const bytes = ({ weights }) => Buffer.from(weights, 'base64').length;
	const [hidden, outputs] = [kept.first.bias.length, ALL.length];
	assert.equal(bytes(kept.first), INPUTS * hidden);
	assert.equal(bytes(kept.second), hidden * outputs);
	assert.deepEqual([kept.first.scales.length, kept.second.scales.length], [hidden, outputs]);
	assert.ok(bytes(kept.first) + bytes(kept.second) < HEAVIEST);
	assert.match(kept._comment, /CC BY 4\.0/, 'the letters learned from are credited');
});
