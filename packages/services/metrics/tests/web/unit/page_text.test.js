// packages/services/metrics/tests/web/unit/page_text.test.js

/**
 * The page text of the web recorder: what an erase takes back across the cuts
 * a pause made, and which segments the analyser's counter is given.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createPageText } from '../../../src/web/page_text.js';

const tables = () => ({ chars: {}, bigrams: {}, trigrams: {} });

const page = () => {
	const counted = [];
	const text = createPageText((segment) => {
		counted.push(segment);
		return { ...tables(), breaks: tables() };
	});
	return { text, counted };
};

test('an erase takes what is there and says how much', () => {
	const { text } = page();
	text.append('ab');
	text.cut();
	text.append('c');
	assert.equal(text.erase(2), 2);
	assert.equal(text.text(), 'a');
	assert.equal(text.erase(5), 1);
	assert.equal(text.text(), '');
});

test('each segment a cut made is counted alone, one character included', () => {
	const { text, counted } = page();
	text.ngrams();
	text.append('a');
	text.cut();
	text.cut();
	text.append('b');
	text.ngrams();
	assert.deepEqual(counted, ['a', 'b']);
});
