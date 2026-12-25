// tools/mutation/modules/optimizer.stryker.mjs

/**
 * ==============================================================================
 * MODULE: Mutation Configuration of the « optimizer » Lot
 * DESCRIPTION:
 * Mutates the layout optimizer, the corpus entry and the web emulator with the
 * tests of their packages.
 *
 * USAGE:
 *   npx stryker run <this file> [--mutate <one source>]
 *   node <optimizer.harness.cjs> --verdict
 *
 * FEATURES & RATIONALE:
 * 1. Package sources only: their mounts under the shared UI tree receive the
 *    same mutant (optimizer.preload.cjs).
 * 2. Each mutant runs the test files that reach it, no other, and stops at the
 *    first that fails (optimizer.harness.cjs): all of them for each mutant
 *    would cost about a minute a time.
 * ==============================================================================
 */

import os from 'node:os';

import repoPaths from '../../lib/repo-paths.cjs';

const { rel } = repoPaths;

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'command',
	commandRunner: {
		command: `node ${rel('tools', 'mutation', 'modules', 'optimizer.harness.cjs')}`
	},
	mutate: [
		rel('optimizer', 'src', 'common', '*.js'),
		rel('optimizer', 'src', 'web', '*.js'),
		rel('corpus', 'src', 'common', '*.js'),
		rel('packages', 'features', 'emulator', 'src', 'web', '*.js')
	],
	reporters: ['json', 'clear-text'],
	jsonReporter: { fileName: 'reports/mutation/optimizer.json' },
	clearTextReporter: { logTests: false, reportTests: false },
	// The verdict is the harness's, which knows the equivalent mutants one by one.
	thresholds: { break: null, low: 100, high: 100 },
	// The harness limits each test file. All the files a mutant reaches may take
	// long together, and Stryker would count that as a kill.
	timeoutMS: 3600000,
	concurrency: os.availableParallelism(),
	tempDirName: '.stryker-tmp',
	cleanTempDir: true,
	ignorePatterns: ['node_modules', 'reports', '.stryker-tmp', '.mutation-cache', '.claude', '.git']
};

export default config;
