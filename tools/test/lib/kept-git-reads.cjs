// tools/test/lib/kept-git-reads.cjs

/**
 * ==============================================================================
 * MODULE: Kept Git Reads
 * DESCRIPTION:
 * Answers a repeated read of the checkout by Git from its first answer. A check
 * that plans many runs over one unchanged tree asks the same greps for each
 * plan, which was minutes of its time.
 *
 * FEATURES & RATIONALE:
 * 1. Only `git grep` and `git ls-files` are kept: what they answer depends on
 *    their arguments and on the tree, and the check changes neither.
 * 2. To load before the module that reads: it takes execFileSync at its own
 *    load, which is the kept one from then on.
 * ==============================================================================
 */

'use strict';

const child = require('node:child_process');

const KEPT = new Set(['grep', 'ls-files']);
const run = child.execFileSync;
const answers = new Map();

/** The answer or the refusal of one command, as execFileSync gives them. */
function settle(command, args, options) {
	try {
		return { output: run(command, args, options) };
	} catch (error) {
		return { error };
	}
}

child.execFileSync = (command, args, options) => {
	if (command !== 'git' || !KEPT.has(args[0])) return run(command, args, options);
	const key = JSON.stringify([args, options]);
	if (!answers.has(key)) answers.set(key, settle(command, args, options));
	const { output, error } = answers.get(key);
	if (error) throw error;
	return output;
};
