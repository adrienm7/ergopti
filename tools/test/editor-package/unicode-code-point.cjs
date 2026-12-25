// tools/test/editor-package/unicode-code-point.cjs

/**
 * ==============================================================================
 * MODULE: Unicode Names Code Point Query Tests
 * DESCRIPTION:
 * Checks that a code point is read in any letter case, as the words of a query
 * are.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { tableOf, load, found } = require('../lib/editor-mutation-unicode.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('Unicode names code point query tests');

test('U+XXXX and 0xXXXX are read in any case (unicode-code-point-case)', () => {
	const U = load(tableOf({ names: [[0xe9, 'LATIN SMALL LETTER E WITH ACUTE']] }));
	for (const query of ['U+00E9', 'u+00e9', 'u+E9', 'U+e9', '0xE9', '0XE9', '0Xe9'])
		assert.deepEqual(U.search(query), {
			results: [
				{ point: 0xe9, char: 'é', code: 'U+00E9', name: 'LATIN SMALL LETTER E WITH ACUTE' }
			],
			truncated: false
		});
	for (const query of ['u+', 'u+g', 'u+110000', 'u00e9'])
		assert.deepEqual(found(U.search(query)), [], query);
});

run();
