// tools/test/svelte-site/fixes/site-level-layout-not-ahead.test.mjs

/**
 * ==============================================================================
 * MODULE: A Level Layout Is Not Ahead
 * DESCRIPTION:
 * A layout with the same value as ours on a measure was named as beating it
 * when it was listed before ours, so a page could say we are behind on a tie.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadData } from '../support/site-data-world.mjs';

test('a layout level with ours does not beat it, wherever it is listed', async () => {
	const { module } = await loadData();
	// Every layout of the data world reads 1 on « home ».
	for (const ids of [
		['ergopti', 'fast'],
		['fast', 'ergopti']
	]) {
		assert.equal(module.betterOn('c', 'home', ids), null, ids.join());
		assert.throws(
			() => module.best('c', 'home', ids),
			new Error('site data: no layout beats ours on home any more')
		);
	}
});
