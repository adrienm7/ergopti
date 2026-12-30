// tools/test/mutation/tools/structure/plan-lua-names.test.js

/**
 * ==============================================================================
 * MODULE: The Lua Names A Lua File Spells
 * DESCRIPTION:
 * A module that moves changes its name in every file that loads it. A dotted name
 * is a module wherever it is quoted; one word is a module only where the code
 * loads it, since it is as often a file type, a setting or a slot.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { planWorld, table } = worlds;

const MOVES = {
	'linux/oo/a.lua': 'linux/nn/a.lua',
	'linux/oo/b.lua': 'linux/nn/b.lua',
	'linux/oo/init.lua': 'linux/nn/init.lua',
	'linux/pp/init.lua': 'linux/qq.lua',
	'linux/oo/gone.lua': null,
	'linux/word.lua': 'linux/nn/word.lua',
	'linux/other.lua': 'linux/nn/other.lua',
	'linux/dropped.lua': null,
	'linux/plain.lua': 'linux/plain.lua',
	'linux/still/s.lua': 'linux/still/s.lua',
	'linux/llm/profile.lua': 'linux/ai/profile.lua',
	'linux/both/x.lua': 'linux/own/x.lua',
	'macos/oo/a.lua': 'macos/mm/a.lua',
	'macos/only/x.lua': 'macos/mm/x.lua',
	'_shared/lua/text/x.lua': '_shared/core/text/x.lua',
	'_shared/lua/both/x.lua': '_shared/core/both/x.lua',
	'_shared/lua/json.lua': '_shared/core/json.lua',
	'_shared/lua/still/p.lua': '_shared/still/p.lua'
};
const open = () => planWorld(MOVES);
const LUA = '~/linux/still/s.lua';
const SHARED = '~/_shared/zz/z.lua';

table(test, open, [
	[
		'a dotted name is a module wherever it is quoted',
		LUA,
		'x = "oo.a"',
		'lua-module: oo.a => nn.a (~/linux/oo/a.lua)'
	],
	['in single quotes too', LUA, "x = 'oo.a'", 'lua-module: oo.a => nn.a (~/linux/oo/a.lua)'],
	['a name without quotes is code', LUA, 'x = oo.a'],
	['a module that stays keeps its name', LUA, 'x = "still.s"'],
	[
		'a shared module',
		LUA,
		'x = "text.x"',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua)'
	],
	[
		'the driver answers before the shared tree',
		LUA,
		'x = "both.x"',
		'lua-module: both.x => own.x (~/linux/both/x.lua)'
	],
	['another driver does not answer', LUA, 'x = "only.x"'],
	[
		'a shared file loads the shared module first',
		SHARED,
		'x = "both.x"',
		'lua-module: both.x => core.both.x (~/_shared/lua/both/x.lua)'
	],
	[
		'then the one of either driver',
		SHARED,
		'x = "only.x"',
		'lua-module: only.x => mm.x (~/macos/only/x.lua)'
	],
	['whichever it is', SHARED, 'x = "oo.b"', 'lua-module: oo.b => nn.b (~/linux/oo/b.lua)'],
	[
		'a tool’s Lua file loads the shared ones whatever it names',
		'{tools}/zz/z.lua',
		'x = "text.x"',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua)'
	],
	[
		'a tool’s Lua file loads those of the driver it names',
		'{tools}/zz/macos.lua',
		'x = "oo.a"',
		'lua-module: oo.a => mm.a (~/macos/oo/a.lua)'
	],
	['and none of a driver it does not', '{tools}/zz/z.lua', 'x = "only.x"'],
	[
		'a folder module by its name',
		LUA,
		'x = require("oo")',
		'lua-module: oo => nn (~/linux/oo/init.lua; read as a load)'
	],
	['or by its file', LUA, 'x = "oo.init"', 'lua-module: oo.init => nn.init (~/linux/oo/init.lua)'],
	[
		'which it loses when it becomes a file',
		LUA,
		'x = "pp.init"',
		'lua-module: pp.init => qq (~/linux/pp/init.lua)'
	],
	[
		'a retired module is named as such',
		LUA,
		'x = "oo.gone"',
		'lua-module: oo.gone => (retired) (~/linux/oo/gone.lua)'
	],
	['a setting of the same name is a setting', LUA, 'x = "llm.profile"'],
	[
		'except where it is loaded',
		LUA,
		'x = require("llm.profile")',
		'lua-module: llm.profile => ai.profile (~/linux/llm/profile.lua; read as a load)'
	],
	['one word is no module', LUA, 'x = "word"'],
	['a name longer than a module is another', LUA, 'x = "oo.a.b"']
]);

/** Which of the texts loads the module `word`. */
function loads(title, expected, texts, name = 'word') {
	test(title, () => {
		const world = open();
		const wrong = texts.filter(
			(text) =>
				world
					.rewrites(LUA, text)
					.some((row) => row.startsWith(`lua-module: ${name} => nn.${name} `)) !== expected
		);
		assert.deepEqual(wrong, []);
	});
}

loads('one word is a module where the code loads it', true, [
	'require("word")',
	'require "word"',
	"require'word'",
	'require( "word" )',
	'pcall(require, "word")',
	'package.loaded["word"] = nil',
	"package.preload[ 'word' ]",
	'require_module("word")',
	'fresh_require("word")',
	'load_module("word")',
	'fresh_module("word")',
	'load_with_stubs("word")',
	'fresh_with_stubs("word")',
	'helpers.load_module("word")',
	'rawget(package.loaded, "word")',
	'rawget(package.preload , "word")',
	'package.searchpath("word", p)'
]);

loads('and nowhere else', false, [
	'f("word")',
	'requires("word")',
	'require_("other", "word")',
	'loaded["word"]',
	'pcall(f, "word")',
	'rawget(t, "word")',
	't["word"] = 1',
	't.word = 1',
	'require("words")',
	`require(${' '.repeat(80)}"word")`
]);

loads('a name given to package.loaded loads what it is asked', true, [
	'local Modules = package.loaded\nrawget(Modules, "word")',
	'local Modules = package.loaded\nModules["word"] = nil',
	'local cache, saved = package.loaded, {}\ncache["word"] = nil',
	'local saved, cache = {}, package.loaded\ncache [ "word" ] = nil',
	'local a = package.loaded\nlocal b = package.loaded\na["word"] = b["x"]',
	'local a = package.loaded\nlocal b = package.loaded\nb["word"] = a["x"]'
]);

loads('another table does not', false, [
	'local Modules = package.path\nModules["word"] = nil',
	'local saved, cache = package.loaded, {}\ncache["word"] = nil',
	'local Modules = package.loaded_x\nOthers["word"] = nil',
	'local Modules = package.loaded\nModules2["word"] = nil',
	'local Modules = package.loaded\nrawget(Others, "word")',
	'local a, b = package.loaded\nb["word"] = 1'
]);

loads('a function that only hands its parameter to require loads it', true, [
	'local function load(name)\n\treturn require(name)\nend\nload("word")',
	'local function load(name)\n\tlocal ok, m = pcall(require, name)\nend\nload( "word")',
	'local function load( name ) return require( name ) end\nx = 1\nload("word")',
	'local function load(name)\n\ta()\n\tb()\n\treturn require(name)\nend\nload("word")',
	'local function one(n)\n\treturn require(n)\nend\nlocal function two(n)\n\treturn require(n)\nend\none("word") two("x")',
	'local function one(n)\n\treturn require(n)\nend\nlocal function two(n)\n\treturn require(n)\nend\ntwo("word")'
]);

loads('another function does not', false, [
	'local function load(name)\n\treturn require(other)\nend\nload("word")',
	'local function load(name)\n\treturn f(name)\nend\nload("word")',
	'local function load(name)\n\treturn require(name)\nend\nother("word")',
	'local function load(name, x)\n\treturn require(name)\nend\nload("word")',
	'local function load(name)\n\ta()\n\tb()\n\tc()\n\treturn require(name)\nend\nload("word")',
	'local function load(name)\n\treturn require(name)\nend\nupload("word")'
]);

loads('a key beside dotted module names is a module name', true, [
	'{ ["oo.a"] = 1, ["word"] = 2 }',
	"{ ['word'] = 2, ['oo.a'] = 1 }",
	'{ [ "word" ] = 2, [ "a.b.c" ] = 1 }'
]);

loads('a key beside anything else is a key', false, [
	'{ ["oo-a"] = 1, ["word"] = 2 }',
	'{ ["Oo.a"] = 1, ["word"] = 2 }',
	'{ "oo.a", ["word"] = 2 }',
	'{ ["oo.a"] = 1, x = t["word"] }',
	'{ ["oo.a"] = 1, f("word") }',
	'{ ["oo.a"] = 1 }\nt[x .. "word"] = 2'
]);

loads('a name compared with the module a stand-in is asked is one', true, [
	'require = function(name)\n\tif name == "word" then',
	'env.require = function( n )\n\tif n ~= "word" then',
	'for key in pairs(package.loaded) do if key ~= "word" then',
	'for key, value in next, package.loaded do if key == "word" then',
	'for i, key in ipairs(package.loaded) do if i == "word" then'
]);

loads('a name compared with anything else is not', false, [
	'require = function(name)\n\tif other == "word" then',
	'require = function(name)\n\tif name < "word" then',
	'other = function(name)\n\tif name == "word" then',
	'if name == "word" then x() end\nrequire = function(name)',
	'for key in pairs(t) do if key ~= "word" then',
	'for key in pairs(package.loaded) do if value ~= "word" then'
]);

test('each window of the code around a name ends where it says', () => {
	const world = open();
	const seen = (text) =>
		world.rewrites(LUA, text).some((row) => row.startsWith('lua-module: word '));
	const spaced = (head, length, tail) =>
		head + ' '.repeat(length - head.length - tail.length) + tail;
	for (const [name, limit, text] of [
		['before a load site', 80, (n) => `${spaced('require(', n, '')}"word")`],
		['after a stand-in', 1500, (n) => `${spaced('require = function(name)', n, 'name == ')}"word"`],
		[
			'after a walk',
			800,
			(n) => `${spaced('for k in pairs(package.loaded) do', n, 'k == ')}"word"`
		],
		['before a key', 400, (n) => `${spaced('["oo.a"] =', n, '[')}"word"] = 1`],
		['after a key', 400, (n) => `["word"${spaced('] = 1,', n - 6, '["oo.a"] =')}`]
	])
		assert.deepEqual([seen(text(limit)), seen(text(limit + 1))], [true, false], name);
	const listed = (text) => world.rewrites(LUA, text).length > 0;
	for (const [name, limit, text] of [
		['before a list', 60, (n) => `${spaced('module(', n, '')}{ "word" })`],
		['after a list', 200, (n) => `for _, n in ipairs({ "word" }${spaced(') do', n, 'require(n)')}`]
	])
		assert.deepEqual([listed(text(limit)), listed(text(limit + 1))], [true, false], name);
});

table(test, open, [
	[
		'a name escaped for a Lua pattern keeps its escapes',
		LUA,
		's:find("require%(oo%.a%)")',
		'lua-module-escaped: oo%.a => nn%.a (~/linux/oo/a.lua)'
	],
	[
		'of a shared module too',
		LUA,
		's:find("^text%.x$")',
		'lua-module-escaped: text%.x => core%.text%.x (~/_shared/lua/text/x.lua)'
	],
	['a retired one is left', LUA, 's:find("oo%.gone")'],
	['a longer one is another', LUA, 's:find("oo%.a%.b")'],
	[
		'a load quoted inside a string',
		LUA,
		'x = \'f(require(\\"word\\").KEY)\'',
		'lua-module-quoted: require(\\"word\\" => require(\\"nn.word\\" (~/linux/word.lua)'
	],
	[
		'in a Lua pattern',
		LUA,
		'x = \'require%(\\"word\\"%)\'',
		'lua-module-quoted: require%(\\"word\\" => require%(\\"nn.word\\" (~/linux/word.lua)'
	],
	[
		'as a key of the loaded modules',
		LUA,
		'x = \'package.loaded[\\"word\\"]\'',
		'lua-module-quoted: package.loaded[\\"word\\" => package.loaded[\\"nn.word\\" (~/linux/word.lua)'
	],
	['a retired one there is left', LUA, 'x = \'require(\\"dropped\\")\''],
	['another call quoted there is left', LUA, 'x = \'f(\\"word\\")\''],
	[
		'a module key spelled as a field',
		LUA,
		'package.loaded.word = nil',
		'lua-module-field: package.loaded.word => package.loaded["nn.word"] (~/linux/word.lua)'
	],
	[
		'in the preloads too',
		LUA,
		'package.preload.json = f',
		'lua-module-field: package.preload.json => package.preload["core.json"] (~/_shared/lua/json.lua)'
	],
	['a retired one is left too', LUA, 'package.loaded.dropped = nil'],
	['a field of anything else is a field', LUA, 'package.other.word = nil'],
	[
		'a dotted name inside a longer string',
		LUA,
		'x = "oo.a,text.x"',
		'lua-module-inline: oo.a => nn.a (~/linux/oo/a.lua)',
		'lua-module-inline: text.x => core.text.x (~/_shared/lua/text/x.lua)'
	],
	['but a setting there is a setting', LUA, 'x = "see llm.profile"'],
	['a retired one there is left as well', LUA, 'x = "see oo.gone"'],
	['a longer name there is another', LUA, 'x = "see oo.a.b or z.oo.a or %oo.a"'],
	[
		'a dot that ends a sentence ends the name',
		LUA,
		'x = "see oo.a."',
		'lua-module-inline: oo.a => nn.a (~/linux/oo/a.lua)'
	]
]);

table(test, open, [
	[
		'the table a require stand-in answers from',
		LUA,
		'function env.require(name)\n\tif modules[name] then return 1 end\nend\nmodules.word = {}',
		'lua-module-field: modules.word => modules["nn.word"] (~/linux/word.lua)'
	],
	[
		'a stand-in given as a value',
		LUA,
		'require = function(n)\n\treturn stubs[ n ]\nend\nlocal s = { stubs.word, 1 }',
		'lua-module-field: stubs.word => stubs["nn.word"] (~/linux/word.lua)'
	],
	[
		'the second of two stand-ins',
		LUA,
		'a.require = function(n)\n\treturn one[n]\nend\nb.require = function(k)\n\treturn two[k]\nend\ntwo.word = 1',
		'lua-module-field: two.word => two["nn.word"] (~/linux/word.lua)'
	],
	[
		'a retired module there is left',
		LUA,
		'require = function(n)\n\treturn stubs[n]\nend\nstubs.dropped = 1'
	],
	[
		'a field that is only read is left',
		LUA,
		'require = function(n)\n\treturn stubs[n]\nend\nx(stubs.word)'
	],
	['another table is left', LUA, 'require = function(n)\n\treturn stubs[n]\nend\nothers.word = 1'],
	[
		'the loaded modules are no table of the file',
		LUA,
		'require = function(n)\n\treturn package[n]\nend\npackage.word = 1'
	],
	[
		'a table indexed by something else is left',
		LUA,
		'require = function(n)\n\treturn stubs[m]\nend\nstubs.word = 1'
	],
	[
		'a stand-in of six lines at most',
		LUA,
		'require = function(n)\n1\n2\n3\n4\nreturn stubs[n]\nend\nstubs.word = 1',
		'lua-module-field: stubs.word => stubs["nn.word"] (~/linux/word.lua)'
	],
	[
		'and not of seven',
		LUA,
		'require = function(n)\n1\n2\n3\n4\n5\nreturn stubs[n]\nend\nstubs.word = 1'
	]
]);

table(test, open, [
	[
		'one dotted module makes the words of a list modules',
		LUA,
		'L = { "oo.a", "word", "other" }',
		'lua-module-list: { "oo.a", "word", "other" } => { "nn.a", "nn.word", "nn.other" } (~/linux/word.lua)',
		'lua-module: oo.a => nn.a (~/linux/oo/a.lua)'
	],
	[
		'whatever their order, their quotes and the comments between',
		LUA,
		"L = {\n\t'word', -- first\n\t'oo.a';\n}",
		"lua-module-list: {\n\t'word', -- first\n\t'oo.a';\n} => {\n\t'nn.word', -- first\n\t'nn.a';\n} (~/linux/word.lua)",
		'lua-module: oo.a => nn.a (~/linux/oo/a.lua)'
	],
	[
		'a module that was renamed before counts too',
		LUA,
		'L = { "nn.a", "word" }',
		'lua-module-list: { "nn.a", "word" } => { "nn.a", "nn.word" } (~/linux/word.lua)'
	],
	['a list of words is a list of words', LUA, 'L = { "word", "other" }'],
	['a setting among them says nothing', LUA, 'L = { "llm.profile", "word" }'],
	[
		'but is a module beside one',
		LUA,
		'L = { "oo.a", "llm.profile", "word" }',
		'lua-module-list: { "oo.a", "llm.profile", "word" } => { "nn.a", "ai.profile", "nn.word" } (~/linux/word.lua)',
		'lua-module: oo.a => nn.a (~/linux/oo/a.lua)'
	],
	['a dotted name nobody has says nothing', LUA, 'L = { "none.x", "word" }'],
	[
		'a list with no word that moves needs no rewrite of its own',
		LUA,
		'L = { "oo.a", "plain", "dropped" }',
		'lua-module: oo.a => nn.a (~/linux/oo/a.lua)'
	],
	[
		'a retired module stays in the list',
		LUA,
		'L = { "oo.a", "dropped", "word" }',
		'lua-module-list: { "oo.a", "dropped", "word" } => { "nn.a", "dropped", "nn.word" } (~/linux/word.lua)',
		'lua-module: oo.a => nn.a (~/linux/oo/a.lua)'
	],
	[
		'the words handed to a module helper are modules',
		LUA,
		'with_fresh_modules({ "word" })',
		'lua-module-list: { "word" } => { "nn.word" } (~/linux/word.lua)'
	],
	[
		'those of a loop that loads them',
		LUA,
		'for _, n in ipairs({ "word" }) do\n\trequire(n)\nend',
		'lua-module-list: { "word" } => { "nn.word" } (~/linux/word.lua)'
	],
	[
		'or that forgets them',
		LUA,
		'for _, n in pairs( { "word" }) do package.loaded[n] = nil end',
		'lua-module-list: { "word" } => { "nn.word" } (~/linux/word.lua)'
	],
	[
		'or that reads them',
		LUA,
		'for _, n in ipairs({ "word" }) do rawget(package.loaded, n) end',
		'lua-module-list: { "word" } => { "nn.word" } (~/linux/word.lua)'
	],
	[
		'not those of a loop that does something else',
		LUA,
		'for _, n in ipairs({ "word" }) do f(n) end'
	],
	[
		'nor those of a loop after one that loads',
		LUA,
		'package.loaded[n] = 1\nfor _, n in ipairs({ "word" }) do f(n) end'
	],
	[
		'however long the list',
		LUA,
		'require(n)\nfor _, n in ipairs({ "word", "word", "word", "word", "word" }) do f(n) end'
	],
	[
		'nor those of one that builds a name of them',
		LUA,
		'for _, n in ipairs({ "word" }) do require("x." .. n) end'
	],
	['nor those of a loop over something else', LUA, 'for _, n in f({ "word" }) do require(n) end'],
	[
		'a table that holds more than names is no list',
		LUA,
		'L = { "oo.a", "word", 1 }',
		'lua-module: oo.a => nn.a (~/linux/oo/a.lua)'
	]
]);
