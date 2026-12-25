// tools/test/ui-pages/fixes/redact-url-passwords.test.cjs

/**
 * ==============================================================================
 * MODULE: Redaction of URL Passwords
 * DESCRIPTION:
 * The credential of a URL was read as a run of a few punctuation marks, up to the
 * first @. A password holding a $ was not masked at all, and one holding an @
 * kept everything after it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadRedactor } = require('../support/redact-page.cjs');

const redact = loadRedactor();

test('a password with any punctuation or an @ is masked whole', () => {
	for (const password of [
		'p$ss',
		'p@ss',
		'@',
		'a@b@c',
		"it's",
		'(a)&b,c;d',
		'<x>',
		'[y]{z}|^`',
		'été'
	])
		assert.equal(
			redact(`git https://jdoe:${password}@host.test/r.git`),
			'git https://<secret>@host.test/r.git'
		);
	assert.equal(redact('https://jd$oe@host.test'), 'https://<secret>@host.test');
});

test('a token masked first leaves no rest of the password behind', () => {
	assert.equal(
		redact('https://jdoe:ghp_ABCDEFGHIJKLMNOPQRSTUVWX$x@host.test'),
		'https://<secret>@host.test'
	);
});

test('an @ outside the credential and host is not one of a credential', () => {
	for (const text of [
		'https://host.test/a@2',
		'https://host.test?a@2',
		'https://host.test#a@2',
		'https://host.test\\a@2',
		'"https://host.test","a@2"',
		'http://[::1]:8080/a@2',
		'https://@host.test'
	])
		assert.equal(redact(text), text);
	for (const blank of [' ', '\t', '\n', '\v', '\f', '\r'])
		assert.equal(redact(`https://host.test${blank}a@2`), `https://host.test${blank}a@2`);
});
