// apps/site/src/web/lib/server/analyzer.server.js

/**
 * ==============================================================================
 * MODULE: Site Analyzer
 * DESCRIPTION:
 * The layout analyzer at build time, loaded once as the Comparer loads it.
 * ==============================================================================
 */

import { createRequire } from 'node:module';
import { repoPaths } from './driver-files.server.js';

const load = createRequire(repoPaths.abs('tools.lib', 'package.json'));

/** The engine, its data, and the n-gram tables of the texts the pages count. */
export const analyzer = load('./site/site-analyzer-data.cjs').loadAnalyzer([
	'fr_wikipedia_1m',
	'en_wikipedia_1m'
]);
