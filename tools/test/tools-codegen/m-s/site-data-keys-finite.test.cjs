// tools/test/tools-codegen/m-s/site-data-keys-finite.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Data Unmeasured Metrics
 * DESCRIPTION:
 * A metric a layout cannot measure has no figure to quote: it is left out, never
 * published nor allowed to stop the build.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

const { newTable, putLayoutMetrics } = load('site/codegen-site-data-keys.cjs', {
	expose: ['newTable', 'putLayoutMetrics']
}).internals;

test('empty, non-finite and textual shares are left out', () => {
	const table = newTable();
	putLayoutMetrics(table.put, {
		metrics: [{ id: 'sfb', unit: '%' }],
		corpora: [
			{
				id: 'fr',
				results: [
					{
						layout: 'x',
						mark: 1,
						finger_shares: {},
						metrics: { sfb: 2, none: null, inf: Infinity, nan: NaN, text: '3' }
					}
				]
			}
		]
	});
	assert.deepEqual(Object.keys(table.keys), ['analysis.x.mark.fr', 'analysis.x.sfb.fr']);
});
