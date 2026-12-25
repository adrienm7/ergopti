// tools/mutation/modules/analyzer-formats.harness.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Mutation Harness
 * DESCRIPTION:
 * What Stryker runs for each mutant of the lot analyzer-formats: the tests that
 * may kill a mutant of the file named by MUTATION_TARGET.
 *
 * FEATURES & RATIONALE:
 * 1. Existing page tests load the scripts in vm contexts without `process`, so
 *    the instrumented code would never see its mutant there; every context gets
 *    the active mutant handed to it.
 * 2. The lot's own tests run first: they are quick and most mutants die there.
 *    Existing tests run after them, each in a child process.
 * 3. Any failure, a throw or a rejection included, exits non-zero.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const vm = require('node:vm');
const { spawnSync } = require('node:child_process');

const { rel, REPO_ROOT: ROOT } = require('../../lib/repo-paths.cjs');
const mutant = process.env.__STRYKER_ACTIVE_MUTANT__;

/** Gives a vm context the active mutant, which instrumented code reads there. */
function arm(context) {
	if (mutant && context && typeof context === 'object' && !('__stryker__' in context))
		context.__stryker__ = { activeMutant: mutant };
	return context;
}

const createContext = vm.createContext;
vm.createContext = (context = {}, ...rest) => createContext(arm(context), ...rest);
const runInNewContext = vm.runInNewContext;
vm.runInNewContext = (code, context = {}, ...rest) => runInNewContext(code, arm(context), ...rest);

const TARGETS = require('./analyzer-formats.targets.cjs');
const target = TARGETS[process.env.MUTATION_TARGET];

/** Runs the lot's tests of the target, then the existing tests named for it. */
async function main() {
	if (!target) throw new Error(`unknown MUTATION_TARGET ${process.env.MUTATION_TARGET}`);
	const behaviour = require('../../test/test-analyzer-formats-behaviour.cjs');
	await behaviour.run(behaviour.testFiles(target.tests));
	for (const script of target.existing) {
		const child = spawnSync(
			process.execPath,
			['-r', __filename, path.join(ROOT, rel('tools.test'), script)],
			{ cwd: ROOT, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }
		);
		// The end of its output says why, so a kill can be told from a broken host.
		if (child.status !== 0)
			throw new Error(`${script} failed: ${`${child.stdout}${child.stderr}`.slice(-600)}`);
	}
}

if (require.main === module) {
	// A promise a mutant leaves unsettled drains the event loop: that is not a pass.
	process.exitCode = 1;
	main().then(
		() => process.exit(0),
		(error) => {
			console.error(error);
			process.exit(1);
		}
	);
}
