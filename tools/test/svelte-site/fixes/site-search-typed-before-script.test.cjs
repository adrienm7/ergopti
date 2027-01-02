// tools/test/svelte-site/fixes/site-search-typed-before-script.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Search Typed Before Its Script
 * DESCRIPTION:
 * On a slow network, the visitor types in the search page before search.js
 * comes: the letters stay and are searched (site-search-typed-before-script).
 *
 * FEATURES & RATIONALE:
 * 1. Until 2027-01-02 the script wrote the query of the address, often empty, over
 *    the field as it started: what was typed was lost and no search ran.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { check } = require('../support/site-static-page.cjs');
const { openSearch } = require('../support/site-search-page.cjs');

const openedOn = (href, before) => openSearch([], undefined, { href, ...before });

check(async () => {
	const early = await openedOn('https://s.test/search', { typed: 'kanata' });
	assert.equal(early.input.value, 'kanata', 'the letters stay in the field');
	assert.deepEqual(early.asked, [['kanata', undefined]], 'and are searched at once');

	// Over a linked query too: the visitor wrote last.
	const over = await openedOn('https://s.test/search?q=x', { typed: 'kanata' });
	assert.deepEqual(over.asked, [['kanata', undefined]]);

	const ticked = await openedOn('https://s.test/search?q=x', { ticked: true });
	assert.equal(ticked.scope.checked, true, 'a box ticked before stays ticked');
	assert.deepEqual(ticked.asked, [['x', 'docs']]);

	// Untouched, the page still takes both from its address.
	const linked = await openedOn('https://s.test/search?q=x&in=docs');
	assert.equal(linked.input.value, 'x');
	assert.deepEqual(linked.asked, [['x', 'docs']]);
});
