// packages/layout/keyviz/tests/common/unit/mutation_keylayout_scan.test.js

/**
 * ==============================================================================
 * MODULE: Keylayout Scan Tests
 * DESCRIPTION:
 * The reader's edges: an empty comment closes where it stands, and a malformed
 * tag is reported on its own line.
 * ==============================================================================
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { readKeylayout } from '../../../src/common/keylayout.js';

const FIXTURE = fs.readFileSync(
	new URL('./fixtures/azerty_mini.keylayout', import.meta.url),
	'utf8'
);

test('an empty comment hides nothing that follows it', () => {
	const text = FIXTURE.replace(/<keyboard [^>]*>/, (tag) => `<!---->${tag}<!-- -->`);
	assert.notEqual(text, FIXTURE);
	assert.equal(readKeylayout(text).name, readKeylayout(FIXTURE).name);
});

test('a malformed tag is reported on its line, a blank first line counted', () => {
	assert.throws(
		() => readKeylayout('\n\n<key =>'),
		(error) => error.code === 'keylayout_malformed_tag' && error.message.includes('line 3')
	);
});
