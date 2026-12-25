// tools/mutation/modules/generator.stryker.cjs

/**
 * ==============================================================================
 * MODULE: Layout Generator Mutation Configuration
 * DESCRIPTION:
 * Runs Stryker on the JavaScript of @ergopti/generator with the package's own
 * unit tests (generator.harness.cjs): npx stryker run <this file>.
 *
 * FEATURES & RATIONALE:
 * 1. GENERATOR_SOURCE=klc.cjs mutates that one file and runs its own tests
 *    first, so a killed mutant costs one test file; every test of the package
 *    still counts. Without it, all the files are mutated.
 * 2. The score required is 100: a mutant nothing can observe is named on its
 *    line in the source with the reason, never left to lower the score.
 * ==============================================================================
 */

'use strict';

const os = require('node:os');
const paths = require('../../lib/repo-paths.cjs');

const SOURCE = process.env.GENERATOR_SOURCE || '';
const modules = paths.rel('tools', 'mutation', 'modules');
const common = paths.rel('generator', 'src', 'common');
const mutate = SOURCE ? [`${common}/**/${SOURCE}`] : [`${common}/**/*.cjs`, `${common}/**/*.js`];

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'command',
	commandRunner: { command: `node ${modules}/generator.harness.cjs ${SOURCE}`.trim() },
	mutate,
	// The sandbox holds the package, this harness and what resolves its paths.
	ignorePatterns: [
		'**',
		`!${paths.rel('generator')}/**`,
		`!${modules}/**`,
		`!${paths.rel('tools.lib')}/repo-paths.cjs`,
		'!manifest/paths.json',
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

module.exports = config;
