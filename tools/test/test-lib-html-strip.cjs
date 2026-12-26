// tools/test/test-lib-html-strip.cjs

/**
 * ==============================================================================
 * MODULE: HTML Strip Boundary Test
 * DESCRIPTION:
 * Strips planted fragments whose comments, tags and elements touch, nest or never
 * close, and compares the exact text left.
 *
 * ROOT CAUSE ENCODED:
 * The pages the tools read are well formed, so a scan that skipped one character
 * too many, or accepted an unclosed element, changed no result.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { stripHtmlBlocks, stripHtmlComments, stripTags } = require('../lib/text/html-strip.cjs');

for (const [html, expected] of [
	['a<!-- x -->b', 'ab'],
	['<!---->b', 'b'],
	['<!-->b-->', 'b-->'],
	['<!--->b-->', 'b-->'],
	['<!-- x --!>b', 'b'],
	['<!-- x -- > y -->b', 'b'],
	['<!--a--><!--b-->c<!--d-->', 'c'],
	['<!-<!-- x -->- y -->', '<!-- y -->'],
	['<p title="<!-- x -->">b</p>', '<p title="<!-- x -->">b</p>'],
	['1 < 2 <!-- x -->', '1 < 2 '],
	['<3<!-- x -->', '<3'],
	['</p<!-- x -->b', '</p<!-- x -->b'],
	['<p', '<p'],
	['<p<!-- x', null],
	['', ''],
	['no tag', 'no tag']
]) {
	if (expected === null) assert.throws(() => stripHtmlComments(html), /comment at offset 2/);
	else assert.equal(stripHtmlComments(html), expected, html);
}
assert.throws(() => stripHtmlComments('ab<!-- x --'), /^Error: unclosed HTML comment at offset 2$/);
assert.throws(() => stripHtmlComments('<!--a--><!--'), /offset 8/);

const names = ['script', 'pre'];
for (const [html, expected] of [
	['a<pre>b</pre>c', 'ac'],
	['a<PRE class="x">b</Pre >c', 'ac'],
	['a<pre\n>b</pre\tx>c', 'ac'],
	['a<pre/>b', 'ab'],
	['a<pre />b', 'ab'],
	['a<script/>b</script>c', 'ac'],
	['a<prefix>b</prefix>', 'a<prefix>b</prefix>'],
	['a<pre>b</prefix></pre>c', 'ac'],
	['a<pre>b</ pre></pre>c', 'ac'],
	['a</pre>b', 'a</pre>b'],
	['<script>"<!--"</script>b', 'b'],
	['<script>"<pre>"</script>b', 'b'],
	['<pre>x</pre><pre>y</pre>', ''],
	['<div data-x="<pre>">b</div>', '<div data-x="<pre>">b</div>'],
	['<div><pre>x</pre></div>', '<div></div>'],
	['< pre>b', '< pre>b'],
	['x<pre', 'x<pre'],
	['a<<pre>b</pre>c', 'a<c'],
	['abcd<div data-x="<pre>">b</div>', 'abcd<div data-x="<pre>">b</div>'],
	['<scr<pre></pre>ipt>x', '<scr<pre></pre>ipt>x']
])
	assert.equal(stripHtmlBlocks(html, names), expected, html);
assert.throws(
	() => stripHtmlBlocks('ab<pre>x', names),
	/^Error: unclosed <pre> element at offset 2$/
);
assert.throws(() => stripHtmlBlocks('a<pre x', names), /^Error: unclosed tag at offset 1$/);
assert.throws(() => stripHtmlBlocks('<pre>x</pre x', names), /unclosed tag at offset 6/);

assert.equal(stripHtmlBlocks('<style/>b</style>c', ['style']), 'c', 'a style has no short form');

// A predicate is asked about each named element, with its raw start tag.
const asked = [];
const kept = stripHtmlBlocks(
	'<pre id="a">1</pre><PRE id="b">2</PRE><div>3</div>',
	(name, tag) => {
		asked.push([name, tag]);
		return tag.includes('"b"');
	},
	{ names }
);
assert.equal(kept, '<pre id="a">1</pre><div>3</div>');
assert.deepEqual(asked, [
	['pre', '<pre id="a">'],
	['pre', '<PRE id="b">']
]);
for (const select of [() => true, undefined])
	assert.throws(() => stripHtmlBlocks('x', select), TypeError, 'the names are required');
assert.throws(() => stripHtmlBlocks('x', () => true, { names: 'pre' }), /element names/);

// An empty element ends at once, and an end tag may follow half of another.
assert.equal(stripHtmlBlocks('a<pre></pre>b', ['pre']), 'ab');
assert.equal(stripHtmlBlocks('a<pre>x</</pre>b', ['pre']), 'ab');

// Blanked, every character keeps its offset and every line its number.
assert.equal(
	stripHtmlBlocks('a<pre>\nxy</pre>b<!--\n-->c', names, { blank: true }),
	'a     \n        b    \n   c'
);
assert.equal(stripHtmlBlocks('a<pre>x</pre>b', names, { blank: false }), 'ab');

for (const [html, expected] of [
	['a<b>c</b>d', 'acd'],
	['<b>', ''],
	['a > b', 'a > b'],
	['a<b<c>d', 'ad'],
	['x<br/>y<i>z', 'xyz'],
	['', ''],
	['&lt;b&gt;', '&lt;b&gt;']
])
	assert.equal(stripTags(html), expected, html);
assert.throws(() => stripTags('ab<c'), /unclosed tag at offset 2/);
assert.throws(() => stripTags('a><b'), /unclosed tag at offset 2/);
console.log('[OK] HTML strip: each comment, element and tag ends where HTML ends it.');
