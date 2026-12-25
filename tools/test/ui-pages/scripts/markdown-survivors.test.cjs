// tools/test/ui-pages/scripts/markdown-survivors.test.cjs

/**
 * ==============================================================================
 * MODULE: Markdown Render Passes and Lazy Lines
 * DESCRIPTION:
 * Pins how many times the shared renderer builds a body, seen through the
 * caller's allow() predicate, and that a lazy line of a deeply indented list
 * item is read without its indentation.
 *
 * FEATURES & RATIONALE:
 * 1. The second pass of topLevel exists only for headings: a body without one
 *    must not ask the link policy twice.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const { render } = require('../support/markdown-outline.cjs');

/**
 * Renders a source and counts the calls to the link policy.
 * @param {string} source
 * @param {object} [options] Renderer options besides allow and open.
 * @returns {number}
 */
function asked(source, options = {}) {
	let calls = 0;
	render(source, { ...options, allow: () => ++calls > 0, open() {} });
	return calls;
}

assert.equal(asked('[a](https://a.example)'), 1);
assert.equal(asked('[a](https://a.example)', { topLevel: 2 }), 1, 'no heading, one pass');
assert.equal(asked('# t\n\n[a](https://a.example)', { topLevel: 2 }), 2, 'headings, two passes');

assert.equal(
	render('    - <details>\n    <summary>S</summary>\n      </details>'),
	'ul(li(details(summary("S"))))'
);

console.log('[OK] markdown render passes and lazy lines');
