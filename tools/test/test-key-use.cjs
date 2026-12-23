// tools/test/test-key-use.cjs

/**
 * ==============================================================================
 * MODULE: Key Use Test
 * DESCRIPTION:
 * Holds key-use.cjs to counts worked out by hand on a three-key layout.
 *
 * ROOT CAUSE ENCODED:
 * A letter's share of a text is not its key's share of the presses: a capital
 * also presses Shift and an accent its dead key. A count that forgot either, or
 * dropped in silence a character the layout cannot type, would give every
 * article a wrong ranking with nothing to show it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { keyUse } = require('../lib/key-use.cjs');

{
	const layout = {
		rows: {
			KeyE: ['e', 'E', null, null],
			Quote: ["'", null, null, null],
			BracketLeft: [{ dead: 'circumflex' }, null, null, null]
		},
		dead: { circumflex: { terminator: '^', compose: { e: 'ê' } } }
	};
	// e: 1 press; E: 2; ê: 2; ’: 1; ß: none. Ten presses in all, half the characters twice.
	const { shares, top, missing } = keyUse(layout, { e: 3, E: 1, ê: 2, '\u2019': 1, ß: 3 });
	assert.deepEqual(
		Object.fromEntries(Object.entries(shares).map(([key, share]) => [key, Math.round(share)])),
		{ KeyE: 60, Shift: 10, BracketLeft: 20, Quote: 10 }
	);
	assert.equal(Math.round(top), 100);
	assert.equal(Math.round(missing), 30);
	assert.throws(() => keyUse(layout, { ß: 1 }), /types none/);
}

console.log('key use: Shift, dead keys, curly apostrophes and missing characters are counted');
