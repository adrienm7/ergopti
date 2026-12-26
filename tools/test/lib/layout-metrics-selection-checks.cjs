// tools/test/lib/layout-metrics-selection-checks.cjs

/**
 * ==============================================================================
 * MODULE: Layout Metrics Selection Checks
 * DESCRIPTION:
 * The part of test-competitors.cjs about the layouts the site's metrics measure:
 * the selection names its schema and follows it, planted mistakes are refused,
 * and every layout a compared product names is measured.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const competitors = require('../../lib/site/competitors/competitors.cjs');
const { siteProducts } = require('../../lib/site/competitors/competitors-site.cjs');
const modules = require('../../lib/modules/modules.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

/** Checks the committed selection, then copies of it with one mistake each. */
function checkSelection() {
	const selection = repoPaths.abs('site', 'content/data/catalog/layout_metrics_selection.json');
	const data = JSON.parse(fs.readFileSync(selection, 'utf8'));
	const selectionSchema = JSON.parse(
		fs.readFileSync(path.resolve(path.dirname(selection), data.$schema), 'utf8')
	);
	const problems = (value) => modules.validateManifest(value, selectionSchema);
	assert.deepEqual(problems(data), [], 'layout_metrics_selection.json breaks its schema');
	for (const [label, planted] of [
		['a missing list', { ...data, corpora: undefined }],
		['an empty list', { ...data, layouts: [] }],
		['a layout that is no text', { ...data, layouts: [1] }],
		['another version', { ...data, schema_version: 2 }],
		['an unknown key', { ...data, layout: [] }]
	])
		assert.notDeepEqual(
			problems(JSON.parse(JSON.stringify(planted))),
			[],
			`the schema accepts ${label}`
		);
	const measured = data.layouts;
	for (const row of siteProducts(competitors.loadCompetitors()))
		assert.ok(
			row.metrics_layout === undefined || measured.includes(row.metrics_layout),
			`${row.id}: metrics_layout ${row.metrics_layout} is not measured`
		);
}

module.exports = { checkSelection };
