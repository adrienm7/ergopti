// tools/mutation/modules/svelte-site.stryker.mjs

/**
 * ==============================================================================
 * MODULE: Stryker Configuration of the Site
 * DESCRIPTION:
 * Measures the site's modules and components (apps/site/src/web) with the
 * tests tools/test/test-mutation-site-*, through the harness of
 * svelte-site/index.mjs.
 *
 * USAGE, from the repository root:
 *   npx stryker run tools/mutation/modules/svelte-site.stryker.mjs
 *   …the same with --mutate "<file>,<file>" for some files only.
 *   SITE_MUTATION_TESTS="try-link control-type" limits the tests by name.
 *
 * FEATURES & RATIONALE:
 * 1. Command runner: every mutant is a new process, so a module's top-level
 *    code is measured as well as its functions.
 * 2. The runner starts only the tests that load the mutated file, and a browser
 *    bundle is built once for all the mutants, so the cost of a mutant is that
 *    of the tests of its own file.
 * 3. Components are prepared for Stryker's parser, which misreads an object
 *    literal in a template (svelte-site/instrumenter.mjs).
 * ==============================================================================
 */

import os from 'node:os';

import paths from '../../lib/repo-paths.cjs';
import { prepareInstrumenter } from './svelte-site/instrumenter.mjs';

await prepareInstrumenter();

const site = (pattern) => `${paths.rel('site')}/${pattern}`;
const RUNNER = `${paths.rel('tools')}/mutation/modules/svelte-site/run-tests.mjs`;

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'command',
	commandRunner: {
		command: ['node', RUNNER, process.env.SITE_MUTATION_TESTS].filter(Boolean).join(' ')
	},

	mutate: [
		site('**/*.js'),
		site('**/*.svelte'),
		// The demo page of the icon font's generator, which the site never loads.
		`!${site('lib/icons/icomoon/demo-files/**')}`
	],

	reporters: ['html', 'json', 'clear-text', 'progress'],
	htmlReporter: { fileName: 'reports/mutation/svelte-site.html' },
	jsonReporter: { fileName: 'reports/mutation/svelte-site.json' },

	thresholds: { break: 100, low: 100, high: 100 },

	// Added to 1.5 times the whole harness: room for a browser on a busy machine.
	timeoutMS: 15000,
	// The first run is every test file, one after the other.
	dryRunTimeoutMinutes: 60,
	// A mutant may start its own browser beside Node, so a worker needs two cores.
	concurrency: Math.max(1, Math.floor(os.availableParallelism() / 2)),
	tempDirName: '.stryker-tmp',
	cleanTempDir: true,
	disableTypeChecks: false,

	// Unlike the root configuration, `_generated` is copied: the site imports it.
	ignorePatterns: ['/reports', '.stryker-tmp', '.claude', '.git', '/build', '/.site-static']
};

export default config;
