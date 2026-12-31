// tools/test/test-keystats-sql-extraction.cjs

/**
 * ==============================================================================
 * MODULE: Keystats SQL Extraction Test
 * DESCRIPTION:
 * Feeds the census extractor small Lua and AutoHotkey sources and states which
 * statements it reads out of each, on which line, then how a statement is
 * split, normalized, shaped and named.
 *
 * FEATURES & RATIONALE:
 * 1. One case per rule of each language: comments, string forms, escapes and
 *    concatenation spellings.
 * 2. A wrong extraction hides or invents a parity finding, so every case names
 *    the exact text expected.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Census = require('../audit/keystats-sql-census.cjs');

const read = (source, ext) =>
	Census.chains(Census.tokenize(source, ext)).map((c) => [c.line, c.text]);

// A dot at either end of an AutoHotkey file joins texts like any other between spaces.
for (const source of ['. x', 'x .'])
	assert.equal(
		Census.tokenize(source, '.ahk').filter(({ kind }) => kind === 'concat').length,
		1,
		source
	);

/** Each case: what it shows, the source, the chains read from it. */
const LUA = [
	[
		'comments, block and line, hold no statement',
		'--[==[ ]] "SELECT 1" ]==] q = "SELECT 2"\n-- "SELECT 3"\nq = "SELECT 4"',
		[
			[1, 'SELECT 2'],
			[3, 'SELECT 4']
		]
	],
	[
		'an unclosed block comment runs to the end',
		'x = "SELECT 1" --[[ "SELECT 2"',
		[[1, 'SELECT 1']]
	],
	['a comment may end the file', '-- only', []],
	['a parameter may end the file', 'q = "SELECT a " .. x', [[1, 'SELECT a  ? ']]],
	[
		'each spliced value is its own parameter',
		'q = "SELECT " .. a .. b\nr = "SELECT " .. f(a .. "x", ",") .. " END"\n',
		[
			[1, 'SELECT  ?  ? '],
			[2, 'SELECT  ?  END']
		]
	],
	[
		'strings with nothing between them are two statements',
		'q("SELECT 1" "SELECT 2")',
		[
			[1, 'SELECT 1'],
			[1, 'SELECT 2']
		]
	],
	[
		'a lone bracket closes neither a block comment nor a long string',
		'--[[ a] "SELECT 1" ]]\n--[[\n\n]]\nq = [[SELECT a[1] x]]',
		[[5, 'SELECT a[1] x']]
	],
	['single quotes quote too', "q = 'SELECT 1'", [[1, 'SELECT 1']]],
	['an escape may end an unclosed string', 'q = "SELECT 1\\n', [[1, 'SELECT 1\n']]],
	[
		'long strings close at their own level, or at the end of the file',
		's = [==[SELECT ]] a\n]==] t = [[SELECT 2]] u = [[SELECT 3',
		[
			[1, 'SELECT ]] a\n'],
			[2, 'SELECT 2'],
			[2, 'SELECT 3']
		]
	],
	[
		'a backslash escapes, and a quoted string ends with its line',
		's = "SELECT \\"a\\" \\n\\t \\\\ b"\nt = "SELECT unterminated\nu = "SELECT 2\\',
		[
			[1, 'SELECT "a" \n\t \\ b'],
			[2, 'SELECT unterminated'],
			[2, 'SELECT 2\\']
		]
	],
	[
		'a spliced call is one operand, its strings and commas included',
		'q("SELECT " .. f("x", 1) .. " FROM t", 2) r("SELECT a FROM " .. tbl) .. "no"',
		[
			[1, 'SELECT  ?  FROM t'],
			[1, 'SELECT a FROM  ? ']
		]
	],
	[
		'brackets nest, and a comma or a foreign bracket ends the chain',
		'q = "SELECT " .. a[g{1}] .. " x" .. b) y = "DELETE FROM t" .. c, "UPDATE t"',
		[
			[1, 'SELECT  ?  x ? '],
			[1, 'DELETE FROM t ? '],
			[1, 'UPDATE t']
		]
	],
	[
		'a chain continues across lines only through an operator',
		'q = "SELECT a " ..\n "FROM t"\nr = "SELECT b "\n .. "FROM u"\ns = "SELECT c " .. x\n' +
			' .. " FROM v"\nt = "SELECT d"\nfoo("x")\nu = "SELECT e " .. f(\n 1\n) .. " END"',
		[
			[1, 'SELECT a FROM t'],
			[3, 'SELECT b FROM u'],
			[5, 'SELECT c  ?  FROM v'],
			[7, 'SELECT d'],
			[9, 'SELECT e  ?  END']
		]
	],
	[
		'strings side by side are separate statements',
		'v = "SELECT f"\n\n .. "g" w = "SELECT h" x = "SELECT i"',
		[
			[1, 'SELECT fg'],
			[3, 'SELECT h'],
			[3, 'SELECT i']
		]
	],
	[
		'format slots are parameters, and only a chain opening as SQL counts',
		'a = "SELECT %s %d %-5.2f %q %i {1} {12} %x" b = "note: SELECT"',
		[[1, 'SELECT ? ? ? ? ? ? ? %x']]
	],
	['code after a chain is not part of it', 'a = "SELECT 1" + 2 .. "x"', [[1, 'SELECT 1']]],
	['a closing bracket ends a chain', 'a = "SELECT 1" .. }"y"', [[1, 'SELECT 1']]]
];

const AHK = [
	[
		'a semicolon comments after a space or at the start, a block only at a line start',
		'; "SELECT 1"\nx:=1 ;"SELECT 2"\ny:=a;"SELECT 3"\n  /* "SELECT 4"\n*/ z := 1 /* "SELECT 5"\n' +
			'/* "SELECT 6"',
		[
			[3, 'SELECT 3'],
			[5, 'SELECT 5']
		]
	],
	[
		'a value concatenated before a string needs no operator after it',
		'q := "SELECT " . x " FROM t"\n',
		[[1, 'SELECT  ?  FROM t']]
	],
	['a backtick escapes', 's := "SELECT `"a`" `n \\ b"', [[1, 'SELECT "a" \n \\ b']]],
	['a bracket is not a long string', 'a := [["SELECT 1", 2]]', [[1, 'SELECT 1']]],
	['a block comment may close before code', '/* c */"SELECT 1"', [[1, 'SELECT 1']]],
	[
		'a block comment marker after code on its line is code',
		'y := 1\nz/* "SELECT 1"',
		[[2, 'SELECT 1']]
	],
	[
		'a dot spaced on one side only reads a member',
		'a := "SELECT a" .b\nc := "SELECT c". d\n',
		[
			[1, 'SELECT a'],
			[2, 'SELECT c']
		]
	],
	[
		'a dot concatenates between spaces or as .=, and reads a member otherwise',
		'sql := obj.Value . "SELECT no"\nsql := "SELECT a" . b.c . " d"\nsql .= "SELECT e " . f\n' +
			'. " g"\ns := "SELECT z".q . "w"',
		[
			[1, 'SELECT no'],
			[2, 'SELECT a ?  d'],
			[3, 'SELECT e  ?  g'],
			[5, 'SELECT z']
		]
	],
	['a file may end on an operator', 'q := "SELECT a" .', [[1, 'SELECT a']]],
	['a file may open on an operator', '. "SELECT lead"', [[1, 'SELECT lead']]]
];

for (const [ext, cases] of [
	['.lua', LUA],
	['.ahk', AHK]
])
	for (const [what, source, expected] of cases) assert.deepEqual(read(source, ext), expected, what);

assert.deepEqual(
	Census.splitStatements("SELECT ';' FROM t; DELETE FROM u WHERE x IN (';', \";\") ;note; (;);  "),
	["SELECT ';' FROM t", 'DELETE FROM u WHERE x IN (\';\', ";")'],
	'a semicolon in quotes or brackets does not split, and only statements are kept'
);

assert.deepEqual(Census.splitStatements(';SELECT 1'), ['SELECT 1']);
assert.deepEqual(Census.splitStatements('SELECT ";" FROM t;DELETE FROM u'), [
	'SELECT ";" FROM t',
	'DELETE FROM u'
]);

assert.equal(
	Census.normalize('  SELECT  a , SUM( c )  FROM T\n WHERE x = ? ? AND y<?  '),
	// A parameter swallows the space after it, on every driver alike.
	'select a,sum(c)from t where x=?and y<?'
);
assert.equal(Census.normalize('SELECT b? FROM c)?'), 'select b ?from c) ?');

const SHAPES = [
	[
		'SELECT json_quote(app) AS app_json, json_quote(MAX(t.ms)) AS ms_json, c AS total FROM x',
		'select app,max(t.ms),c from x'
	],
	['SELECT json_quote(min(ms)) AS ms_json FROM x', 'select min(ms) from x'],
	['SELECT a FROM t WHERE x=1 AND y=2 GROUP BY a', 'select a from t where ? group by a'],
	['SELECT a FROM t WHERE x=1 ORDER BY a', 'select a from t where ? order by a'],
	['SELECT a FROM t WHERE x=1 LIMIT 1', 'select a from t where ? limit 1'],
	['SELECT a FROM t WHERE x=1', 'select a from t where ?'],
	['SELECT ?, ? FROM t', 'select ?,?from t']
];
for (const [sql, expected] of SHAPES) assert.equal(Census.shape(sql), expected, sql);

const FAMILIES = [
	['INSERT OR REPLACE INTO agg(a) SELECT a FROM raw', 'insert agg'],
	['INSERT INTO ?(a) VALUES(1)', 'insert ?'],
	['UPDATE totals SET n=(SELECT n FROM raw)', 'update totals'],
	['DELETE FROM old WHERE id IN (SELECT id FROM raw)', 'delete old'],
	['CREATE TEMP TABLE IF NOT EXISTS main.t AS SELECT 1 FROM raw', 'create main.t'],
	['CREATE TEMPORARY TRIGGER tr AFTER INSERT ON x BEGIN SELECT 1 FROM raw; END', 'create tr'],
	['DROP INDEX IF EXISTS ix', 'drop ix'],
	['DROP VIEW v', 'drop v'],
	['SELECT a FROM ?', 'select ?'],
	['PRAGMA main.user_version', 'pragma main.user_version'],
	['BEGIN IMMEDIATE', 'begin'],
	['SELECT(1)', 'select']
];
for (const [sql, expected] of FAMILIES) assert.equal(Census.family(sql), expected, sql);

console.log('keystats SQL extraction: ok');
