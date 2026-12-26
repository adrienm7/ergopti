// tools/test/tools-codegen/h-l/keystats-queries.test.cjs

/**
 * ==============================================================================
 * MODULE: Keystats Named-Query Codegen Behaviour
 * DESCRIPTION:
 * A query template is the SQL three drivers execute. These tests feed the
 * generator small catalogues and judge what comes out: what it refuses, how each
 * dialect spells a column, and what the generated Lua renderer really returns.
 * ==============================================================================
 */

'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const { sandbox, runLua } = require('../helpers/script-tree-lua.cjs');
const codegen = require('../../../codegen/metrics/codegen-keystats-queries.cjs');

const catalogue = (...lines) => lines.join('\n') + '\n';
const one = (...body) => codegen.parse(catalogue('-- name: a.b', ...body))[0];
const native = (...body) => codegen.render([one(...body)], 'a.b', 'native');

// ===================================
// ===================================
// ======= 1/ Catalogue parsing ======
// ===================================
// ===================================

test('a body is collapsed to one line without touching quoted literals', () => {
	assert.equal(
		native('SELECT   \'a  b\',\t"c   d" ', '    FROM t  ;'),
		'SELECT \'a  b\', "c   d" FROM t ;'
	);
	assert.equal(native("SELECT 'it''s   here';"), "SELECT 'it''s   here';");
	assert.equal(codegen.collapse('  x\n\n y '), 'x y');
});

test('a literal left open is refused', () => {
	assert.throws(() => codegen.collapse("SELECT 'a"), /Unterminated SQL literal/);
	assert.throws(() => codegen.collapse('SELECT "a'), /Unterminated SQL literal/);
});

test('queries keep their order, their documentation and CRLF endings', () => {
	const queries = codegen.parse(
		'-- title of the file\r\nignored prose\r\n\r\n--name:  z.first\r\n-- doc: One.\r\n--doc:Two.\r\n\r\nSELECT 1;\r\n\r\n-- name: a.second_2.x\r\nSELECT 2;   \r\n'
	);
	assert.deepEqual(
		queries.map((q) => [q.name, q.doc]),
		[
			['z.first', ['One.', 'Two.']],
			['a.second_2.x', []]
		]
	);
	assert.equal(codegen.render(queries, 'z.first', 'native'), 'SELECT 1;');
});

test('every malformed catalogue is refused with its line', () => {
	const table = [
		[['-- name: a.b', 'SELECT 1', '-- name: c.d'], /queries\.sql:3: query a\.b is not terminated/],
		[['-- name: plain', 'SELECT 1;'], /:1: invalid query name plain/],
		[['-- name: A.b', 'SELECT 1;'], /invalid query name A\.b/],
		[['-- name: a.b-c', 'SELECT 1;'], /invalid query name a\.b-c/],
		[['-- name: a.', 'SELECT 1;'], /invalid query name a\./],
		[['-- name: a.b', 'SELECT 1;', '-- name: a.b', 'SELECT 2;'], /:3: duplicate query a\.b/],
		[['-- name: a.b', '-- note', 'SELECT 1;'], /:2: comments inside a\.b/],
		[['-- name: a.b', 'SELECT 1', '  -- doc: late', ';'], /:3: comments inside a\.b/],
		[['-- name: a.b', 'SELECT 1', '-- doc: late', ';'], /comments inside a\.b/],
		[['-- name: a.b', 'SELECT 1', '', 'FROM t;'], /:3: blank line inside a\.b/],
		[['-- name: a.b', 'SELECT 1; SELECT 2;'], /a\.b must hold exactly one statement/],
		[['SELECT 1;'], /declares no query/],
		[[''], /declares no query/]
	];
	for (const [lines, reason] of table)
		assert.throws(
			() => codegen.parse(catalogue(...lines)),
			(error) => error instanceof SyntaxError && reason.test(error.message),
			lines.join(' / ')
		);
	// At the end of the file, with no final newline to count as a blank line.
	assert.throws(
		() => codegen.parse('-- name: a.b\nSELECT 1'),
		/queries\.sql: query a\.b is not terminated/
	);
});

test('every malformed placeholder is refused', () => {
	const table = [
		['SELECT {{x;', /a\.b: unterminated placeholder/],
		['SELECT {{Bad}};', /unknown placeholder \{\{Bad\}\}/],
		['SELECT {{two words}};', /unknown placeholder \{\{two words\}\}/],
		['SELECT {{x y}} ;', /unknown placeholder/],
		['SELECT {{s Name}};', /unknown placeholder/],
		['SELECT {{q name}};', /unknown placeholder/],
		['SELECT {{xs name}};', /unknown placeholder/],
		['SELECT {{s name extra}};', /unknown placeholder/],
		['SELECT {{xtext c}};', /unknown placeholder/],
		['SELECT {{text a.b}};', /needs a column name or "EXPR AS name"/],
		['SELECT {{text lower(c)}};', /needs a column name/],
		['SELECT {{text c AS Big}};', /needs a column name/],
		['SELECT {{merge other}};', /\{\{merge other\}\} names no JSON number-map column/],
		['SELECT {{xmerge esrc_json}};', /unknown placeholder/]
	];
	for (const [body, reason] of table) assert.throws(() => one(body), reason, body);
});

test('a name cannot be both a slot and a parameter, nor two kinds of slot', () => {
	assert.throws(() => one('SELECT {{s v}}, {{i v}};'), /a\.b gives the slot v two kinds/);
	assert.throws(() => one('SELECT {{s v}}, {{s? v}};'), /gives the slot v two kinds/);
	assert.throws(() => one('SELECT {{v}}, {{s v}};'), /uses v as a slot and a parameter/);
	assert.throws(() => one('SELECT {{s v}}, {{v}};'), /uses v as a slot and a parameter/);
});

test('parameters and slots are declared once each, in first-use order', () => {
	const query = one('SELECT {{ z }}, {{i n}}, {{a}}, {{z}}, {{i n}}, {{r? m}};');
	assert.deepEqual(query.params, ['z', 'n', 'a', 'm']);
	assert.deepEqual(
		[...query.slots.values()],
		[
			{ name: 'n', kind: 'i', nullable: false },
			{ name: 'm', kind: 'r', nullable: true }
		]
	);
});

test('one text column may recur, two expressions under one name may not', () => {
	const query = one('SELECT {{text c}}, {{text lower(d) AS e}} UNION SELECT {{text c}}, 1;');
	assert.deepEqual(query.texts, ['c', 'e']);
	assert.throws(
		() => one('SELECT {{text x AS c}} UNION SELECT {{text y AS c}};'),
		/names two text columns c/
	);
});

// ===================================
// ===================================
// ======= 2/ Dialects ===============
// ===================================
// ===================================

test('a text column is spelled per dialect', () => {
	const queries = [one('SELECT {{text c}}, {{text lower(d) AS e}}, {{text f AS f}} FROM t;')];
	assert.equal(codegen.render(queries, 'a.b', 'native'), 'SELECT c, lower(d) AS e, f FROM t;');
	assert.equal(
		codegen.render(queries, 'a.b', 'cli_json'),
		'SELECT json_quote(c) AS c_json, json_quote(lower(d)) AS e_json, json_quote(f) AS f_json FROM t;'
	);
	// Adjacent literals are merged, so a template alternates with its holes.
	assert.equal(codegen.template(queries[0], 'native').length, 1);
	assert.throws(() => codegen.template(queries[0], 'duckdb'), /Unknown dialect duckdb/);
});

test('merge expands into the key-by-key sum of the stored and incoming maps', () => {
	for (const column of ['esrc_json', 'e_buckets_json', 'length_buckets_json'])
		assert.equal(
			native(`UPDATE t SET x = {{merge   ${column}}};`),
			"UPDATE t SET x = (SELECT COALESCE('{' || group_concat(json_quote(k) || ':' || v, ',') || '}', '{}') FROM (" +
				`SELECT key AS k, SUM(value) AS v FROM (SELECT key, value FROM json_each(COALESCE(${column}, '{}')) ` +
				`UNION ALL SELECT key, value FROM json_each(COALESCE(excluded.${column}, '{}'))) GROUP BY key));`
		);
});

// ===================================
// ===================================
// ======= 3/ Rendering ==============
// ===================================
// ===================================

const WRITE = () =>
	codegen.parse(catalogue('-- name: w.row', 'V({{s t}},{{i? n}},{{r x}},{{f}});'));
const values = (over) => ({ t: 'a', n: 1, x: 1, f: 'F', ...over });
const write = (over) => codegen.render(WRITE(), 'w.row', 'native', values(over));

test('text is quoted so that no byte can leave or cut the literal', () => {
	assert.equal(write({ t: "a'b'\r\0c" }), "V('a''b'''||char(13)||''||char(0)||'c',1,1,F);");
});

test('an integer slot floors and a nullable slot renders NULL', () => {
	assert.equal(write({ n: 2.9 }), "V('a',2,1,F);");
	assert.equal(write({ n: -2.1 }), "V('a',-3,1,F);");
	assert.equal(write({ n: null }), "V('a',NULL,1,F);");
	assert.equal(write({ n: undefined }), "V('a',NULL,1,F);");
});

test('a real keeps the 17 significant digits of %.17g', () => {
	const table = [
		[0, '0'],
		[-0, '-0'],
		[1, '1'],
		[-2.5, '-2.5'],
		[100, '100'],
		[0.1, '0.10000000000000001'],
		[0.0001, '0.0001'],
		[0.00001, '1.0000000000000001e-05'],
		[1e16, '10000000000000000'],
		[1e17, '1e+17'],
		[1.5e300, '1.5000000000000001e+300'],
		[-2e-9, '-2.0000000000000001e-09'],
		[123456.789, '123456.789']
	];
	for (const [value, expected] of table)
		assert.equal(write({ x: value }), `V('a',1,${expected},F);`, String(value));
});

test('a missing, mistyped or undeclared value is refused', () => {
	const table = [
		[{ t: undefined }, TypeError, /w\.row requires the value t/],
		[{ x: null }, TypeError, /requires the value x/],
		[{ t: 3 }, TypeError, /w\.row: t must be a string/],
		[{ n: '3' }, TypeError, /n must be a finite number/],
		[{ x: NaN }, TypeError, /x must be a finite number/],
		[{ n: Infinity }, TypeError, /n must be a finite number/],
		[{ f: undefined }, TypeError, /requires the string parameter f/],
		[{ f: 1 }, TypeError, /requires the string parameter f/],
		[{ extra: 'x' }, RangeError, /w\.row declares no parameter extra/]
	];
	for (const [over, type, reason] of table)
		assert.throws(
			() => write(over),
			(error) => error instanceof type && reason.test(error.message),
			JSON.stringify(over)
		);
	assert.throws(
		() => codegen.render(WRITE(), 'no.such', 'native'),
		/Unknown keystats query no\.such/
	);
});

// ===================================
// ===================================
// ======= 4/ Generated outputs ======
// ===================================
// ===================================

const DRAFT = catalogue(
	'-- name: w.row',
	'INSERT INTO t VALUES ({{s name}}, {{i? count}}, {{r ratio}}) WHERE {{filter}};',
	'-- name: m.day',
	"SELECT {{text title}}, 'a;' FROM t",
	'WHERE 1=1'
);
const GOOD = DRAFT.replace("'a;'", "'q\"`x'") + ';\n';

test('the generated Lua renders and validates like the generator itself', (t) => {
	const lua = codegen.renderLua(codegen.parse(GOOD));
	for (const interpreter of ['luajit', 'lua5.4']) {
		const out = runLua(
			t,
			lua,
			`
local function fails(...)
	local ok, err = pcall(...)
	assert(not ok, "accepted")
	print((tostring(err):gsub("^.-:%d+: ", "")))
end
local p = { name = "o'k", ratio = 0.1, filter = "a=1" }
print(M.render("w.row", "native", p))
p.count = 7.9
print(M.render("w.row", "cli_json", p))
print(M.render("m.day", "native"))
print(M.render("m.day", "cli_json", {}))
print(table.concat(M.names(), ","))
print(table.concat(M.DIALECTS, ","))
print(table.concat(M.params("w.row"), ","))
print(table.concat(M.text_columns("m.day"), ","), #M.text_columns("w.row"))
for _, s in ipairs(M.slots("w.row")) do print(s.name, s.kind, tostring(s.nullable)) end
fails(M.render, "no.q", "native")
fails(M.render, "m.day", "duckdb")
fails(M.render, "m.day", nil)
fails(M.render, "m.day", "native", 3)
fails(M.render, "m.day", "native", { z = "1" })
fails(M.render, "w.row", "native", { ratio = 1, filter = "" })
fails(M.render, "w.row", "native", { name = 1, ratio = 1, filter = "" })
fails(M.render, "w.row", "native", { name = "", ratio = 0/0, filter = "" })
fails(M.render, "w.row", "native", { name = "", ratio = math.huge, filter = "" })
fails(M.render, "w.row", "native", { name = "", ratio = -math.huge, filter = "" })
fails(M.render, "w.row", "native", { name = "", ratio = "1", filter = "" })
fails(M.render, "w.row", "native", { name = "", ratio = 1 })
fails(M.text_columns, "no.q")
fails(M.params, "no.q")
fails(M.slots, "no.q")
`,
			interpreter
		);
		assert.deepEqual(
			out.trimEnd().split('\n'),
			[
				"INSERT INTO t VALUES ('o''k', NULL, 0.10000000000000001) WHERE a=1;",
				"INSERT INTO t VALUES ('o''k', 7, 0.10000000000000001) WHERE a=1;",
				"SELECT title, 'q\"`x' FROM t WHERE 1=1 ;",
				"SELECT json_quote(title) AS title_json, 'q\"`x' FROM t WHERE 1=1 ;",
				'm.day,w.row',
				'native,cli_json',
				'name,count,ratio,filter',
				'title\t0',
				'name\ts\tfalse',
				'count\ti\ttrue',
				'ratio\tr\tfalse',
				'Unknown keystats query: no.q',
				'Unknown keystats query dialect: duckdb',
				'Unknown keystats query dialect: nil',
				'm.day parameters must be a table',
				'm.day declares no parameter z',
				'w.row requires the value name',
				'w.row: name must be a string',
				'w.row: ratio must be a finite number',
				'w.row: ratio must be a finite number',
				'w.row: ratio must be a finite number',
				'w.row: ratio must be a finite number',
				'w.row requires the string parameter filter',
				'Unknown keystats query: no.q',
				'Unknown keystats query: no.q',
				'Unknown keystats query: no.q'
			],
			interpreter
		);
	}
});

test('the AHK table holds the native template with AHK escapes', () => {
	const ahk = codegen.renderAhk(
		codegen.parse(
			catalogue(
				'-- name: z.q',
				"SELECT {{text c}}, '\"`' {{s a}} {{s? b}} {{p}} ",
				', 2 ;',
				'-- name: a.q',
				'SELECT 1;'
			)
		)
	);
	assert.ok(
		ahk.includes(
			'\t\t"z.q", [\n' +
				'\t\t\t["literal", "SELECT c, \'`"``\' "],\n' +
				'\t\t\t["slot", "a", "s"],\n' +
				'\t\t\t["literal", " "],\n' +
				'\t\t\t["slot", "b", "s?"],\n' +
				'\t\t\t["literal", " "],\n' +
				'\t\t\t["param", "p"],\n' +
				'\t\t\t["literal", " , 2 `;"]\n' +
				'\t\t],\n' +
				'\t\t"a.q", [\n' +
				'\t\t\t["literal", "SELECT 1`;"]\n' +
				'\t\t]\n' +
				'\t)\n'
		),
		ahk
	);
});

test('main compiles the catalogue of the chosen root into both drivers', (t) => {
	const box = sandbox(t, ['metrics/codegen-keystats-queries.cjs'], { [codegen.SOURCE]: GOOD });
	codegen.main(box.root);
	const queries = codegen.parse(GOOD);
	assert.equal(box.read(codegen.LUA_OUTPUT), codegen.renderLua(queries));
	// AutoHotkey reads a file without a BOM in the ANSI code page.
	assert.equal(box.read(codegen.AHK_OUTPUT), '\uFEFF' + codegen.renderAhk(queries));
});

test('running the file regenerates its own tree, and writes nothing on a bad catalogue', (t) => {
	const script = 'metrics/codegen-keystats-queries.cjs';
	const good = sandbox(t, [script], { [codegen.SOURCE]: GOOD });
	assert.equal(good.run(script).status, 0);
	assert.ok(good.exists(codegen.LUA_OUTPUT) && good.exists(codegen.AHK_OUTPUT));
	const bad = sandbox(t, [script], { [codegen.SOURCE]: 'nothing\n' });
	const result = bad.run(script);
	assert.notEqual(result.status, 0);
	assert.match(result.stderr, /declares no query/);
	assert.equal(bad.exists(codegen.LUA_OUTPUT), false);
});
