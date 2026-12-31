// tools/mutation/lanes.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Lanes
 * DESCRIPTION:
 * Names, for each language the mutation command covers, what lists the mutants
 * of a file and what runs their tests. A new language adds its lines here.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { openCache } = require('./cache.cjs');
const { listGoMutants, openGoLane } = require('./go-lane.cjs');
const { openLuaLane } = require('./lua-lane.cjs');
const { listMutants } = require('./mutants.cjs');
const { openNodeLane } = require('./node-lane.cjs');
const { listNodeMutants } = require('./node-mutants.cjs');
const { openPythonLane } = require('./python-lane.cjs');
const { openShellLane } = require('./shell-lane.cjs');
const { listShellMutants } = require('./shell-mutants.cjs');

const CACHE_DIR = path.join(REPO_ROOT, '.mutation-cache');

const LISTERS = {
	'.lua': (source) => listMutants(source, 'lua'),
	'.ahk': (source) => listMutants(source, 'ahk'),
	'.py': (source) => listMutants(source, 'python'),
	'.go': (_source, file) => listGoMutants(file),
	'.sh': listShellMutants,
	// The Swift lane reads the launcher's package as it loads.
	'.swift': (_source, file) => require('./swift-lane.cjs').listSwiftMutants(file),
	'.cjs': listNodeMutants,
	'.mjs': listNodeMutants,
	'.js': listNodeMutants
};
const OPENERS = {
	// Wine is asked for only by a module that mutates AutoHotkey.
	windows: (options) => require('./ahk-lane.cjs').openAhkLane(options),
	python: openPythonLane,
	go: openGoLane,
	node: openNodeLane,
	shell: openShellLane,
	swift: (options) => require('./swift-lane.cjs').openSwiftLane(options)
};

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

/**
 * Opens the lane that runs one language's tests.
 * @param {{driver: string}} options The lane's name and what it needs.
 */
function openLane(options) {
	return (OPENERS[options.driver] || openLuaLane)(options);
}

module.exports = { CACHE_DIR, LISTERS, laneOptions, openLane };
