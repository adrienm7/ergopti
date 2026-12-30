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
 *    their arguments, on the patterns of a `-f` file and on the tree, which the
 *    check does not change.
 * 2. To load before the module that reads: it takes execFileSync at its own
 *    load, which is the kept one from then on.
 * ==============================================================================
 */

'use strict';

const child = require('node:child_process');
const fs = require('node:fs');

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

/** What a command asks: a pattern file counts by its patterns, which change under one name. */
const question = (args) =>
	args.map((arg, at) => (args[at - 1] === '-f' ? fs.readFileSync(arg, 'utf8') : arg));

child.execFileSync = (command, args, options) => {
	if (command !== 'git' || !KEPT.has(args[0])) return run(command, args, options);
	const key = JSON.stringify([question(args), options]);
	if (!answers.has(key)) answers.set(key, settle(command, args, options));
	const { output, error } = answers.get(key);
	if (error) throw error;
	return output;
};
