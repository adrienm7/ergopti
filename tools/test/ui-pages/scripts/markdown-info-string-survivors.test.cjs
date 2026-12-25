// tools/test/ui-pages/scripts/markdown-info-string-survivors.test.cjs

/**
 * ==============================================================================
 * MODULE: Markdown Backtick Fence Info Strings
 * DESCRIPTION:
 * Pins that a backtick anywhere after the opening run, not only right behind it,
 * keeps a line from opening a fenced block.
 *
 * FEATURES & RATIONALE:
 * 1. The line below the candidate fence shows the difference: a fence would
 *    swallow it as code.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const { render } = require('../support/markdown-outline.cjs');

const lateBacktick = render('```js a`b\n\nafter');
assert.ok(!lateBacktick.includes('pre('), lateBacktick);
assert.ok(lateBacktick.endsWith('p("after")'), lateBacktick);

assert.ok(
	render('```js ab\n\nafter').startsWith('pre('),
	'an info string without one opens a fence'
);

console.log('[OK] markdown backtick fence info strings');
