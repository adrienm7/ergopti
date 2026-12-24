// tools/mutation/modules/editor.stryker.mjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Mutation Configuration
 * DESCRIPTION:
 * Stryker configuration of the lot « editor » (mutation campaign): the sources
 * of the layout editor package, run against their behavioural tests.
 *
 * USAGE: npx stryker run tools/mutation/modules/editor.stryker.mjs [--mutate <file>]
 *
 * FEATURES & RATIONALE:
 * 1. Package sources only: the app mounts are byte copies and `_generated/`
 *    belongs to its generators.
 * 2. No coverage analysis: the command runner cannot attribute a mutant to a
 *    test, so every mutant runs the whole harness.
 * ==============================================================================
 */

import os from 'node:os';

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'command',
	commandRunner: { command: 'node tools/mutation/modules/editor.harness.cjs' },
	mutate: ['packages/layout/editor/src/**/*.js'],
	coverageAnalysis: 'off',
	reporters: ['clear-text', 'progress', 'json'],
	jsonReporter: { fileName: 'reports/mutation/editor.json' },
	thresholds: { break: 100, low: 100, high: 100 },
	timeoutMS: 30000,
	concurrency: Math.max(1, os.availableParallelism() - 1),
	tempDirName: '.stryker-tmp',
	cleanTempDir: true,
	symlinkNodeModules: true,
	ignorePatterns: ['reports', '.stryker-tmp', '.claude']
};

export default config;
