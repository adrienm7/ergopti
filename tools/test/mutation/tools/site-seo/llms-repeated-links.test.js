// tools/test/mutation/tools/site-seo/llms-repeated-links.test.js

/**
 * ==============================================================================
 * MODULE: Repeated Links Of The Full Text
 * DESCRIPTION:
 * The reference of a package repeated « Source code » with the same address under
 * each of its entries, 115 times on one page, and took the French full text over
 * its size ceiling. Such a paragraph is written once per page; everything else that
 * comes twice stays, since a repeated sentence or list may matter where it stands.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { parseHtml } from '../../../../site-seo/lib/html.js';
import { pageMarkdown } from '../../../../site-seo/lib/llms.js';
import { rawConfig } from './lib/fixtures.js';

const CONFIG = rawConfig();
const markdown = (html) =>
	pageMarkdown(CONFIG, { path: '/d/p', base: '', scope: parseHtml(html) }).split('\n\n');
const link = (label, href) => `<p><a href="${href}">${label}</a></p>`;

test('a paragraph made of one link is written once, where it first stands', () => {
	const source = link('Source', 'https://a.test/x.js');
	assert.deepEqual(markdown(`<h2>A</h2>${source}<h2>B</h2>${source}<h2>C</h2>${source}`), [
		'## A',
		'[Source](https://a.test/x.js)',
		'## B',
		'## C'
	]);
});

test('another address or another label is another link', () => {
	const html = [
		link('Source', 'https://a.test/x.js'),
		link('Source', 'https://a.test/y.js'),
		link('Code', 'https://a.test/x.js')
	].join('');
	assert.equal(markdown(html).length, 3);
});

test('what is more than one link stays each time', () => {
	const a = '<a href="https://a.test/x.js">Source</a>';
	const b = '<a href="https://a.test/y.js">Other</a>';
	for (const block of [
		`<p>See ${a}</p>`,
		`<p>${a} here</p>`,
		`<p>${a} ${b}</p>`,
		`<ul><li>${a}</li></ul>`
	])
		assert.equal(markdown(block + block).length, 2, block);
	assert.deepEqual(markdown('<p>Same.</p><p>Same.</p>'), ['Same.', 'Same.']);
});
