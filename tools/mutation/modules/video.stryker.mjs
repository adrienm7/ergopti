// tools/mutation/modules/video.stryker.mjs

/**
 * ==============================================================================
 * MODULE: Stryker Mutation Testing Configuration (promotional video)
 * DESCRIPTION:
 * Mutates the logic of the promo film: the timing arithmetic and data lookups of
 * the compositions, and the preparation and render scripts. Run from the
 * repository root:
 *   npx stryker run <this file>
 *
 * FEATURES & RATIONALE:
 * 1. Command runner: each test is a plain Node script that compiles the source
 *    from disk, so it sees the mutants without a framework adapter.
 * 2. Fixed looks and written content are left to the ignorer beside this file;
 *    styles.ts holds nothing else and is not listed.
 * 3. Thresholds: 100 on all three levels, so any survivor fails the run.
 * ==============================================================================
 */

import os from 'node:os';
import { fileURLToPath } from 'node:url';

import repoPaths from '../../lib/repo-paths.cjs';

import { strykerPlugins } from './video-presentation-ignorer.mjs';

// VIDEO_TESTS names the tests that load the files of a `--mutate` run, so a part
// of the film is measured without the tests that never see it.
const ALL_TESTS = 'lib components scenes-story scenes-keys scripts prepare audio driver-facts';
const TESTS = (process.env.VIDEO_TESTS || ALL_TESTS).split(' ');

const SOURCES = `${repoPaths.rel('video')}/src/{common,node}`;

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'command',
	commandRunner: {
		command: TESTS.map(
			(name) => `node ${repoPaths.rel('tools.test')}/svelte-site/video/video-${name}.test.cjs`
		).join(' && ')
	},

	mutate: [
		`${SOURCES}/**/*.{ts,tsx,mjs}`,
		`!${SOURCES}/**/*.d.ts`,
		`!${repoPaths.rel('video')}/src/common/styles.ts`
	],

	plugins: [fileURLToPath(new URL('./video-presentation-ignorer.mjs', import.meta.url))],
	ignorers: strykerPlugins.map((plugin) => plugin.name),

	reporters: ['html', 'clear-text', 'progress', 'json'],
	htmlReporter: { fileName: 'reports/mutation/video.html' },

	thresholds: { break: 100, low: 100, high: 100 },

	// The whole chain runs in a few seconds; a mutant still running after that
	// and this grace is an infinite loop.
	timeoutMS: 10000,
	concurrency: Math.max(1, os.availableParallelism() - 1),
	tempDirName: '.stryker-tmp',
	cleanTempDir: true,

	ignorePatterns: ['_generated', 'node_modules', 'reports', '.stryker-tmp', '.claude', '.git']
};

export default config;
