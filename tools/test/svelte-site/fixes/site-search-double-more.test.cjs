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
const { Element, settle, run, check } = require('../support/site-static-page.cjs');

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
	const list = new Element('ol');
	const more = new Element('button', { hidden: true });
	const root = new Element('search', {
		dataset: { index: 'p.js', none: 'none', one: 'one', other: '#', failed: 'failed' }
	})
		.on('form', new Element('form'))
		.on('input', new Element('input'))
		.on('[role=status]', new Element('p'))
		.on('ol', list)
		.on(':scope > button', more);
	const document = new Element('document', {
		baseURI: 'https://s.test/',
		createElement: (tag) => {
			const made = new Element(tag);
			if (tag === 'li') made.querySelector = () => null;
			return made;
		},
		createDocumentFragment: () => new Element('fragment')
	}).on('search[data-index]', root);
	run('search.js', {
		document,
		location: { href: 'https://s.test/?q=a' },
		history: { replaceState() {} },
		clearTimeout,
		DOMParser: class {
			parseFromString() {
				return { body: { childNodes: [] } };
			}
		},
		__import: async () => ({ options: async () => {}, search: async () => ({ results: hits }) })
	});
	await settle();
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
