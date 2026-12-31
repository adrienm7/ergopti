// tools/test/mutation/tools/structure/plan-shared-readers.test.js

/**
 * ==============================================================================
 * MODULE: Which Text Is Relative To The Shared Tree
 * DESCRIPTION:
 * A driver and the shared tree hold folders of the same name. What decides is the
 * code around the text: a resolver of shared paths, a base named for the shared
 * tree, or a list handed to one of those. Everything else is the driver's own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { openPlan, planWorld, table } = worlds;

// The same name in the driver, where it stays, and in the shared tree, which moves it.
const MOVES = {
	'linux/mm/x.json': 'linux/mm/x.json',
	'linux/still.lua': 'linux/still.lua',
	'common/mm/x.json': 'common/aa/data/x.json',
	'common/mm/y.json': 'common/aa/data/y.json',
	'common/pp/a.json': 'common/bb/a.json',
	'common/pp/b.json': 'common/cc/b.json',
	'common/kept/k.json': 'common/kept/k.json',
	'common/lua/tt/p.lua': 'common/aa/engine/p.lua'
};
const open = () => planWorld(MOVES);

/** One test per way of writing the shared path, or of not writing it. */
function readings(title, file, expected, texts) {
	test(title, () => {
		const world = open();
		const wrong = texts.filter((text) => {
			const found = world.rewrites(file, text).some((row) => row.startsWith('path: '));
			return found !== expected;
		});
		assert.deepEqual(wrong, []);
	});
}

const LUA = '~/linux/still.lua';
const JS = '{tools}/zz/x.cjs';

readings('a Lua driver file reads the shared tree', LUA, true, [
	'Paths.shared("mm/x.json")',
	"helpers.shared( 'mm/x.json')",
	'read_shared("mm/x.json")',
	'shared_file("mm/x.json")',
	'SHARED_DIR .. "/mm/x.json"',
	'shared_root() .. "/mm/x.json"',
	'local ORDER = "mm/x.json"\nread_shared(ORDER)',
	'local ORDER = "mm/x.json"\nPaths.shared( ORDER , 1)',
	'paths.shared = function(path)\n\tif path == "mm/x.json" then',
	'paths.shared = function( p )\n\tif p ~= "mm/x.json" then'
]);

readings('a Lua driver file reads its own', LUA, false, [
	'Paths.driver("mm/x.json")',
	'Paths.shared_llm_path("mm/x.json")',
	'read("mm/x.json")',
	'DIR .. "/mm/x.json"',
	'SHARED_DIR, "/mm/x.json"',
	'local ORDER = "mm/x.json"\nread(ORDER)',
	'local ORDER = "mm/x.json"\nread_shared(ORDER_2)',
	'local ORDER = "mm/x.json"\nshared.ORDER(1)',
	'paths.shared = function(path)\n\tif other == "mm/x.json" then',
	'paths.shared_llm = function(path)\n\tif path == "mm/x.json" then',
	'x = path == "mm/x.json"\npaths.shared = function(path)',
	`paths.shared = function(path)\n${' '.repeat(1500)}if path == "mm/x.json" then`
]);

readings('a tool reads the shared tree', JS, true, [
	"shared('mm/x.json')",
	'readShared(`mm/x.json`)',
	"SHARED + '/mm/x.json'",
	"sharedDir + '/mm/x.json'",
	'`${SRC_SHARED}/mm/x.json`',
	"const MENU_REL = 'mm/x.json';\nshared(MENU)",
	"const MENU_REL = 'mm/x.json';\nx(SHARED)",
	"const ORDER = 'mm/x.json';\nreadShared(ORDER)",
	"let ORDER = 'mm/x.json';\nreadShared(ORDER)",
	"read('mm/x.json', SHARED)",
	"read('mm/x.json' , SHARED_DIR )",
	"const SOURCES = ['mm/x.json'];\nSOURCES.map((s) => sharedRel(s))",
	"const SOURCES = [['a'], 'mm/x.json'];\nSOURCES.forEach(s => shared(s))",
	"const SOURCES = [['a', 'mm/x.json']];\nfor (const [name, file] of SOURCES) shared(file)",
	"const SOURCES = ['mm/x.json'];\nSOURCES.filter((s) => path.join(SHARED, s))",
	"const SOURCES = ['mm/x.json'];\nSOURCES.some((s) => resolve(sharedDir, s))",
	"for (const rel of ['a', 'mm/x.json']) {\n\tshared(rel);\n}",
	"for (const rel of ['mm/x.json']) path.resolve(SHARED, rel);",
	"const ONE = ['b'];\nconst SOURCES = ['mm/x.json'];\nSOURCES.map((s) => shared(s))"
]);

readings('a tool names nothing it says nothing of', JS, false, [
	"f('mm/x.json', 1)",
	"driver('mm/x.json')",
	"sharedLlmPath + 'x'; f('mm/none.json')",
	"const MENU = 'mm/x.json';\nshared(OTHER)",
	"const MENU_REL = 'mm/x.json';\nx(1)",
	"read('mm/x.json', DRIVER)",
	"const SOURCES = ['mm/x.json'];\nSOURCES.map((s) => driver(s))",
	"const SOURCES = ['mm/x.json'];\nSOURCES.map((s) => shared(t))",
	"const SOURCES = ['mm/x.json'];\nSOURCES.map(() => shared(t))",
	"const SOURCES = ['mm/x.json'];\nSOURCES.reduce((s) => shared(s))",
	"const SOURCES = ['a'];\nconst OTHERS = ['mm/x.json'];\nSOURCES.map((s) => shared(s))",
	"const OTHERS = ['mm/x.json'];\nconst SOURCES = ['a'];\nSOURCES.map((s) => shared(s))",
	"const SOURCES = ['mm/x.json';\nSOURCES.map((s) => shared(s))",
	"shared(rel);\nfor (const rel of ['mm/x.json']) driver(rel);",
	"for (const rel of ['mm/x.json']) driver(rel);",
	`for (const rel of ['mm/x.json']) {${' '.repeat(400)}shared(rel); }`,
	"for (const rel of ['a']) { shared(rel); }\nf('mm/x.json')",
	"f('mm/x.json');\nfor (const rel of ['a']) { shared(rel); }"
]);

table(test, open, [
	[
		'a folder prefix completed later follows its folder',
		LUA,
		'Paths.shared("mm/" .. name)',
		'shared-prefix: shared("mm/ => shared("aa/data/ (shared; ~/common/mm; now ~/common/aa/data)'
	],
	[
		'in a template too',
		JS,
		'shared(`mm/${name}.json`)',
		'shared-prefix: shared(`mm/ => shared(`aa/data/ (shared; ~/common/mm; now ~/common/aa/data)'
	],
	['a prefix whose folder scatters is left as written', LUA, 'Paths.shared("pp/" .. name)'],
	['a prefix whose folder stays needs nothing', LUA, 'Paths.shared("kept/" .. name)'],
	['a prefix on another resolver is not shared', LUA, 'Paths.driver("mm/" .. name)'],
	['the AI resolver reads another folder', LUA, 'Paths.shared_llm("mm/" .. name)'],
	[
		'a whole folder follows',
		LUA,
		'Paths.shared("mm")',
		'shared-prefix: shared("mm" => shared("aa/data" (shared; ~/common/mm; now ~/common/aa/data)'
	],
	[
		'a whole folder that scatters is refused',
		LUA,
		'Paths.shared("pp")',
		'dir-split: shared("pp" => (split) (shared; ~/common/pp)'
	],
	['but not in a comment', LUA, '-- Paths.shared("pp")'],
	['a whole folder that stays needs nothing', LUA, 'Paths.shared("kept")'],
	[
		'a folder joined to a second piece is not the whole',
		JS,
		"shared('mm', name)",
		"join: shared('mm' => shared('aa', 'data' (~/common/mm; now ~/common/aa/data)"
	],
	[
		'the root itself is the root switch’s',
		LUA,
		'Paths.shared("lua")',
		'shared-root: common/lua => common (~/common/lua)'
	]
]);

test('when no file leaves the old shared root, its name is a folder like any other', () => {
	const world = planWorld({
		'common/lua/tt/p.lua': 'common/lua/tt/p.lua',
		'common/mm/x.json': 'common/aa/x.json'
	});
	assert.deepEqual(world.rewrites(LUA, 'Paths.shared("lua")'), [
		'shared-prefix: shared("lua" => shared("" (shared; ~/common/lua; now ~/common)'
	]);
});

test('a base named for a driver is that driver’s', () => {
	const { foreignBaseBefore } = openPlan({});
	const before = (text) => foreignBaseBefore(text, text.length);
	for (const text of [
		'`${DRIVER_REL}',
		'`${ paths.windows }',
		'x = macos_root .. "',
		"x = LINUX_DIR .. '",
		'x = win .. "',
		'x = ROOT_WIN .. "',
		'x = WIN_DIR .. "'
	])
		assert.equal(before(text), true, text);
	for (const text of [
		'`${ROOT}',
		'x = root .. "',
		'x = window .. "',
		'driver, "',
		`${'driver'} .. "x`,
		''
	])
		assert.equal(before(text), false, text);
	assert.equal(foreignBaseBefore('driver .. "/x" .. y', 11), true);
	assert.equal(
		foreignBaseBefore('root .. "/x" .. driver .. "', 9),
		false,
		'only what stands before'
	);
	assert.equal(before(`\${${'driver'.padStart(60, 'x')}}`), false, 'forty characters at most');
});

test('the forty characters before a text decide, and no more', () => {
	const world = open();
	const read = (file, text) => world.rewrites(file, text).some((row) => row.startsWith('path: '));
	const spaced = (head, length, tail = '') =>
		head + ' '.repeat(length - head.length - tail.length) + tail;
	const { foreignBaseBefore } = world.plan;
	for (const [name, limit, found] of [
		['a call', 40, (n) => read(LUA, `${spaced('shared(', n, '"')}mm/x.json")`)],
		['a driver base', 40, (n) => foreignBaseBefore(spaced('win', n, '.. "'), n)],
		['the base after a text', 200, (n) => read(JS, `f('${spaced("mm/x.json',", n - 7)}SHARED)`)],
		[
			'a stand-in',
			1500,
			(n) => read(LUA, `${spaced('paths.shared = function(p)', n, 'p == "')}mm/x.json"`)
		],
		['a loop', 400, (n) => read(JS, `for (const r of ['mm/x.json'])${spaced('', n, 'shared(r)')}`)]
	])
		assert.deepEqual([found(limit), found(limit + 1)], [true, false], name);
});

test('the same question on the same text is answered once', () => {
	const { remember } = openPlan({});
	const asked = [];
	const read = remember((text) => {
		asked.push(text);
		return asked.length;
	});
	assert.deepEqual(
		[read('a'), read('a'), read('b'), read('a'), read(), read()],
		[1, 1, 2, 3, 4, 4]
	);
	assert.deepEqual(asked, ['a', 'b', 'a', undefined]);
});
