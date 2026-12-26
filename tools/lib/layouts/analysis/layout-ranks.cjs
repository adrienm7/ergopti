// tools/lib/layouts/analysis/layout-ranks.cjs

/**
 * ==============================================================================
 * MODULE: Layout Ranks
 * DESCRIPTION:
 * Sets many layouts side by side on several measures: which one is first on
 * each, and how many no other layout beats on all of them at once.
 *
 * FEATURES & RATIONALE:
 * 1. A layout is beaten when another does at least as well on every measure and
 *    better on one. Any of the others can be the right choice: that count is
 *    what « there is no best layout » means.
 * 2. No weights: how much each measure matters is left to the reader.
 * ==============================================================================
 */

'use strict';

/** How much better the first of two layouts is on a measure, below zero when worse. */
function gain(first, second, { id, better }) {
	if (better === 'higher') return first[id] - second[id];
	if (better === 'lower') return second[id] - first[id];
	throw new Error(`layout ranks: neither more nor less of ${id} is better`);
}

/** Whether a layout does as well as another everywhere and better somewhere. */
function beats(first, second, measures) {
	const gains = measures.map((measure) => gain(first, second, measure));
	return gains.every((value) => value >= 0) && gains.some((value) => value > 0);
}

/**
 * Ranks layouts on several measures.
 * @param {{name: string, metrics: Record<string, number>}[]} layouts The layouts.
 * @param {{id: string, better: string}[]} measures What counts, and whether « higher » or
 *   « lower » is better.
 * @returns {{count: number, unbeaten: number, first: Record<string, {name: string,
 *   value: number}>}} How many layouts, how many no other beats, the first on each measure.
 */
function ranks(layouts, measures) {
	if (layouts.length === 0) throw new Error('layout ranks: no layout to rank');
	const unbeaten = layouts.filter(
		({ metrics }) => !layouts.some((other) => beats(other.metrics, metrics, measures))
	);
	const first = {};
	for (const measure of measures) {
		const best = layouts.reduce((leader, layout) =>
			gain(layout.metrics, leader.metrics, measure) > 0 ? layout : leader
		);
		first[measure.id] = { name: best.name, value: best.metrics[measure.id] };
	}
	return { count: layouts.length, unbeaten: unbeaten.length, first };
}

module.exports = Object.freeze({ ranks });
