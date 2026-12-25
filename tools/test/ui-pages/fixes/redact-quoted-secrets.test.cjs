// tools/test/ui-pages/fixes/redact-quoted-secrets.test.cjs

/**
 * ==============================================================================
 * MODULE: Redaction of Quoted Secrets
 * DESCRIPTION:
 * A quoted secret ended at its first space, comma or parenthesis, like an
 * unquoted one: password="my long phrase" was published whole, because "my" is
 * too short to be masked, and a longer first word left the others readable.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadRedactor } = require('../support/redact-page.cjs');

const redact = loadRedactor();

test('a quoted secret is masked up to its closing quote', () => {
	assert.equal(redact('password="my long phrase" user=x'), 'password="<secret>" user=x');
	assert.equal(redact("secret: 'correct horse, battery; staple'"), "secret: '<secret>'");
	assert.equal(redact('{"token": "a (b) & c}d", "n": 1}'), '{"token": "<secret>", "n": 1}');
});

test('the other quote and an escaped quote belong to the secret', () => {
	assert.equal(redact(`password="it's a phrase" x`), 'password="<secret>" x');
	assert.equal(
		redact('{"password": "my \\"best\\" phrase", "n": 1}'),
		'{"password": "<secret>", "n": 1}'
	);
	assert.equal(
		redact('{"password": "ends with \\\\", "n": 1}'),
		'{"password": "<secret>", "n": 1}'
	);
});

test('a quote that never closes masks the rest of its line only', () => {
	assert.equal(redact('password="my long phrase'), 'password="<secret>');
	assert.equal(redact('password="my long phrase\nnext'), 'password="<secret>\nnext');
	assert.equal(redact('password="my long phrase\\\r\nnext'), 'password="<secret>\r\nnext');
	assert.equal(redact('password="my long phrase\\'), 'password="<secret>');
});

test('a short or empty quoted value and an unquoted value keep their rules', () => {
	assert.equal(redact('token="a b c" x'), 'token="a b c" x');
	assert.equal(redact('token="a b cd" x'), 'token="<secret>" x');
	assert.equal(redact('token="" and "some other text"'), 'token="" and "some other text"');
	assert.equal(redact('token=abcdef some text'), 'token=<secret> some text');
});
