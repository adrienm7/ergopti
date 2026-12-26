// tools/test/svelte-site/fixes/site-search-double-more.test.cjs

/**
 * ==============================================================================
 * MODULE: Search Results Asked Twice
 * DESCRIPTION:
 * A second press of « more » while the next results load adds them once
 * (site-search-double-more).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { settle, check } = require('../support/site-static-page.cjs');
const { openSearch } = require('../support/site-search-page.cjs');

check(async () => {
	const held = [];
	const hits = Array.from({ length: 30 }, (_, at) => ({
		data: () =>
			new Promise((resolve) => {
				const answer = () => resolve({ url: `/p${at}`, meta: { title: `P${at}` }, excerpt: '' });
				if (at < 10) answer();
				else held.push(answer);
			})
	}));
	const { list, more } = await openSearch(hits, (tag, element) => {
		if (tag === 'li') element.querySelector = () => null;
	});
	assert.equal(list.children.length, 10);
	const presses = [more.emit('click'), more.emit('click')];
	await settle();
	for (const answer of held.splice(0)) answer();
	await Promise.all(presses);
	await settle();
	assert.equal(list.children.length, 20, 'the next results, once');
	const next = more.emit('click');
	await settle();
	for (const answer of held.splice(0)) answer();
	await next;
	await settle();
	assert.equal(list.children.length, 30, 'the button still asks for the rest');
});
