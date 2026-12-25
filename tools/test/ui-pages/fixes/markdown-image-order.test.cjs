// tools/test/ui-pages/fixes/markdown-image-order.test.cjs

/**
 * ==============================================================================
 * MODULE: Markdown Image Text Order
 * DESCRIPTION:
 * An image renders as its alternative text. The renderer wrote that text before
 * the words already read on the line: "see ![logo](x) now" became
 * "logosee  now" in the release notes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadMarkdown } = require('../support/markdown-page.cjs');

const render = loadMarkdown();

test('the alternative text stays where the image is', () => {
	assert.equal(render('see ![logo](x) now'), '<p>see logo now</p>');
	assert.equal(render('a ![b](x) c ![d](y) e'), '<p>a b c d e</p>');
	assert.equal(render('![logo](x) first'), '<p>logo first</p>');
});

test('inline Markdown in the alternative text keeps its place too', () => {
	assert.equal(
		render('see ![the **new** logo](x) now'),
		'<p>see the <strong>new</strong> logo now</p>'
	);
	assert.equal(render('**see ![logo](x) now**'), '<p><strong>see logo now</strong></p>');
});

test('an image inside a link label follows the words before it', () => {
	const options = { allow: () => true, open() {} };
	assert.equal(
		render('go [to ![logo](x) here](https://host.test/)', options),
		'<p>go <a>to logo here</a></p>'
	);
});
