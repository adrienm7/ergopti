// tools/test/tools-codegen/fixes/keystats-trailing-comment.test.cjs

/**
 * ==============================================================================
 * MODULE: Keystats Trailing Comment Regression
 * DESCRIPTION:
 * A `--` comment after SQL on a body line was accepted: the body is folded to
 * one line, so the comment swallowed everything that followed it.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const codegen = require('../../../codegen/metrics/codegen-keystats-queries.cjs');

const parse = (...body) => codegen.parse(['-- name: a.b', ...body, ''].join('\n'));

test('a comment after SQL on a body line is refused (keystats-trailing-comment)', () => {
	for (const body of [
		['SELECT a -- the key', 'FROM t;'],
		['SELECT a', 'FROM t -- all of it', 'WHERE a > 0;'],
		['SELECT a--x', ';'],
		["SELECT 'x' -- it's", 'FROM t;'],
		['SELECT a /* why */', 'FROM t;']
	])
		assert.throws(() => parse(...body), /comments inside a\.b/, body.join(' / '));
});

test('a comment marker inside a literal is SQL text (keystats-trailing-comment)', () => {
	for (const [body, sql] of [
		[['SELECT \'--x /*y*/\', "a--b" FROM t;'], 'SELECT \'--x /*y*/\', "a--b" FROM t;'],
		[["SELECT 'it''s -- here';"], "SELECT 'it''s -- here';"],
		[["SELECT 'one", "-- two';"], "SELECT 'one\n-- two';"],
		[['SELECT a - -1, 4 / -2;'], 'SELECT a - -1, 4 / -2;']
	])
		assert.equal(codegen.render(parse(...body), 'a.b', 'native'), sql);
});
