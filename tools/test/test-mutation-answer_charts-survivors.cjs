// tools/test/test-mutation-answer_charts-survivors.cjs

/**
 * ==============================================================================
 * MODULE: Answer Charts Edge Placements
 * DESCRIPTION:
 * Pins which names are thinned among many, when categories become rows, where a
 * written figure stands near its target and which way a slice's arc turns when
 * it spans exactly half a turn.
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
const A = context.AnswerCharts;

const words = {
	label: 'L',
	head: ['N', 'V'],
	valuesLabel: 'T',
	format: (value) => `${value}u`,
	share: (value) => `${value}`
};
/** A chart of the given values, named d1, d2… unless names are given. */
const chart = (values, more, names) => ({
	...words,
	points: values.map((value, i) => ({ name: names ? names[i] : `d${i + 1}`, value })),
	...more
});

// A name that would run over the previous one is left out, even far from the last.
assert.equal(
	JSON.stringify(
		A.thinned(
			Array.from({ length: 5 }, () => ({ name: 'ab' })),
			0,
			22.9,
			500,
			1
		)
	),
	'[["ab"],[],["ab"],[],["ab"]]'
);

// One category that does not fit its column turns the whole chart into rows.
const categories = A.columns(chart([1, 2], {}, ['ab', 'abcdefghij']), { width: 100, height: 200 });
assert.match(categories, /class="is-rows"/);

/** The heights of the written figures, left to right. */
const figures = (values, more, size) =>
	Array.from(
		A.columns(chart(values, more), { width: 600, height: 200, ...size }).matchAll(
			/<text x="[^"]*" y="([^"]*)" text-anchor="middle" class="strong">/g
		),
		(found) => found[1]
	);
const target = (values) => ({ target: { name: 'g', values } });

// Without a target, a figure of zero stands on the base line.
assert.deepEqual(figures([0, 100], { every: true }), ['165', '11']);
// A target just above its column lifts the figure above the target.
assert.deepEqual(figures([100], target([110])), ['52.1']);
// Larger letters need more room between the column and its target.
assert.deepEqual(figures([100], target([130]), { letters: 2 }), ['31.5']);

// The second slice spans exactly half a turn once its gaps are taken: the short arc.
const half = A.donut(chart([0.06640625, 0.504456338406573, 0.429137411593427]));
const second = /class="part part-2" d="([^"]*)"/.exec(half)[1];
assert.deepEqual(
	Array.from(second.matchAll(/A\d+ \d+ 0 (\d) (\d)/g), (arc) => `${arc[1]}${arc[2]}`),
	['01', '00']
);

console.log('answer charts edge placements: ok');
