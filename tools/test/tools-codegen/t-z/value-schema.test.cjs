// tools/test/tools-codegen/t-z/value-schema.test.cjs

/**
 * ==============================================================================
 * MODULE: User Value Schema Codegen Behaviour
 * DESCRIPTION:
 * One schema becomes an AHK function, a Lua table and a browser script. These
 * tests render fixture schemas in a throwaway tree, execute the Lua and browser
 * results, and check each refusal of a value a target language cannot spell.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { sandbox, runLua } = require('../helpers/script-tree-lua.cjs');

const SCRIPT = 'settings/codegen-value-schema.cjs';
const DATA = `${repoPath('{ergoptia.shared}')}/settings/data/value_schema`;
const SOURCE = `${DATA}/value_schema.json`;
const CHECK = `${DATA}/value_check.js`;
const AHK = `${repoPath('{ergoptia.windows}')}/_generated/value_schema.ahk`;
const LUA = `${repoPath('{ergoptia.shared}')}/settings/_generated/value_schema_data.lua`;
const BROWSER = `${repoPath('{lab.ui}')}/_generated/value_check.js`;

const CHECK_SOURCE = [
	'// common/settings/data/value_schema/value_check.js',
	"'use strict';",
	'',
	'/** Doubles. */',
	'function double(v) { return v * 2; }',
	'const LIMIT = 9;',
	'export {',
	'\tdouble,',
	'\tLIMIT,',
	'};',
	''
].join('\n');

const SCHEMA = {
	version: 3,
	settings: {
		'z.last': { kind: 'text', default: 'a"b`c', default_from: 'x.toml', max_from: 'y.json' },
		'tap.keys.*.delay': {
			kind: 'number',
			default: -1.5,
			allow_empty: true,
			enum: ['on', 2],
			nested: { b: 1, a: [] }
		},
		'a.first': { kind: 'text', allow_empty: false }
	}
};

const tree = (t, schema, check = CHECK_SOURCE) =>
	sandbox(t, [SCRIPT], {
		[SOURCE]: typeof schema === 'string' ? schema : JSON.stringify(schema),
		[CHECK]: check,
		// The generator expects the engine and page folders of a checkout.
		[`${repoPath('{ergoptia.shared}')}/settings/engine/.keep`]: '',
		[`${repoPath('{lab.ui}')}/.keep`]: ''
	});
const generator = (t, schema, check) => tree(t, schema, check).require(SCRIPT);

// ===================================
// ===================================
// ======= 1/ Windows output =========
// ===================================
// ===================================

test('AHK gets sorted Maps, escaped strings, flags as 1 and 0, no provenance', (t) => {
	const ahk = generator(t, SCHEMA).render();
	assert.ok(ahk.startsWith('\uFEFF; _generated/value_schema.ahk\n'));
	assert.ok(
		ahk.includes(
			[
				'\tData := Map("version", 3, "settings", Map(',
				'\t\t"a.first", Map(',
				'\t\t\t"kind", "text",',
				'\t\t\t"allow_empty", 0),',
				'\t\t"tap.keys.*.delay", Map(',
				'\t\t\t"kind", "number",',
				'\t\t\t"default", -1.5,',
				'\t\t\t"allow_empty", 1,',
				'\t\t\t"enum", ["on", 2],',
				'\t\t\t"nested", Map(',
				'\t\t\t\t"b", 1,',
				'\t\t\t\t"a", [])),',
				'\t\t"z.last", Map(',
				'\t\t\t"kind", "text",',
				'\t\t\t"default", "a`"b``c")))',
				'\treturn Data'
			].join('\n')
		),
		ahk
	);
});

test('a value a target cannot spell is refused with its path', (t) => {
	const table = [
		[
			'render',
			'{"version":1,"settings":{"k":{"enum":[true]}}}',
			/settings\.k\.enum\[0\]: a boolean has no AHK spelling/
		],
		[
			'render',
			'{"version":1,"settings":{"k":{"default":false}}}',
			/settings\.k\.default: a boolean/
		],
		[
			'render',
			'{"version":1,"settings":{"k":{"max":1e999}}}',
			/settings\.k\.max is not a finite number/
		],
		[
			'render',
			'{"version":1,"settings":{"k":{"default":null}}}',
			/settings\.k\.default has no AHK spelling/
		],
		[
			'renderLua',
			'{"version":1,"settings":{"k":{"max":-1e999}}}',
			/settings\.k\.max is not a finite number/
		],
		[
			'renderLua',
			'{"version":1,"settings":{"k":{"a":[null]}}}',
			/settings\.k\.a\[0\] has no Lua spelling/
		],
		[
			'renderLua',
			'{"version":1,"settings":{"a.b":{},"a_b":{}}}',
			/a_b and a\.b share the constant A_B/
		],
		[
			'renderBrowser',
			'{"version":1,"settings":{"a.*":{},"a.any":{}}}',
			/a\.any and a\.\* share the constant A_ANY/
		]
	];
	for (const [method, schema, reason] of table)
		assert.throws(() => generator(t, schema)[method](), reason, schema);
});

// ===================================
// ===================================
// ======= 2/ Lua and browser ========
// ===================================
// ===================================

test('the Lua table carries the schema, its key constants and no provenance', (t) => {
	const lua = generator(t, SCHEMA).renderLua();
	const out = runLua(
		t,
		lua,
		`
local s = M.settings["tap.keys.*.delay"]
print(M.version, M.keys.TAP_KEYS_ANY_DELAY, M.keys.A_FIRST, M.keys.Z_LAST)
print(s.kind, s.default, s.allow_empty, s.enum[1], s.enum[2], s.nested.b, #s.nested.a)
local z = M.settings["z.last"]
print(z.default, z.default_from, z.max_from, M.settings["a.first"].allow_empty)
`
	);
	assert.deepEqual(out.trimEnd().split('\n'), [
		'3\ttap.keys.*.delay\ta.first\tz.last',
		'number\t-1.5\ttrue\ton\t2\t1\t0',
		'a"b`c\tnil\tnil\tfalse'
	]);
	// Sorted keys keep the committed file stable whatever the JSON order.
	assert.ok(lua.indexOf('["a.first"] = {') < lua.indexOf('["tap.keys.*.delay"] = {'));
});

test('the browser script runs as a classic script and freezes the check API', (t) => {
	const script = generator(t, SCHEMA).renderBrowser();
	assert.equal(script.split('\n')[0], '// common/ui/_generated/value_check.js');
	assert.ok(!script.includes('// common/settings/data/value_schema/value_check.js\n'));
	assert.equal(script.match(/'use strict';/g).length, 1);
	const window = {};
	vm.runInNewContext(script, { window });
	const api = window.ErgoptiValueCheck;
	assert.deepEqual(Object.keys(api), ['double', 'LIMIT', 'SCHEMA', 'KEY']);
	assert.ok(Object.isFrozen(api));
	assert.equal(api.double(api.LIMIT), 18);
	assert.equal(api.SCHEMA.settings['z.last'].default, 'a"b`c');
	assert.equal(api.SCHEMA.settings['z.last'].default_from, undefined);
	assert.equal(api.KEY.TAP_KEYS_ANY_DELAY, 'tap.keys.*.delay');
});

test('a check source without its export list is refused', (t) => {
	const module = generator(t, SCHEMA, 'function x() {}\n');
	assert.throws(() => module.renderBrowser(), /lost its export list/);
});

// ===================================
// ===================================
// ======= 3/ Command line ===========
// ===================================
// ===================================

test('running the file writes the three renders and says where', (t) => {
	const box = tree(t, SCHEMA);
	const result = box.run(SCRIPT);
	assert.equal(result.status, 0, result.stderr);
	const module = box.require(SCRIPT);
	assert.equal(box.read(AHK), module.render());
	assert.equal(box.read(LUA), module.renderLua());
	assert.equal(box.read(BROWSER), module.renderBrowser());
	assert.deepEqual(result.stdout.trimEnd().split('\n'), [
		`  wrote ${AHK}`,
		`  wrote ${LUA}`,
		`  wrote ${BROWSER}`
	]);
	assert.deepEqual(
		[module.OUTPUT, module.LUA_OUTPUT, module.BROWSER_OUTPUT],
		[AHK, LUA, BROWSER].map((rel) => box.abs(rel))
	);
});

test('requiring the file writes nothing', (t) => {
	const box = tree(t, SCHEMA);
	box.require(SCRIPT);
	assert.equal(box.exists(AHK), false);
});
