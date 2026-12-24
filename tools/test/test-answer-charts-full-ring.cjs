// tools/test/test-answer-charts-full-ring.cjs

/**
 * ==============================================================================
 * MODULE: Answer Charts Full Ring
 * DESCRIPTION:
 * A donut of one part is a visible ring. SVG draws nothing for an arc whose two
 * ends are the same point, which is what one arc around the whole ring gives
 * once its coordinates are rounded (donut-full-ring).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const context = vm.createContext(withMutant({}));
for (const file of ['dom_utils.js', 'answer_drawing.js', 'answer_charts.js'])
	vm.runInContext(fs.readFileSync(path.join(repoPaths.abs('lab.ui'), file), 'utf8'), context);

/** The first part's arcs: radius, sweep, both ends. */
function arcsOf(values) {
	const markup = context.AnswerCharts.donut({
		label: 'L',
		head: ['N', 'V'],
		valuesLabel: 'T',
		format: String,
		share: String,
		points: values.map((value, i) => ({ name: `d${i}`, value }))
	});
	const outline = /class="part part-1" d="([^"]+)"/.exec(markup)[1];
	const arcs = [];
	let at = null;
	for (const [, command, rest] of outline.matchAll(/([MLAZ])([^MLAZ]*)/g)) {
		const numbers = rest.split(' ').map(Number);
		if (command === 'Z') continue;
		const to = numbers.slice(-2);
		if (command === 'A') arcs.push({ radius: numbers[0], sweep: numbers[4], from: at, to });
		at = to;
	}
	return arcs;
}

for (const values of [[5], [5, 0]]) {
	const arcs = arcsOf(values);
	for (const { from, to } of arcs)
		assert.notDeepEqual(from, to, 'an arc whose ends meet draws nothing');
	// Each circle is two halves, end to end, across the centre of the 240-unit drawing.
	for (const [radius, sweep] of [
		[76, 1],
		[47, 0]
	]) {
		const top = [120, 120 - radius];
		const bottom = [120, 120 + radius];
		assert.deepEqual(
			arcs.filter((arc) => arc.radius === radius),
			[
				{ radius, sweep, from: top, to: bottom },
				{ radius, sweep, from: bottom, to: top }
			],
			`the circle of ${radius} is whole`
		);
	}
}
assert.equal(arcsOf([5, 5]).length, 2, 'a part of several keeps one arc on each side');

console.log('[OK] a donut of one part is a full ring');
