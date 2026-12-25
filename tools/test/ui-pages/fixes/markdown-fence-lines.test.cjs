// tools/test/ui-pages/fixes/markdown-fence-lines.test.cjs

/**
 * ==============================================================================
 * MODULE: Markdown Fence Lines
 * DESCRIPTION:
 * Any line starting with three backticks opened a fenced block, and any line
 * starting with the opening run closed it. A line such as ```a``` text swallowed
 * the rest of the release notes as code, and a ```js line quoted in a block
 * ended it early. As in CommonMark, the info string of a backtick fence holds
 * no backtick, and a closing fence holds nothing but its run.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadMarkdown } = require('../support/markdown-page.cjs');

const render = loadMarkdown();

const FOLD = (inner) => `<details>\n<summary>S</summary>\n\n${inner}\n</details>\nafter`;

test('a line of inline code in three backticks opens no fence', () => {
	assert.equal(render('```a``` text\n\nafter'), '<p><code>a</code> text</p><p>after</p>');
	assert.equal(render('before\n```a``` text'), '<p>before<br></br><code>a</code> text</p>');
	assert.equal(
		render(FOLD('```a``` text')),
		'<details><summary>S</summary><p><code>a</code> text</p></details><p>after</p>'
	);
});

test('a fence with an info string stays open past a line with one', () => {
	const code = '```md\n```js\nx\n```\nafter';
	assert.equal(render(code), '<pre><code>```js\nx</code></pre><p>after</p>');
	assert.equal(
		render(FOLD('```md\n```js\n</details>\n```')),
		'<details><summary>S</summary><pre><code>```js\n</details></code></pre></details><p>after</p>'
	);
});

test('a closing fence is a run at least as long, of the same character', () => {
	assert.equal(render('```\na\n`````  \nafter'), '<pre><code>a</code></pre><p>after</p>');
	assert.equal(render('````\n```\na\n````\nafter'), '<pre><code>```\na</code></pre><p>after</p>');
	assert.equal(render('~~~\n```\n~~~~\nafter'), '<pre><code>```</code></pre><p>after</p>');
	assert.equal(
		render('```\n```~\n~~~\n```\nafter'),
		'<pre><code>```~\n~~~</code></pre><p>after</p>'
	);
});

test('a tilde fence may hold backticks in its info string', () => {
	assert.equal(render('~~~ a`b\nx\n~~~\nafter'), '<pre><code>x</code></pre><p>after</p>');
});

test('a fence that never closes runs to the end', () => {
	assert.equal(render('```\na\n```js'), '<pre><code>a\n```js</code></pre>');
});
