// tools/test/tools-codegen/m-s/pen-weights.test.cjs

/**
 * ==============================================================================
 * MODULE: Weights Of The Drawn Letters
 * DESCRIPTION:
 * Packs the weights that read a letter drawn with a finger, a byte each, and
 * reads them back.
 *
 * ROOT CAUSE ENCODED:
 * The phone reads the packed weights, the training judges the plain ones. A scale
 * of the wrong column still reads some letters, so only the numbers tell.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');

const repoPaths = require('#paths');
const { seeded } = require(repoPaths.abs('tools.lib', 'seeded-random.cjs'));
const { INPUTS, Net, featuresOf, packed } = require(
	repoPaths.abs('tools.codegen', 'touch-keyboard', 'pen-net.cjs')
);

test('the weights the phone has are packed again as they are kept', () => {
	const file = repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/pen.json');
	const kept = JSON.parse(fs.readFileSync(file, 'utf8'));
	assert.deepEqual(packed(Net.of(kept)), { first: kept.first, second: kept.second });
});

test('a net drawn at random keeps its weights to half a step of its columns', () => {
	const [letters, digits, hidden] = [3, 2, 4];
	const random = seeded(5);
	const net = Net.random(letters, digits, hidden, () => 2 * random() - 1);
	const [first, firstBias, second, secondBias] = net.weights;
	assert.deepEqual(
		[first, firstBias, second, secondBias].map(({ length }) => length),
		[INPUTS * hidden, hidden, hidden * (letters + digits), letters + digits]
	);
	assert.ok([...firstBias, ...secondBias].every((bias) => bias === 0));
	// The more cells come in, the smaller each weight begins.
	const largest = (weights) => Math.max(...weights.map(Math.abs));
	assert.ok(largest(first) <= 1 / Math.sqrt(INPUTS) + 1e-7);
	assert.ok(largest(second) > 1 / Math.sqrt(INPUTS) && largest(second) <= 1 / Math.sqrt(hidden));

	const back = Net.of({ letters: 'abc', digits: '01', ...packed(net) });
	assert.deepEqual([back.letters, back.outputs, back.hidden], [letters, letters + digits, hidden]);
	for (const [weights, read, columns] of [
		[first, back.weights[0], hidden],
		[second, back.weights[2], letters + digits]
	]) {
		const column = (i) => weights.filter((_, at) => at % columns === i % columns);
		weights.forEach((weight, i) => {
			const half = largest(column(i)) / 127 / 2;
			assert.ok(Math.abs(read[i] - weight) <= half * 1.001, `weight ${i}`);
		});
	}
});

test('the features of a letter do not depend on its place or its size', () => {
	const stroke = [0, 0, 10, 0, 10, 20];
	const moved = stroke.map((v, i) => 3 * v + (i % 2 ? 40 : -15));
	const [one, other] = [featuresOf([stroke]), featuresOf([moved])];
	one.forEach((value, i) => assert.ok(Math.abs(value - other[i]) < 1e-5, `number ${i}`));
	// A finger that stays where it was adds nothing.
	assert.deepEqual(featuresOf([[0, 0, 0, 0, 10, 0, 10, 20]]), one);
});
