// tools/mutation/modules/analyzer-formats.stryker.mjs

/**
 * ==============================================================================
 * MODULE: Stryker Configuration of the Lot analyzer-formats
 * DESCRIPTION:
 * Mutates one layout analysis script, named by MUTATION_TARGET, and requires
 * every mutant to be killed.
 *
 * USAGE:
 *   MUTATION_TARGET=board_image npx stryker run <this file>
 * ==============================================================================
 */

import os from 'node:os';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

import paths from '../../lib/paths.cjs';

const require = createRequire(import.meta.url);
const TARGETS = require('./analyzer-formats.targets.cjs');

const HARNESS = fileURLToPath(new URL('./analyzer-formats.harness.cjs', import.meta.url));
const name = process.env.MUTATION_TARGET;
// Two runs of one target side by side (two line ranges) must not share their files.
const run = process.env.MUTATION_RUN ? `${name}-${process.env.MUTATION_RUN}` : name;
const target = TARGETS[name];
if (!target) throw new Error(`MUTATION_TARGET must be one of ${Object.keys(TARGETS).join(', ')}`);

/** @type {import('@stryker-mutator/core').PartialStrykerOptions} */
const config = {
	testRunner: 'command',
	// Stryker would head every script with a comment, which a byte-exact check of a vendored file refuses.
	disableTypeChecks: false,
	commandRunner: {
		// Relative to the working folder, which is Stryker's sandbox when the command runs.
		command: `node --max-old-space-size=1500 ${path.relative(process.cwd(), HARNESS)}`
	},
	mutate: [paths.sharedRel(`ui/layout_analysis/${target.script}`)],
	reporters: ['clear-text', 'json'],
	jsonReporter: { fileName: `reports/mutation/analyzer-formats/${run}.json` },
	thresholds: { break: 100, low: 100, high: 100 },
	// Generous: a timeout counts as a kill, so a loaded machine must not reach it.
	timeoutMS: 60000,
	concurrency: Number(process.env.MUTATION_WORKERS || Math.max(1, os.availableParallelism() - 1)),
	tempDirName: `.stryker-tmp/${run}`,
	cleanTempDir: true,
	incremental: true,
	incrementalFile: `reports/mutation/analyzer-formats/incremental/${run}.json`,
	ignorePatterns: ['node_modules', '/build', 'reports', '.stryker-tmp', '.claude', '.git']
};

export default config;
