// tools/test/tools-codegen/m-s/sent-secret-limits.test.cjs

/**
 * ==============================================================================
 * MODULE: Sent Secrets Masking Limits Codegen Tests
 * DESCRIPTION:
 * The two mirrors carry the values of the redaction rules, and rules that would
 * switch the masking off or blank ordinary words stop the build.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { REPO } = require('../helpers/script-tree.cjs');

const { renderOutputs } = require(
	path.join(REPO, repoPath('{tools.codegen}'), 'app', 'codegen-sent-secret-limits.cjs')
);

const rules = (changes = {}, placeholder = '<gone>') => ({
	secret_placeholder: placeholder,
	sent_secrets: { min_piece: 7, long_piece: 17, min_whole: 3, max_text: 400, ...changes }
});

test('both mirrors hold the four limits and the placeholder', () => {
	const [lua, ahk] = renderOutputs(rules());
	assert.equal(path.basename(lua.path), 'sent_secret_limits.lua');
	for (const text of ['min_piece = 7', 'long_piece = 17', 'min_whole = 3', 'max_text = 400'])
		assert.ok(lua.content.includes(text), text);
	assert.ok(lua.content.includes('placeholder = "<gone>"'));
	assert.equal(path.basename(ahk.path), 'sent_secret_limits.ahk');
	assert.ok(ahk.content.startsWith('\ufeff; _generated/sent_secret_limits.ahk\n'));
	for (const text of ['"min_piece", 7', '"long_piece", 17', '"min_whole", 3', '"max_text", 400'])
		assert.ok(ahk.content.includes(text), text);
	assert.ok(ahk.content.includes('"placeholder", "<gone>"'));
});

test('rules that cannot mask are refused by name', () => {
	const refused = [
		[{ secret_placeholder: '<gone>' }, /must hold exactly/],
		[rules({ extra: 1 }), /must hold exactly/],
		[rules({ min_piece: 0 }), /min_piece must be a positive whole number/],
		[rules({ max_text: 4.5 }), /max_text must be a positive whole number/],
		[rules({ min_whole: '3' }), /min_whole must be a positive whole number/],
		[rules({ min_whole: 7 }), /min_whole < min_piece/],
		[rules({ long_piece: 7 }), /min_whole < min_piece/],
		[rules({ max_text: 17 }), /min_whole < min_piece/],
		[rules({}, ''), /secret_placeholder must be plain text/],
		[rules({}, 'a"b'), /secret_placeholder must be plain text/]
	];
	for (const [broken, reason] of refused) assert.throws(() => renderOutputs(broken), reason);
});
