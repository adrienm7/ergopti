// packages/services/metrics/tests/web/unit/fixtures.js

/**
 * ==============================================================================
 * MODULE: Web Recorder Test Fixtures
 * DESCRIPTION:
 * What the web recorder's tests share: the metrics canon and the analyser
 * engine loaded as the pages load them (classic scripts in a vm context), the
 * shared corpora and the [keystats] timings read from their own files.
 *
 * FEATURES & RATIONALE:
 * 1. Real sources: every value comes from the file the drivers read, never a
 *    copy in a test.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { createRequire } from 'node:module';

/**
 * A require anchored at the repository root, whose package.json names the
 * path resolver: the first folder above this file that holds the marker.
 * @returns {NodeJS.Require}
 */
function requireFromRoot() {
	const marker = path.join('manifest', 'paths.json');
	let root = import.meta.dirname;
	while (!fs.existsSync(path.join(root, marker))) {
		if (root === path.dirname(root)) throw new Error('no repository above the metrics tests');
		root = path.dirname(root);
	}
	return createRequire(path.join(root, 'package.json'));
}

const require = requireFromRoot();
const toml = require('smol-toml');
const repoPaths = require('#paths');
const shared = (...parts) => repoPaths.abs('ergoptia.shared', ...parts);

// ============================
// ======= 1/ Sources =========
// ============================

/** The metrics canon, loaded as a page loads the classic script. */
export function loadWpmCanon() {
	const context = vm.createContext({});
	const file = repoPaths.abs('metrics', 'src', 'web', 'metrics_wpm.js');
	vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file });
	return vm.runInContext('METRICS_WPM', context);
}

/** The analyser engine with its data, loaded as the Studio page loads them. */
export function loadAnalyser() {
	const context = vm.createContext({});
	for (const file of [
		shared('ui', '_generated', 'key_legend.js'),
		repoPaths.abs('analyzer', '_generated', 'analysis_data.js'),
		repoPaths.abs('analyzer', 'src', 'common', 'analysis_engine.js')
	])
		vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file });
	return vm.runInContext('LAYOUT_ANALYSIS', context);
}

/** The [keystats] table of the shared timing canon. */
export function keystatsTimings() {
	return toml.parse(fs.readFileSync(shared('core', 'timing', 'data', 'constants.toml'), 'utf8'))
		.keystats;
}

/**
 * One shared corpus file, parsed.
 * @param {...string} segments - Path under _shared/tests/corpus/.
 * @returns {object} The JSON.
 */
export function corpus(...segments) {
	return JSON.parse(fs.readFileSync(shared('tests', 'corpus', ...segments), 'utf8'));
}

/** The French speed corpus the analyser's own tests count. */
export function frenchText() {
	return fs.readFileSync(
		repoPaths.abs('corpus.languages', 'french', 'original', 'corpus_nemolivier.txt'),
		'utf8'
	);
}

/** The timings generator, to check its projection is fresh. */
export function timingsGenerator() {
	return require(repoPaths.abs('tools.build', 'site/gen-metrics-web-recorder-timings.cjs'));
}
