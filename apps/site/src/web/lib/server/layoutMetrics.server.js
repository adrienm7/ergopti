// apps/site/src/web/lib/server/layoutMetrics.server.js

/**
 * ==============================================================================
 * MODULE: Layout Comparison — Build-Time Analyzer Run
 * DESCRIPTION:
 * Runs the layout analyzer (@ergopti/analyzer) during the prerender on the
 * layouts, corpora and metrics that layout-comparison.json names, and returns
 * the values the comparison tables and charts of the site draw. No metric of
 * the site is typed by hand: a change to a layout, a corpus or the engine
 * changes the published numbers at the next deploy.
 *
 * FEATURES & RATIONALE:
 * 1. Same engine as the Lab: the analyzer's own scripts run in a vm context,
 *    as its tests and the Lab page load them, so the site cannot disagree
 *    with the tool a reader opens next.
 * 2. Units and directions come from the engine (`METRICS`): the tables show
 *    the unit and whether less or more is better without a copy here.
 * 3. Fail fast: an unknown layout, corpus or metric stops the build.
 * 4. Computed once per build: the result is cached for every page that asks.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import vm from 'node:vm';
import config from '../data/layout-comparison.json' with { type: 'json' };

const require = createRequire(resolve(process.cwd(), 'package.json'));
const repoPaths = require('#paths');
const { shared } = require(resolve(process.cwd(), 'tools/lib/paths.cjs'));

/** @type {ReturnType<typeof compute> | null} */
let cache = null;

/**
 * Load the analyzer and the corpora the comparison needs into one context.
 * @returns {{engine: any, corpora: Record<string, any>}} The engine and the n-gram tables by corpus id.
 */
function loadAnalyzer() {
	const sandbox = {};
	vm.createContext(sandbox);
	const files = [
		shared('ui', '_generated', 'key_legend.js'),
		repoPaths.abs('analyzer', '_generated/analysis_data.js'),
		repoPaths.abs('analyzer', 'src/common/analysis_engine.js'),
		...config.corpora.map((id) => repoPaths.abs('analyzer', `_generated/corpus_${id}.js`))
	];
	for (const file of files)
		vm.runInContext(readFileSync(file, 'utf8'), sandbox, { filename: file });
	return {
		engine: vm.runInContext('LAYOUT_ANALYSIS', sandbox),
		corpora: vm.runInContext('LAYOUT_ANALYSIS_CORPORA', sandbox)
	};
}

/**
 * Measure every configured layout on every configured corpus.
 * @returns {{keyboard: string, metricCount: number, metrics: {id: string, unit: string, better: string}[], corpora: {id: string, name: string, rows: {id: string, name: string, score: number, values: Record<string, number>}[]}[]}}
 * @throws {Error} On an unknown layout, corpus or metric.
 */
function compute() {
	const { engine, corpora } = loadAnalyzer();
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	for (const id of config.layouts)
		if (!library.has(id)) throw new Error(`layout-comparison: unknown layout ${id}`);
	for (const id of config.metrics)
		if (!(id in engine.METRICS)) throw new Error(`layout-comparison: unknown metric ${id}`);
	return {
		keyboard: config.keyboard,
		metricCount: Object.keys(engine.METRICS).length,
		metrics: config.metrics.map((id) => ({
			id,
			unit: engine.METRICS[id].unit,
			better: engine.METRICS[id].better,
			of: engine.METRICS[id].of
		})),
		corpora: config.corpora.map((id) => {
			const tables = corpora[id];
			if (!tables) throw new Error(`layout-comparison: unknown corpus ${id}`);
			return {
				id,
				rows: config.layouts.map((layoutId) => {
					const layout = library.get(layoutId);
					const result = engine.analyse(layout, tables, { keyboard: config.keyboard });
					return {
						id: layoutId,
						name: layout.name,
						score: result.score.mark,
						values: Object.fromEntries(config.metrics.map((m) => [m, result.metrics[m]]))
					};
				})
			};
		})
	};
}

/**
 * The layout comparison of this build, computed on first use.
 * @returns {ReturnType<typeof compute>} Metrics, then one table per corpus.
 */
export function layoutComparison() {
	cache ??= compute();
	return cache;
}
