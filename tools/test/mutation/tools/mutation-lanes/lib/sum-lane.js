// tools/test/mutation/tools/mutation-lanes/lib/sum-lane.js

/**
 * ==============================================================================
 * MODULE: Node Lane Over a Sum
 * DESCRIPTION:
 * The smallest subject a Node lane can judge: a script that adds two numbers,
 * the checks a test writes for it, and the mutant that subtracts them.
 * ==============================================================================
 */

import { openNodeLane } from '../../../../../mutation/node-lane.cjs';
import { listNodeMutants } from '../../../../../mutation/node-mutants.cjs';

export const SCRIPT = 'sample/sum.cjs';
export const SOURCE = `'use strict';
module.exports = (a, b) => a + b;
`;

/**
 * Opens a lane over one repository, with each check file as a check.
 * @param {{source: string, root: string, files: string[], checks: object, entries: Map}} made
 * @param {object} [options] Options of openNodeLane to replace.
 */
export function openSumLane({ source, root, files, checks, entries }, options = {}) {
	return openNodeLane({
		source,
		files,
		roots: [root],
		checks: Object.keys(checks).map((name) => ({ name, args: [name], script: name, seconds: 0 })),
		tests: () => true,
		mutated: [SCRIPT],
		coverage: { get: (key) => entries.get(key), set: (key, value) => entries.set(key, value) },
		each: async (items, job) => {
			for (const item of items) await job(item, 0);
		},
		...options
	});
}

/** The mutant `+ -> -` of the script. */
export function subtraction() {
	const found = listNodeMutants(SOURCE).find(({ replacement }) => replacement === '-');
	return { ...found, file: SCRIPT, source: SOURCE, paths: [SCRIPT] };
}
