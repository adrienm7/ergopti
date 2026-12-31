// tools/test/test-html-scan.cjs

/**
 * ==============================================================================
 * MODULE: HTML Scan Test
 * DESCRIPTION:
 * Holds {tools.test}/lib/html-scan.cjs and {tools.lib}/text/html-strip.cjs to the HTML
 * tokenizer's reading: tag
 * names in any case, end tags with trailing whitespace or text, every comment
 * closing form, removed blocks that never splice a new one, and a refusal of
 * an unclosed comment, element or tag.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { stripHtmlComments, scriptElements, startTags } = require('./lib/html-scan.cjs');
const { stripHtmlBlocks, stripTags } = require('../lib/text/html-strip.cjs');

assert.equal(
	stripHtmlComments('a<!-- x -->b<!-->c<!--->d<!-- y --!>e'),
	'abcde',
	'every comment closing form ends the comment'
);
assert.throws(() => stripHtmlComments('a<!-- open'), /unclosed HTML comment/);
assert.deepEqual(
	scriptElements('<SCRIPT src="a">x</script >y<script>z</SCRIPT\t\n bar><scripts>no</scripts>'),
	[
		{ attributes: ' src="a"', body: 'x' },
		{ attributes: '', body: 'z' }
	],
	'script elements match in any case and end at any HTML end tag'
);
assert.deepEqual(
	startTags('<LINK rel="a"><!-- <script src="hidden"> --><Script src="b"><linked>', [
		'link',
		'script'
	]),
	[
		{ name: 'link', tag: '<LINK rel="a">' },
		{ name: 'script', tag: '<Script src="b">' }
	],
	'start tags outside comments are listed under their lower-case name'
);

// ==========================================
// ===== Stripping blocks and tags ==========
// ==========================================

const BLOCKS = ['script', 'style', 'svelte:head'];
assert.equal(
	stripHtmlBlocks('a<SCRIPT lang="ts">x<!-- y</script >b<style>p{}</STYLE\n>c', BLOCKS),
	'abc',
	'an element ends at its first end tag in any case, and its raw text hides a "<!--"'
);
const spliced = '<scr<script>x</script>ipt>alert(1)</script>';
assert.equal(
	stripHtmlBlocks(spliced, BLOCKS),
	spliced,
	'a "<" inside a kept tag starts nothing, so no removal splices a new element'
);
assert.equal(
	stripHtmlBlocks('<svelte:head><script>x</script></svelte:head><p>t</p><!-- c -->', BLOCKS),
	'<p>t</p>',
	'a block holding another block goes whole, and comments go too'
);
assert.equal(
	stripHtmlBlocks('<scripts>kept</scripts><stylesheet/>', BLOCKS),
	'<scripts>kept</scripts><stylesheet/>',
	'a longer name is another element'
);
assert.equal(
	stripHtmlBlocks('l1<script>\nx\n</script>l3', BLOCKS, { blank: true }),
	'l1        \n \n         l3',
	'blank mode keeps every offset and line break'
);
assert.throws(() => stripHtmlBlocks('a<script>x', BLOCKS), /unclosed <script> element/);
assert.throws(() => stripHtmlBlocks('a<style lang="x"', ['style']), /unclosed tag/);
assert.equal(
	stripHtmlBlocks(
		'<p>a<sup class="mw-ref reference">[1]</sup><sup>2</sup></p>',
		(name, tag) => /\breference\b/.test(tag),
		{ names: ['sup'] }
	),
	'<p>a<sup>2</sup></p>',
	'a predicate picks elements by their start tag'
);
assert.equal(stripTags('<p>a <b>b</b><br/>c</p>'), 'a bc', 'tags go, text stays');
assert.equal(stripTags('<<b>script>x'), 'script>x', 'the result never holds a "<"');
assert.throws(() => stripTags('a <b'), /unclosed tag/);

console.log('[OK] HTML scan: comments, script elements, start tags, removed blocks and tags.');
