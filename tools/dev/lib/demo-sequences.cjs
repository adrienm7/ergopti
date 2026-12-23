// tools/dev/lib/demo-sequences.cjs

/**
 * ==============================================================================
 * MODULE: Demo Typing Sequences
 * DESCRIPTION:
 * Keeps the synthetic pairs and triples of the demo metrics (gen-demo-metrics)
 * possible: no letter starts more of them than the times it was typed.
 * ==============================================================================
 */

'use strict';

/**
 * The most sequences a letter table can hold: no letter starts more of them
 * than the times it was typed. The tables list the frequent sequences only, so
 * sharing out the whole typing between them made « de » more frequent than « d ».
 * @param {Object<string, number>} weights - Sequence weights.
 * @param {Object<string, {c: number}>} letters - The characters tab.
 * @param {number} wanted - The count to share out when the letters allow it.
 * @returns {number} The count to share out.
 */
function sequenceTotal(weights, letters, wanted) {
	const sum = Object.values(weights).reduce((total, weight) => total + weight, 0);
	const starts = {};
	for (const [token, weight] of Object.entries(weights))
		starts[token[0]] = (starts[token[0]] || 0) + weight;
	return Object.entries(starts).reduce(
		(total, [letter, weight]) => Math.min(total, Math.floor((letters[letter].c * sum) / weight)),
		wanted
	);
}

module.exports = { sequenceTotal };
