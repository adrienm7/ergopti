// tools/test/tools-codegen/a-g/feature-inventory-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Feature Inventory Projection Edges
 * DESCRIPTION:
 * The smallest accepted action inventory, every layer family, reasons that lack a
 * translation, redundant hidden reasons and where formatted outputs are cached.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	shared,
	SCRIPT,
	ALL,
	input,
	renderOf
} = require('../helpers/feature-inventory-fixture.cjs');

const sourcesOf = (i) => [
	i.features,
	i.locales,
	i.actions,
	i.menu,
	i.layers,
	i.tapHolds,
	i.behaviors,
	i.hidden
];
const projected = (i) => require(shared.abs(SCRIPT)).project(...sourcesOf(i));

test('exactly two hundred action rows are enough', () => {
	const i = input();
	delete i.actions.ax_actions.z;
	i.layers = {};
	assert.equal(projected(i).actions.length, 200);
});

test('layer source kinds and parameters are listed too', () => {
	const i = input();
	i.layers.source_kinds = { key: { all: 'x' } };
	i.layers.parameters = { delay: { platforms: ['linux'], reason_key: 'why.win' } };
	const paths = projected(i).actions.map((row) => row.path);
	assert.ok(paths.includes('layers.source_kinds.key'));
	assert.ok(paths.includes('layers.parameters.delay'));
});

test('a reason key without translation on an unrestricted feature reads empty', () => {
	const i = input();
	i.features[3] = { ...i.features[3], platforms: ALL, reason_key: 'why.none' };
	assert.deepEqual(projected(i).features[3].reason, { fr: '', en: '' });
});

test('a menu reason missing in English is refused', () => {
	const i = input();
	delete i.locales.en['why.hidden'];
	assert.throws(() => renderOf(i), /no translated reason: top\.p\.two/);
});

test('a hidden reason for a row that states its own is stale', () => {
	const i = input();
	i.hidden['top.one'] = 'why.hidden';
	assert.throws(() => renderOf(i), /Stale hidden-row reason: top\.one/);
});

test('formatted outputs are cached in their own folder', () => {
	const i = input();
	require(shared.abs(SCRIPT)).render(...sourcesOf(i));
	// The cache's owner folder is named by derived-cache.cjs: the run made only it.
	const cache = shared.abs('node_modules/.cache');
	const [owner, ...others] = fs.readdirSync(cache);
	assert.deepEqual(others, []);
	const entries = fs.readdirSync(`${cache}/${owner}/formatted-outputs`);
	assert.equal(entries.filter((name) => name.endsWith('.json')).length, 2);
});
