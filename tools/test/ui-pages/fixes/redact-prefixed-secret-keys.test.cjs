// tools/test/ui-pages/fixes/redact-prefixed-secret-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Redaction of Prefixed Secret Keys
 * DESCRIPTION:
 * A secret key had to start a word and an underscore is a word character, so the
 * usual spelling of an environment variable or an OAuth field (GITHUB_TOKEN,
 * client_secret) kept its value readable.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadRedactor } = require('../support/redact-page.cjs');

const redact = loadRedactor();

test('a key behind an underscore still names a secret', () => {
	for (const key of ['GITHUB_TOKEN', 'client_secret', 'DB_PASSWORD', 'OPENAI_API_KEY', '_token'])
		assert.equal(redact(`${key}=abcdef123456 next`), `${key}=<secret> next`);
	assert.equal(redact('{"client_secret": "my phrase"}'), '{"client_secret": "<secret>"}');
});

test('a key glued to a letter or a digit, or continued, is another word', () => {
	for (const key of ['mytoken', '2token', 'GITHUB_TOKENS', 'max_tokens', 'token_count'])
		assert.equal(redact(`${key}=abcdef123456`), `${key}=abcdef123456`);
});
