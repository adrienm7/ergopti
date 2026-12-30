// tools/test/test-lib-competitors-site.cjs

/**
 * ==============================================================================
 * MODULE: Competitors Site Projection Test
 * DESCRIPTION:
 * Projects planted modules for the website: one row per product, sorted, holding
 * what each module says about that product and nothing said about another.
 *
 * ROOT CAUSE ENCODED:
 * The committed site model is compared with this same projection, so a module's
 * note lost here was lost from the site and from its check.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { siteOurs, siteProducts } = require('../lib/site/competitors/competitors-site.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const PACKAGES = repoPaths.rel('packages');

const entry = (id, extra) => ({
	id,
	features: [],
	better: [],
	taken: [],
	differences: [],
	...extra
});
const product = (name) => ({ name, version: `${name} 1`, checked: '2026-01-02' });
const files = [
	{
		module: 'editor',
		dir: `${PACKAGES}/editor`,
		file: {
			competitors: [
				entry('mid', { product: product('Mid') }),
				entry('zed', {
					product: product('Zed'),
					summary: 'Near ours.',
					features: [{ key: 'x', support: 'yes' }],
					better: ['Small.'],
					differences: ['Ours is free.']
				}),
				entry('abc', { product: product('Abc') })
			]
		}
	},
	{
		module: 'keyviz',
		dir: `${PACKAGES}/keyviz`,
		file: {
			competitors: [
				entry('zed', {
					product_ref: `${PACKAGES}/editor`,
					features: [{ key: 'y', support: 'no', version: 'Zed 0', checked: '2025-01-01' }]
				})
			]
		}
	}
];
const nothing = [{ module: 'editor', features: [], they_do_better: [], we_differ: [] }];
assert.deepEqual(siteProducts(files), [
	{ id: 'abc', ...product('Abc'), modules: nothing },
	{ id: 'mid', ...product('Mid'), modules: nothing },
	{
		id: 'zed',
		...product('Zed'),
		modules: [
			{
				module: 'editor',
				summary: 'Near ours.',
				features: [{ key: 'x', support: 'yes', version: 'Zed 1', checked: '2026-01-02' }],
				they_do_better: ['Small.'],
				we_differ: ['Ours is free.']
			},
			{
				module: 'keyviz',
				features: [{ key: 'y', support: 'no', version: 'Zed 0', checked: '2025-01-01' }],
				they_do_better: [],
				we_differ: []
			}
		]
	}
]);
// Our own side, for the modules that describe it.
const ours = { summary: 'Ours.', price: 'free' };
const ergopti = [{ key: 'x', support: 'yes', note: 'kept out' }];
assert.deepEqual(
	siteOurs([
		{ module: 'editor', file: { ours, ergopti } },
		{ module: 'keyviz', file: { ergopti } }
	]),
	[{ module: 'editor', ...ours, features: [{ key: 'x', support: 'yes' }] }]
);
console.log('[OK] competitors site projection: each module speaks of its own products.');
