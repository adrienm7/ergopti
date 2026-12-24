// tools/mutation/modules/generator.stryker.mjs

/**
 * ==============================================================================
 * MODULE: Layout Generator Mutation Configuration
 * DESCRIPTION:
 * Runs Stryker on the JavaScript of packages/layout/generator with the
 * package's own unit tests (generator.harness.cjs):
 *
 *   npx stryker run tools/mutation/modules/generator.stryker.mjs
 *
 * FEATURES & RATIONALE:
 * 1. GENERATOR_SOURCE=klc.cjs mutates that one file and runs its own tests
 *    first, so a killed mutant costs one test file; every test of the package
 *    still counts. Without it, all the files are mutated.
 * 2. The score required is 100: a mutant nothing can observe is named on its
 *    line in the source with the reason, never left to lower the score.
 * ==============================================================================
 */

import os from 'node:os';
import paths from '../../lib/repo-paths.cjs';

const SOURCE = process.env.GENERATOR_SOURCE || '';
const common = paths.rel('generator', 'src', 'common');
const mutate = SOURCE ? [`${common}/**/${SOURCE}`] : [`${common}/**/*.cjs`, `${common}/**/*.js`];

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
export default {
	testRunner: 'command',
	commandRunner: { command: `node tools/mutation/modules/generator.harness.cjs ${SOURCE}`.trim() },
	mutate,
	// The package needs nothing of the repository: the sandbox holds it alone.
	ignorePatterns: [
		'**',
		`!${paths.rel('generator')}/**`,
		'!tools/mutation/modules/**',
		'!package.json'
	],
	reporters: ['clear-text', 'json'],
	jsonReporter: { fileName: `reports/mutation/generator${SOURCE && `-${SOURCE}`}.json` },
	clearTextReporter: { allowColor: false, logTests: false },
	tempDirName: `.stryker-tmp/generator${SOURCE && `-${SOURCE}`}`,
	concurrency: Number(process.env.MUTATION_CONCURRENCY) || Math.max(1, os.cpus().length - 1),
	timeoutMS: 20000,
	thresholds: { high: 100, low: 100, break: 100 }
};
