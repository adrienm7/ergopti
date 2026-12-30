// tools/test/mutation/tools/mutation-site/markup.test.js

/**
 * ==============================================================================
 * MODULE: The Markup A Test Reads
 * DESCRIPTION:
 * What Svelte adds for itself is left out and nothing the component wrote is, and
 * the elements of some markup are read as a browser would name them.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { cleanHtml, elements } from '../../../../mutation/modules/svelte-site/markup.mjs';

test('the comments and the scope classes of Svelte are left out, no other class', () => {
	const cases = {
		'\n<!--[--><p>a</p><!-- b\nc --><p>d</p> \n': '<p>a</p><p>d</p>',
		'<p class="a svelte-0123abcd">b</p>': '<p class="a">b</p>',
		'<p class="svelte-0123abcd">b</p>': '<p>b</p>',
		'<p id="x" class="svelte-0123abcd a svelte-89abcdef">b</p>': '<p id="x" class="a">b</p>',
		'<p class="">c</p>': '<p class="">c</p>',
		'<p class="svelte-0123abcde">c</p>': '<p class="svelte-0123abcde">c</p>'
	};
	for (const [raw, clean] of Object.entries(cases)) assert.equal(cleanHtml(raw), clean);
});

test('each element of a name is read in order, with what it holds', () => {
	const html =
		'<div id="a" hidden>one <div data-b="&lt;&amp;&quot;&#39;&nbsp;&gt;&eacute;">two</div></div>' +
		'<divan>no</divan><div/>';
	assert.deepEqual(elements(html, 'div'), [
		{
			attributes: { id: 'a', hidden: '' },
			inner: 'one <div data-b="&lt;&amp;&quot;&#39;&nbsp;&gt;&eacute;">two</div>',
			text: 'one two'
		},
		{ attributes: { 'data-b': '<&"\'\u00a0>&eacute;' }, inner: 'two', text: 'two' },
		{ attributes: {}, inner: '', text: '' }
	]);
	assert.deepEqual(elements('<p>a</p>', 'b'), []);
});

test('an element that closes itself holds nothing of what follows', () => {
	const [image, last] = elements('<i src="a" /><i>b</i>', 'i');
	assert.deepEqual(image, { attributes: { src: 'a' }, inner: '', text: '' });
	assert.equal(last.inner, 'b');
	const nested = elements('<i>a<i/>b</i>', 'i').map(({ inner }) => inner);
	assert.deepEqual(nested, ['a<i/>b', '']);
});

test('the text is what is read: no tag, no comment, single blanks', () => {
	const [{ text }] = elements('<p>\n a <b>&lt;b&gt;</b>\t<!-- <i>c</i> -->\r\n d&nbsp; </p>', 'p');
	assert.equal(text, 'a <b> d');
	assert.equal(elements('<p>a&nbsp;b</p>', 'p')[0].text, 'a\u00a0b');
});

test('a tag that closes nothing is said', () => {
	assert.throws(() => elements('<p>a</p></p>', 'p'), { message: 'A </p> closes nothing' });
});
