// tools/mutation/lane-options.cjs

/**
 * ==============================================================================
 * MODULE: What a Mutation Lane Needs
 * DESCRIPTION:
 * Gathers, for one lane of a run, the tests that are its own, the files it
 * mutates and what earlier runs already measured.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { openCache } = require('./cache.cjs');

const CACHE_DIR = path.join(REPO_ROOT, '.mutation-cache');

/** What a lane needs to run: its tests, the files it mutates and the sandboxes. */
function laneOptions(name, { config, files, mutants, options, sandboxes, cache, each }) {
	const own = config.targets.filter(({ lane }) => lane === name);
	const chosen = mutants.filter(({ lanes }) => lanes.includes(name));
	return {
		driver: name,
		tests: (file) => own.some((target) => target.tests(file)),
		files,
		roots: sandboxes.roots,
		cache,
		each,
		workers: options.workers,
		quick: options.quick,
		budget: (options['mutant-budget'] || 0) * 1000,
		mutated: [...new Set(chosen.map(({ file }) => file))],
		// What one run measures of the tests serves the runs of the other files.
		covered: files.filter((file) => own.some((target) => target.mutate(file))),
		ceiling: options['check-ceiling'],
		// What a check executes is the same whichever configuration asks.
		coverage: name === 'node' ? openCache(CACHE_DIR, 'node-coverage') : undefined,
		// What the compiler refuses depends on the sources alone.
		refusals: name === 'swift' ? openCache(CACHE_DIR, 'swift-refusals') : undefined
	};
}

module.exports = { CACHE_DIR, laneOptions };
