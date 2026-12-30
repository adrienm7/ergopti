// tools/test/mutation/tools/structure/plan-tool-lua.test.js

/**
 * ==============================================================================
 * MODULE: Module Names Inside A Tool’s Own Text
 * DESCRIPTION:
 * A tool runs Lua, matches it with an expression or checks a source for the name
 * of a module. A dotted name there is a module only where the code around it
 * says so, and a Node or Ruby load never is.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import moves from '../lib/structure-plan-moves.cjs';
import worlds from '../lib/structure-plan-world.cjs';

const { long, planWorld, table } = worlds;
const { TOOL_TEXT } = moves;
const open = () => planWorld(TOOL_TEXT);
const JS = '{tools}/zz/x.cjs';
const LUA = '~/linux/still/s.lua';

table(test, open, [
	[
		'a module a tool loads in embedded Lua',
		JS,
		'`require("text.x")`',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua; read as a load)'
	],
	[
		'of the driver it names',
		'{tools}/linux/x.cjs',
		'`require("oo.a")`',
		'lua-module: oo.a => nn.a (~/linux/oo/a.lua; read as a load)'
	],
	[
		'one word too',
		'{tools}/linux/x.cjs',
		'`require("word")`',
		'lua-module: word => nn.word (~/linux/word.lua; read as a load)'
	],
	['a Node module of that name is Node’s', '{tools}/linux/x.cjs', 'require("path")'],
	['a dependency of that name is one', '{tools}/linux/x.cjs', 'require("prettier")'],
	[
		'a name both drivers move alike',
		JS,
		"a('/linux'); b('/macos'); `require('same.x')`",
		'lua-module: same.x => ss.x (~/macos/same/x.lua; read as a load)'
	],
	['a name they move apart', JS, "a('/linux'); b('/macos'); `require('both.x')`"],
	['Ruby loads its own', '{tools}/linux/x.py', 'run("ruby -e", \'require "word"\')'],
	[
		'unless the file speaks of Lua',
		'{tools}/linux/x.py',
		'run("ruby", "luajit", \'require "word"\')',
		'lua-module: word => nn.word (~/linux/word.lua; read as a load)'
	],
	[
		'a dotted name a source is checked for',
		JS,
		's.includes("text.x")',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua)'
	],
	[
		'in Python too',
		'{tools}/zz/x.py',
		's.find("text.x") + s.count(\'text.x\')',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua)'
	],
	['not in a shell script', '{tools}/zz/x.sh', 's.find("text.x")'],
	['not a word', '{tools}/linux/x.cjs', 's.includes("word")'],
	['not a setting', '{tools}/linux/x.cjs', 's.includes("llm.profile")'],
	['not a text of the interface', '{tools}/linux/x.cjs', 's.includes("failure.title")'],
	['a name in a table of the tool may be anything', JS, 'x = ["text.x"]'],
	[
		'the tag of an embedded log line',
		JS,
		'`Logger.error("text.x", m)`',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua)'
	],
	['a word there is no module', '{tools}/linux/x.cjs', '`Logger.error("word", m)`'],
	[
		'a key read raw from an alias',
		JS,
		'`rawget(modules, "text.x")`',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua)'
	],
	['a word there is no module either', '{tools}/linux/x.cjs', '`rawget(modules, "word")`'],
	['another file type runs no Lua', '{docs}/x.md', '`require("text.x")`'],
	[
		'a workflow does',
		'{docs}/x.yml',
		'run: luajit -e \'require("text.x")\'',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua; read as a load)'
	]
]);

table(test, open, [
	[
		'the end of a call spelled in full elsewhere',
		JS,
		'a(`require("text.x").trim(t)`, \'text.x").trim\')',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua; read as a load)',
		"lua-module-quoted: 'text.x\").trim' => 'core.text.x\").trim' (~/_shared/lua/text/x.lua)"
	],
	[
		'of a driver’s module',
		'{tools}/linux/x.cjs',
		'a(`require("oo.a").trim(t)`, \'oo.a").trim\')',
		'lua-module: oo.a => nn.a (~/linux/oo/a.lua; read as a load)',
		"lua-module-quoted: 'oo.a\").trim' => 'nn.a\").trim' (~/linux/oo/a.lua)"
	],
	[
		'not one the drivers move apart either',
		JS,
		"a('/linux'); b('/macos'); c(`require(\"both.x\").t`, 'both.x\").t')"
	],
	['not without that call', JS, "a('text.x\").trim')"],
	[
		'a name in escaped quotes the file also requires',
		JS,
		'a("\\"text.x\\"", \'require("text.x")\')',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua; read as a load)',
		'lua-module-quoted: \\"text.x\\" => \\"core.text.x\\" (~/_shared/lua/text/x.lua)'
	],
	[
		'also as a pattern',
		JS,
		'a("\\"text.x\\"", /require."text\\.x"/)',
		'path-regex: text\\.x => core\\.text\\.x (~/_shared/lua/text/x.lua)',
		'lua-module-quoted: \\"text.x\\" => \\"core.text.x\\" (~/_shared/lua/text/x.lua)'
	],
	['not one it does not', JS, 'a("\\"text.x\\"")'],
	['nor one nobody has', JS, 'a("\\"none.x\\"", \'require("none.x")\')'],
	[
		'nor one that retires with nothing in its place',
		JS,
		'a("\\"lost.l\\"", \'require("lost.l")\')'
	],
	[
		'the token of a call',
		JS,
		'a(\'string:text.x\', `require("text.x")`)',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua; read as a load)',
		"lua-module-quoted: 'string:text.x' => 'string:core.text.x' (~/_shared/lua/text/x.lua)"
	],
	[
		'of a driver’s module there too',
		'{tools}/linux/x.cjs',
		'a(\'string:oo.a\', `require("oo.a")`)',
		'lua-module: oo.a => nn.a (~/linux/oo/a.lua; read as a load)',
		"lua-module-quoted: 'string:oo.a' => 'string:nn.a' (~/linux/oo/a.lua)"
	],
	[
		'not one the drivers move apart',
		JS,
		"a('/linux'); b('/macos'); c('string:both.x', `require(\"both.x\")`)"
	],
	['nor one that retires', '{tools}/linux/x.cjs', 'a(\'string:gone.g\', `require("gone.g")`)'],
	['not without the call', JS, "a('string:text.x')"],
	[
		'a module key spelled as a field',
		JS,
		'`package.loaded.json = 1`',
		'lua-module-field: package.loaded.json => package.loaded["core.json"] (~/_shared/lua/json.lua)'
	],
	[
		'of the driver, in the preloads',
		'{tools}/linux/x.cjs',
		'`package.preload.word = 1`',
		'lua-module-field: package.preload.word => package.preload["nn.word"] (~/linux/word.lua)'
	],
	['nor one they move apart', JS, "a('/linux'); b('/macos'); `package.loaded.apart = 1`"],
	[
		'a load in long brackets',
		JS,
		'require [[text.x]]',
		'lua-module-quoted: require [[text.x]] => require [[core.text.x]] (~/_shared/lua/text/x.lua)'
	],
	[
		'of any level',
		LUA,
		'require[==[oo.a]==]',
		'lua-module-quoted: require[==[oo.a]==] => require[==[nn.a]==] (~/linux/oo/a.lua)'
	],
	['a name the drivers move apart', LUA, 'require [[both.x]]'],
	['brackets that do not match', LUA, 'require [=[oo.a]]']
]);

table(test, open, [
	[
		'a module name in a regular expression',
		JS,
		'x = /text\\.x/.test(s)',
		'path-regex: text\\.x => core\\.text\\.x (~/_shared/lua/text/x.lua)'
	],
	[
		'of the driver the tool names',
		'{tools}/linux/x.cjs',
		'f(/oo\\.a/)',
		'path-regex: oo\\.a => nn\\.a (~/linux/oo/a.lua)'
	],
	[
		'of both when they agree',
		JS,
		"a('/linux'); b('/macos'); f(/same\\.x/)",
		'path-regex: same\\.x => ss\\.x (~/macos/same/x.lua)'
	],
	['of none when they part', JS, "a('/linux'); b('/macos'); f(/both\\.x/)"],
	['a module that keeps its name', JS, 'f(/kept\\.y/)'],
	['a setting is one', '{tools}/linux/x.cjs', 'f(/llm\\.profile/)'],
	['a text of the interface is one', '{tools}/linux/x.cjs', 'f(/failure\\.title/)'],
	['a page may name anything', '~/_shared/z.js', 'f(/text\\.x/)'],
	['a division is no expression', JS, 'a /text\\.x/ b'],
	['a longer name', JS, 'f(/text\\.xy/)']
]);

const listed = (table_, extra = {}) =>
	planWorld(TOOL_TEXT, { tables: { [table_]: [{ file: long(JS) }] }, ...extra });

table(test, () => listed('MODULE_NAME_FILES'), [
	[
		'a tool that keeps module names in tables: a key’s value',
		JS,
		"x = { a: 'text.x' }",
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua; in a listed table)'
	],
	[
		'an element, a word included',
		JS,
		"x = ['json', 'text.x']",
		'lua-module: json => core.json (~/_shared/lua/json.lua; in a listed table)',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua; in a listed table)'
	],
	[
		'an argument',
		JS,
		"f('json')",
		'lua-module: json => core.json (~/_shared/lua/json.lua; in a listed table)'
	],
	[
		'a comparison',
		JS,
		"if (a === 'json' || a != 'text.x')",
		'lua-module: json => core.json (~/_shared/lua/json.lua; in a listed table)',
		'lua-module: text.x => core.text.x (~/_shared/lua/text/x.lua; in a listed table)'
	],
	['not a text in other quotes', JS, 'x = ["json"]'],
	['not a text in the middle of an expression', JS, "x = 'json'"],
	['another tool’s tables are its own', '{tools}/zz/y.cjs', "x = ['json']"]
]);

table(test, () => listed('MODULE_MEMBER_FILES'), [
	[
		'a tool that names a method by its record',
		JS,
		"x = 'text.x.build'",
		"lua-module-member: 'text.x.build' => 'core.text.x.build' (~/_shared/lua/text/x.lua)"
	],
	['of a module nobody moves', JS, "x = 'none.x.build'"],
	['another tool’s records are its own', '{tools}/zz/y.cjs', "x = 'text.x.build'"]
]);

test('a row says whether the name was only read as a load, or by a listed table', () => {
	const row = (world, text) => {
		const { loadOnly, listed: own } = world.plan.scanFile(long(JS), text, world.context)[0]
			.resolution;
		return [loadOnly, own];
	};
	assert.deepEqual(row(open(), '`require("text.x")`'), [true, false]);
	assert.deepEqual(row(open(), 's.includes("text.x")'), [false, false]);
	assert.deepEqual(row(open(), '`Logger.error("text.x")`'), [false, false]);
	assert.deepEqual(row(open(), '`rawget(m, "text.x")`'), [false, false]);
	assert.deepEqual(row(listed('MODULE_NAME_FILES'), "x = ['text.x']"), [false, true]);
	assert.deepEqual(row(listed('MODULE_NAME_FILES'), "x.includes('text.x')"), [false, false]);
});

test('without the dependencies, a name is a Lua module’s', () => {
	const { rewrites } = planWorld(TOOL_TEXT, { files: { node_modules: null } });
	assert.deepEqual(rewrites('{tools}/linux/x.cjs', 'require("prettier")'), [
		'lua-module: prettier => nn.prettier (~/linux/prettier.lua; read as a load)'
	]);
});

test('forty characters before a name say whether it is a tag or a value of the tool', () => {
	const { plan } = listed('MODULE_NAME_FILES');
	const spaced = (head, length) => head + ' '.repeat(length - head.length);
	const tag = (text) => plan.isLuaLogTagSite(text, text.length);
	assert.deepEqual([tag(spaced('Logger.x(', 40)), tag(spaced('Logger.x(', 41))], [true, false]);
	assert.equal(plan.isLuaLogTagSite('Logger.x(y, "a")', 12), false);
	const value = (head) => plan.isListedModuleSite(long(JS), `${head}'json'`, head.length);
	assert.deepEqual(
		[value(spaced('a:', 40)), value(spaced('a:', 41)), value('[')],
		[true, false, true]
	);
});

test('the code just before a name says whether a source is checked, and no further', () => {
	const world = open();
	const read = (text) => world.rewrites(JS, text).length > 0;
	const spaced = (head, length) => head + ' '.repeat(length - head.length);
	for (const [limit, head] of [
		[40, '.includes('],
		[60, 'rawget(m,']
	]) {
		const found = [head, spaced(head, limit), spaced(head, limit + 1)].map((code) =>
			read(`${code}"text.x")`)
		);
		assert.deepEqual(found, [true, true, false], head);
	}
});
