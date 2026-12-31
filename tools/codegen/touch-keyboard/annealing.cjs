// tools/codegen/touch-keyboard/annealing.cjs

/**
 * ==============================================================================
 * MODULE: Simulated Annealing
 * DESCRIPTION:
 * What the searches of the boards and of the loops share: a list in a random order,
 * and a descent that takes fewer and fewer changes for the worse.
 * ==============================================================================
 */

'use strict';

/**
 * Puts a list in a random order, in place.
 * @param {unknown[]|Int32Array} list The list.
 * @param {() => number} random Numbers from 0 to 1.
 */
function shuffle(list, random) {
	for (let i = list.length - 1; i > 0; i--) {
		const j = Math.floor(random() * (i + 1));
		[list[i], list[j]] = [list[j], list[i]];
	}
}

/**
 * Tries one change after another while the temperature falls.
 * @param {{steps: number, hot: number, cold: number}} schedule How many changes, and the first and last temperatures.
 * @param {() => number} random Numbers from 0 to 1.
 * @param {(takes: (change: number) => boolean) => void} attempt Tries one change; `takes` says whether to keep what
 *   adds this much to the cost, always when it adds nothing.
 */
function anneal({ steps, hot, cold }, random, attempt) {
	for (let step = 0; step < steps; step++) {
		const heat = hot * (cold / hot) ** (step / steps);
		attempt((change) => change <= 0 || random() < Math.exp(-change / heat));
	}
}

module.exports = { anneal, shuffle };
