// tools/mutation/modules/optimizer.stryker.mjs

/**
 * ==============================================================================
 * MODULE: Mutation Configuration of the « optimizer » Lot
 * DESCRIPTION:
 * Mutates the layout optimizer, the corpus entry and the web emulator with the
 * tests of their packages (docs/plans/mutation-campaign.md).
 *
 * USAGE:
 *   npx stryker run tools/mutation/modules/optimizer.stryker.mjs
 *   … --mutate packages/analysis/optimizer/src/web/optimizer_runner.js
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

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'command',
	commandRunner: { command: 'node tools/mutation/modules/optimizer.harness.cjs' },
	mutate: [
		'packages/analysis/optimizer/src/common/*.js',
		'packages/analysis/optimizer/src/web/*.js',
		'packages/analysis/corpus/src/common/*.js',
		'packages/features/emulator/src/web/*.js'
	],
	reporters: ['json', 'clear-text'],
	jsonReporter: { fileName: 'reports/mutation/optimizer.json' },
	clearTextReporter: { logTests: false, reportTests: false },
	thresholds: { break: 100, low: 100, high: 100 },
	// The slowest test file under load; a mutant still running then is a loop.
	timeoutMS: 30000,
	concurrency: Math.max(1, os.availableParallelism() - 1),
	tempDirName: '.stryker-tmp',
	cleanTempDir: true,
	ignorePatterns: ['node_modules', 'reports', '.stryker-tmp', '.mutation-cache', '.claude', '.git']
};

export default config;
