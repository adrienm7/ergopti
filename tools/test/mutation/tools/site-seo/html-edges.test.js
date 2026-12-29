// tools/test/mutation/tools/site-seo/html-edges.test.js

/**
 * ==============================================================================
 * MODULE: Prerendered HTML Reader Edge Mutation Suite
 * DESCRIPTION:
 * The shortest comment and the longest end tag the reader takes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { findAll, parseHtml, textContent } from '../../../../site-seo/lib/html.js';

const tags = (html) => findAll(parseHtml(html)).map((element) => element.tag);

test('an empty comment ends where it closes', () => {
	assert.deepEqual(tags('<!----><p>x</p>'), ['p']);
});

test('an end tag is read up to 200 characters, not beyond', () => {
	// "</p" and ">" are four of the characters
	const padded = (length) => `<p></p${' '.repeat(length - 4)}>y`;
	const [closed] = findAll(parseHtml(padded(200)));
	assert.equal(textContent(closed), '');
	const [open] = findAll(parseHtml(padded(201)));
	assert.notEqual(textContent(open), '');
});
