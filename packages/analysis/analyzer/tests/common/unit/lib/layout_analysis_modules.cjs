// packages/analysis/analyzer/tests/common/unit/lib/layout_analysis_modules.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Modules For Tests
 * DESCRIPTION:
 * Loads the layout analysis engine and the other analysers' scorers as fresh
 * instances in the test's own realm, on the generated data or on data a test
 * changes, so each test drives the published API on a small input.
 *
 * FEATURES & RATIONALE:
 * 1. The test's own realm: values compare with deepStrictEqual, which a vm
 *    context's own Object and Array prototypes would refuse.
 * 2. Fresh instances: the engine caches the data it reads, so a test that
 *    changes a constant of the model takes its own copy of both.
 * 3. One owner of the paths: every focused test reads the package's own
 *    sources.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');

// A file every checkout holds: walking up to it finds the root at any depth.
const MARKER = path.join('manifest', 'paths.json');
const PACKAGE = path.resolve(__dirname, '..', '..', '..', '..');

/**
 * The repository root.
 * @returns {string} The folder.
 * @throws {Error} When no parent folder holds the marker.
 */
function repositoryRoot() {
	let directory = PACKAGE;
	while (!fs.existsSync(path.join(directory, MARKER))) {
		const parent = path.dirname(directory);
		if (parent === directory) throw new Error(`no repository above ${PACKAGE}`);
		directory = parent;
	}
	return directory;
}

// Anchored at the root package.json, whose « #paths » import names the resolver.
const repoPaths = createRequire(path.join(repositoryRoot(), 'package.json'))('#paths');
const DATA_PATH = path.join(PACKAGE, '_generated', 'analysis_data.js');
// The legend is generated for the pages; the engine names dead keys with it.
const LEGEND_PATH = repoPaths.abs('ergoptia.shared', 'ui', '_generated', 'key_legend.js');
const ENGINE_PATH = path.join(PACKAGE, 'src', 'common', 'analysis_engine.js');
const SCORES_PATH = path.join(PACKAGE, 'src', 'common', 'analyser_scores.js');

/**
 * Evaluates a classic script with the globals it reads and gives one of its
 * own globals. `module` is shadowed: a page has none.
 * @param {string} file - The script.
 * @param {string} name - The global it declares.
 * @param {object} globals - The globals it reads, by name.
 * @returns {*} The declared global.
 */
function evaluate(file, name, globals) {
	const names = Object.keys(globals);
	const run = new Function(...names, 'module', `${fs.readFileSync(file, 'utf8')}\nreturn ${name};`);
	return run(...names.map((key) => globals[key]), undefined);
}

/**
 * A fresh engine with its scorers.
 * @param {object} [options]
 * @param {function(object): void} [options.change] - Edits this instance's own
 *   copy of the generated data before anything reads it.
 * @param {object} [options.globals] - Replaces a global the modules read
 *   (`undefined` stands for a script the page did not load).
 * @returns {{engine: object, scores: object, data: object}} The modules and
 *   the data they read.
 */
function loadAnalysis({ change, globals = {} } = {}) {
	const data = evaluate(DATA_PATH, 'LAYOUT_ANALYSIS_DATA', {});
	if (change) change(data);
	const given = {
		LAYOUT_ANALYSIS_DATA: data,
		KEY_LEGEND: evaluate(LEGEND_PATH, 'KEY_LEGEND', {}),
		...globals
	};
	const engine = evaluate(ENGINE_PATH, 'LAYOUT_ANALYSIS', given);
	const scores = evaluate(SCORES_PATH, 'LAYOUT_ANALYSER_SCORES', {
		...given,
		LAYOUT_ANALYSIS: 'LAYOUT_ANALYSIS' in globals ? globals.LAYOUT_ANALYSIS : engine
	});
	return { engine, scores, data };
}

/**
 * A named-check runner: every failure is printed, and the process fails at its
 * end when one failed or when no check ran.
 * @param {string} suite - The test file's name in the output.
 * @returns {function(string, function(): void): void} check(name, body).
 */
function createChecks(suite) {
	let passed = 0;
	const failed = [];
	process.on('exit', (code) => {
		if (code !== 0) return;
		console.log(`${suite}: ${passed} passed, ${failed.length} failed`);
		if (failed.length > 0 || passed === 0) process.exitCode = 1;
	});
	return (name, body) => {
		try {
			body();
			passed += 1;
		} catch (error) {
			failed.push(name);
			console.error(`FAIL ${suite}: ${name}\n${error.stack}`);
		}
	};
}

module.exports = { loadAnalysis, createChecks, repoPaths, ENGINE_PATH, SCORES_PATH };
