// packages/features/touch-keyboard/tests/common/unit/emoji_vectors.test.js

/**
 * ==============================================================================
 * MODULE: Shared Emoji Search Vectors
 * DESCRIPTION:
 * Replays emoji_search_vectors.json, which every copy of the emoji search
 * answers, through the search of this package. A case that names this copy in
 * `differs` must still differ, so that the mark goes once the copy agrees.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { searchEmoji } = require('../../../src/node/index.js');
const vectors = require('./emoji_search_vectors.json');

/** The name of this copy in the `differs` marks. */
const COPY = 'npm';

test('the package answers each shared search, or still differs where marked', () => {
	assert.ok(vectors.search.length >= 20);
	for (const { text, most, found, differs } of vectors.search) {
		const answer = searchEmoji(text, most).map(({ emoji }) => emoji);
		if (differs?.[COPY]) {
			assert.ok(
				vectors.decisions.some(({ id }) => id === differs[COPY]),
				`${text}: unknown decision`
			);
			assert.notDeepEqual(answer, found, `${text}: agrees now, remove its mark`);
		} else assert.deepEqual(answer, found, text);
	}
});
