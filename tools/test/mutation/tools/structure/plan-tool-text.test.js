// tools/test/mutation/tools/structure/plan-tool-text.test.js

/**
 * ==============================================================================
 * MODULE: Paths Inside A Tool's Own Text
 * DESCRIPTION:
 * A tool names files in regular expressions, in checks of a source, in tables and
 * in embedded Lua. Each keeps its escapes, its base and its quotes, and a text
 * several files answer to is left alone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { at, long, planWorld, table } = worlds;

const MOVES = {
	'linux/oo/a.lua': 'linux/nn/a.lua',
	'linux/far2/a.lua': 'linux/far2/a.lua',
	'linux/dd/dash.lua': 'linux/n-n/dash.lua',
	'linux/prettier.lua': 'linux/nn/prettier.lua',
	'_shared/mm/leaves.json': 'linux/aa/leaves.json',
	'_shared/mm/root.json': '_shared/aa/root.json',
	'linux/sc/a.lua': 'linux/t1/a.lua',
	'linux/sc/b.lua': 'linux/t2/b.lua',
	'windows/oo/b.ahk': 'windows/nn/b.ahk',
	'windows/still/s.ahk': 'windows/still/s.ahk',
	'_shared/oo/b.ahk': '_shared/aa/b.ahk',
	'_shared/lua/lost/l.lua': null,
	'_shared/lua/kept/y.lua': '_shared/kept/y.lua',
	'linux/oo/twin.lua': 'linux/nn/twin.lua',
	'macos/oo/twin.lua': 'macos/oo/twin.lua',
	'macos/far/f.lua': 'linux/far/f.lua',
	'linux/gone/g.lua': null,
	'linux/still/s.lua': 'linux/still/s.lua',
	'linux/both/x.lua': 'linux/b1/x.lua',
	'macos/both/x.lua': 'macos/b2/x.lua',
	'linux/same/x.lua': 'linux/ss/x.lua',
	'macos/same/x.lua': 'macos/ss/x.lua',
	'linux/word.lua': 'linux/nn/word.lua',
	'linux/path.lua': 'linux/nn/path.lua',
	'linux/llm/profile.lua': 'linux/ai/profile.lua',
	'linux/failure/title.lua': 'linux/ff/title.lua',
	'windows/oo/a.ahk': 'windows/nn/a.ahk',
	'windows/tests/unit/deep/t.ahk': 'windows/tests/unit/other/t.ahk',
	'_shared/mm/x.json': '_shared/aa/x.json',
	'_shared/mm/ids.py': '_shared/aa/ids.py',
	'_shared/mm/ids.sh': '_shared/aa/ids.sh',
	'_shared/mm/apart.py': '_shared/aa/apart.py',
	'_shared/mm/apart.sh': '_shared/bb/apart.sh',
	'_shared/mm/own.json': '_shared/aa/own.json',
	'linux/mm/own.json': 'linux/mm/own.json',
	'_shared/mm/win.ahk': '_shared/aa/win.ahk',
	'_shared/deep/dd/a.md': '_shared/aa/dd/a.md',
	'_shared/deep/dd/b.md': '_shared/aa/dd/b.md',
	'_shared/static/dd/s.json': '_shared/aa/sd/s.json',
	'_shared/lua/text/x.lua': '_shared/core/text/x.lua',
	'_shared/lua/json.lua': '_shared/core/json.lua'
};
const open = () => planWorld(MOVES, { files: { 'mm/root.json': '' } });
const JS = '{tools}/zz/x.cjs';
const LUA = '~/linux/still/s.lua';

table(test, open, [
	[
		'a source checked for the end of a path',
		JS,
		"src.includes('oo/a.lua')",
		"source-check: .includes('oo/a.lua' => .includes('nn/a.lua' (~/linux/oo/a.lua; now ~/linux/nn/a.lua)"
	],
	[
		'with every such method',
		JS,
		"s.indexOf('oo/a.lua') + s.lastIndexOf( \"oo/a.lua\") + s.startsWith(`oo/a.lua`) + s.endsWith('oo/a.lua')",
		"source-check: .indexOf('oo/a.lua' => .indexOf('nn/a.lua' (~/linux/oo/a.lua; now ~/linux/nn/a.lua)",
		'source-check: .lastIndexOf( "oo/a.lua" => .lastIndexOf( "nn/a.lua" (~/linux/oo/a.lua; now ~/linux/nn/a.lua)',
		'source-check: .startsWith(`oo/a.lua` => .startsWith(`nn/a.lua` (~/linux/oo/a.lua; now ~/linux/nn/a.lua)',
		"source-check: .endsWith('oo/a.lua' => .endsWith('nn/a.lua' (~/linux/oo/a.lua; now ~/linux/nn/a.lua)"
	],
	['an end two files share says neither', JS, "src.includes('oo/twin.lua')"],
	[
		'a full path is a path',
		JS,
		"src.includes('linux/oo/a.lua')",
		'path: linux/oo/a.lua => ~/linux/nn/a.lua (tree; ~/linux/oo/a.lua)'
	],
	['a file that leaves its base has no such end', JS, "src.includes('far/f.lua')"],
	['a retired one neither', JS, "src.includes('gone/g.lua')"],
	['one that stays needs nothing', JS, "src.includes('still/s.lua')"],
	['another method checks no source', JS, "src.concat('oo/a.lua')"],
	[
		'a Lua file checks no source this way',
		LUA,
		"src.includes('text/x.lua')",
		'path: text/x.lua => ~/_shared/core/text/x.lua (shared; ~/_shared/lua/text/x.lua)'
	],
	['nor does a page', '{docs}/x.md', "src.includes('oo/a.lua')"]
]);

table(test, open, [
	[
		'a Lua pattern on the end of a path',
		LUA,
		'p:match("/oo/a%.lua$")',
		'source-check: :match("/oo/a%.lua$" => :match("/nn/a%.lua$" (~/linux/oo/a.lua; now ~/linux/nn/a.lua)'
	],
	[
		'through the string library',
		LUA,
		"string.find(p, '/oo/a%.lua$')",
		"source-check: string.find(p, '/oo/a%.lua$' => string.find(p, '/nn/a%.lua$' (~/linux/oo/a.lua; now ~/linux/nn/a.lua)"
	],
	[
		'in Lua a tool embeds',
		JS,
		'`p:find("/oo/a%.lua$")`',
		'source-check: :find("/oo/a%.lua$" => :find("/nn/a%.lua$" (~/linux/oo/a.lua; now ~/linux/nn/a.lua)'
	],
	['an end two files share says neither', LUA, 'p:match("/oo/twin%.lua$")'],
	['nor one that leaves its base', LUA, 'p:match("/far/f%.lua$")'],
	['nor a retired one', LUA, 'p:match("/gone/g%.lua$")'],
	['nor one whose new name holds a sign of the pattern language', LUA, 'p:match("/dd/dash%.lua$")'],
	['a page matches nothing', '{docs}/x.md', 'p:match("/oo/a%.lua$")'],
	['another method matches nothing', LUA, 'p:rep("/oo/a%.lua$")'],
	['a pattern with no end may match more', LUA, 'p:match("/oo/a%.lua")']
]);

table(test, open, [
	[
		'a regular expression on the end of a path',
		JS,
		'/x oo\\/a\\.lua$/',
		'path-regex: oo\\/a\\.lua => nn\\/a\\.lua (~/linux/oo/a.lua; now ~/linux/nn/a.lua)'
	],
	['two files share that end', JS, '/x oo\\/twin\\.lua/'],
	['a file that leaves its base', JS, '/x far\\/f\\.lua/'],
	['a retired file', JS, '/x gone\\/g\\.lua/'],
	['a longer name', JS, '/x oo\\/a\\.luac/'],
	['a file outside the tools', '~/_shared/z.js', '/x oo\\/a\\.lua$/'],
	[
		'a path from the repository root',
		JS,
		`/${at('linux/oo/a.lua').replaceAll('/', '\\/').replaceAll('.', '\\.')}/`,
		'path-regex: apps\\/ergoptia\\/src\\/linux\\/oo\\/a\\.lua => apps\\/ergoptia\\/src\\/linux\\/nn\\/a\\.lua (repo; ~/linux/oo/a.lua; now ~/linux/nn/a.lua)'
	],
	[
		'behind a variable',
		JS,
		`/\\$ROOT\\/${at('linux/oo/a.lua').replaceAll('/', '\\/').replaceAll('.', '\\.')}/`,
		'path-regex: apps\\/ergoptia\\/src\\/linux\\/oo\\/a\\.lua => apps\\/ergoptia\\/src\\/linux\\/nn\\/a\\.lua (repo; ~/linux/oo/a.lua; now ~/linux/nn/a.lua)'
	],
	[
		'a path from its tree',
		JS,
		'/linux\\/oo\\/a\\.lua/',
		'path-regex: linux\\/oo\\/a\\.lua => linux\\/nn\\/a\\.lua (tree; ~/linux/oo/a.lua; now ~/linux/nn/a.lua)'
	],
	[
		'a folder from its tree',
		JS,
		'/linux\\/oo\\/(.*)/',
		'path-regex: linux\\/oo => linux\\/nn (tree; ~/linux/oo; now ~/linux/nn)'
	],
	[
		'a path of the shared tree',
		JS,
		'/"mm\\/x\\.json"/',
		'path-regex: mm\\/x\\.json => aa\\/x\\.json (~/_shared/mm/x.json; now ~/_shared/aa/x.json)'
	],
	[
		'a folder of the shared tree',
		JS,
		'/"deep\\/dd"/',
		'path-regex: deep\\/dd => aa\\/dd (shared; ~/_shared/deep/dd; now ~/_shared/aa/dd)'
	],
	['not in a page, which has another root', '~/_shared/z.js', '/"deep\\/dd"/'],
	['not a static folder, which is of the site', JS, '/"static\\/dd"/'],
	['a scattered folder is left', JS, '/x linux\\/sc/'],
	['a page has no such expression', '{docs}/x.md', '/linux\\/oo\\/a\\.lua/'],
	['several endings that move together', JS, '/mm\\/ids\\.(py|sh)/'],
	[
		'from the shared tree by its name',
		JS,
		'/_shared\\/mm\\/ids\\.(py|sh)/',
		'path-regex: _shared\\/mm\\/ids => _shared\\/aa\\/ids (~/_shared/mm/ids; now ~/_shared/aa/ids)'
	],
	[
		'from the repository root',
		JS,
		`/${at('_shared/mm/ids').replaceAll('/', '\\/')}\\.(py|sh)/`,
		'path-regex: apps\\/ergoptia\\/src\\/_shared\\/mm\\/ids => apps\\/ergoptia\\/src\\/_shared\\/aa\\/ids (~/_shared/mm/ids; now ~/_shared/aa/ids)'
	],
	['several endings that part', JS, '/_shared\\/mm\\/apart\\.(py|sh)/'],
	['one of them nobody has', JS, '/_shared\\/mm\\/ids\\.(py|js)/'],
	['in a page', '{docs}/x.md', '/_shared\\/mm\\/ids\\.(py|sh)/']
]);

table(test, open, [
	[
		'an AutoHotkey path in a regular expression',
		JS,
		'/\\\\mm\\\\x\\.json"/',
		'path-regex: \\\\mm\\\\x\\.json => \\\\aa\\\\x\\.json (~/_shared/mm/x.json; now ~/_shared/aa/x.json)'
	],
	[
		'the driver’s own',
		JS,
		'/\\\\oo\\\\a\\.ahk"/',
		'path-regex: \\\\oo\\\\a\\.ahk => \\\\nn\\\\a\\.ahk (~/windows/oo/a.ahk; now ~/windows/nn/a.ahk)'
	],
	[
		'from the root named first',
		JS,
		'/_shared\\\\mm\\\\x\\.json/',
		'path-regex: _shared\\\\mm\\\\x\\.json => _shared\\\\aa\\\\x\\.json (~/_shared/mm/x.json; now ~/_shared/aa/x.json)'
	],
	[
		'from the driver named first',
		JS,
		'/windows\\\\oo\\\\a\\.ahk/',
		'path-regex: windows\\\\oo\\\\a\\.ahk => windows\\\\nn\\\\a\\.ahk (~/windows/oo/a.ahk; now ~/windows/nn/a.ahk)'
	],
	[
		'whatever the shared tree holds',
		JS,
		'/windows\\\\oo\\\\b\\.ahk/',
		'path-regex: windows\\\\oo\\\\b\\.ahk => windows\\\\nn\\\\b\\.ahk (~/windows/oo/b.ahk; now ~/windows/nn/b.ahk)'
	],
	['a file that stays', JS, '/\\\\still\\\\s\\.ahk/'],
	['after a climb it is relative to another file', JS, '/%A_LineFile%\\\\\\.\\.\\\\oo\\\\a\\.ahk/'],
	['a file nobody has', JS, '/\\\\none\\\\a\\.ahk/'],
	['a longer path', JS, '/\\\\oo\\\\a\\.ahk\\\\x/'],
	['outside the tools', '~/_shared/z.js', '/\\\\mm\\\\x\\.json"/']
]);

table(test, open, [
	[
		'a bare path only the shared tree has',
		JS,
		"x = { 'mm/x.json': 1 }",
		"source-check: 'mm/x.json' => 'aa/x.json' (~/_shared/mm/x.json; now ~/_shared/aa/x.json)"
	],
	[
		'in a shell exclusion',
		'{tools}/zz/x.sh',
		'copy --exclude mm/x.json --exclude=mm/ids.py --exclude mm/x.json/y',
		'source-check: --exclude mm/x.json => --exclude aa/x.json (~/_shared/mm/x.json; now ~/_shared/aa/x.json)',
		'source-check: --exclude=mm/ids.py => --exclude=aa/ids.py (~/_shared/mm/ids.py; now ~/_shared/aa/ids.py)'
	],
	['only a shell script excludes', JS, 'copy --exclude mm/x.json'],
	['a driver has it too', JS, "x = 'mm/own.json'"],
	['the repository has it too', JS, "x = 'mm/root.json'"],
	['a shared file that leaves the tree is left', JS, "x = 'mm/leaves.json'"],
	['a static file is of the site', JS, "x = 'static/dd/s.json'"],
	['a captured source keeps what it held', '{tools}/zz/x.txt', "x = 'mm/x.json'"],
	['outside the tools it may be anything', '{docs}/x.cjs', "x = 'mm/x.json'"],
	[
		'a path from its tree is a path',
		JS,
		"x = '_shared/mm/x.json'",
		'path: _shared/mm/x.json => ~/_shared/aa/x.json (tree; ~/_shared/mm/x.json)'
	]
]);

table(test, open, [
	[
		'a file of the driver a block is keyed by',
		JS,
		"T = { linux: { 'both/x.lua': 1 }, macos: ['both/x.lua'] }",
		'path: both/x.lua => ~/linux/b1/x.lua (driver; ~/linux/both/x.lua)'
	],
	[
		'past the blocks inside it',
		JS,
		"T = { linux: { a: {}, b: 'both/x.lua' } }",
		'path: both/x.lua => ~/linux/b1/x.lua (driver; ~/linux/both/x.lua)'
	],
	[
		'a list keyed by one',
		JS,
		"T = { macos: ['both/x.lua'] }",
		'path: both/x.lua => ~/macos/b2/x.lua (driver; ~/macos/both/x.lua)'
	],
	['a block that closed before', JS, "linux: { a: {} }\nx = 'both/x.lua'\n}"],
	['another language has no such block', '{tools}/zz/x.yml', "linux: { a: 'both/x.lua' }"],
	['a driver’s own file reads no other driver', '~/macos/z.lua', 'a("/linux"); b("oo/a.lua")'],
	[
		'the innermost block decides',
		JS,
		"T = { linux: { macos: { 'both/x.lua': 1 } } }",
		'path: both/x.lua => ~/macos/b2/x.lua (driver; ~/macos/both/x.lua)'
	],
	['after the block it is anybody’s', JS, "T = { linux: { a: {} } }; x = 'both/x.lua'"],
	['a block left open holds nothing', JS, "T = { linux: { 'both/x.lua': 1 "],
	[
		'a tool that names both drivers: the file only one has',
		JS,
		"a('/linux'); b('/macos'); c('oo/a.lua')",
		'path: oo/a.lua => ~/linux/nn/a.lua (driver; ~/linux/oo/a.lua)'
	],
	['the file both have', JS, "a('/linux'); b('/macos'); c('both/x.lua')"],
	[
		'a driver named as a piece of a path',
		JS,
		"path.join(R, 'linux'); c('oo/a.lua')",
		'path: oo/a.lua => ~/linux/nn/a.lua (driver; ~/linux/oo/a.lua)'
	],
	[
		'by a module only it has',
		JS,
		"`require('path')`; c('oo/a.lua')",
		'path: oo/a.lua => ~/linux/nn/a.lua (driver; ~/linux/oo/a.lua)'
	],
	[
		'or a module it is given',
		JS,
		"`package.loaded['word'] = 1`; c('oo/a.lua')",
		'path: oo/a.lua => ~/linux/nn/a.lua (driver; ~/linux/oo/a.lua)',
		'lua-module: word => nn.word (~/linux/word.lua; read as a load)'
	],
	['not by a module both have', JS, "`require('same.x')`; c('oo/a.lua')"],
	[
		'a Windows script is that driver’s alone',
		JS,
		"a('/linux'); path.join(R, 'windows'); c('oo/a.ahk')",
		'path: oo/a.ahk => ~/windows/nn/a.ahk (driver; ~/windows/oo/a.ahk)'
	],
	[
		'when the tool says so in its name',
		'{tools}/windows/x.cjs',
		"c('oo/a.ahk')",
		'path: oo/a.ahk => ~/windows/nn/a.ahk (driver; ~/windows/oo/a.ahk)'
	],
	[
		'or as a folder',
		JS,
		"a('/windows'); c('oo/a.ahk')",
		'path: oo/a.ahk => ~/windows/nn/a.ahk (driver; ~/windows/oo/a.ahk)'
	],
	[
		'or as the start of a path',
		JS,
		"a('windows/none'); c('oo/a.ahk')",
		'path: oo/a.ahk => ~/windows/nn/a.ahk (driver; ~/windows/oo/a.ahk)'
	],
	['not when it never does', JS, "c('oo/a.ahk')"]
]);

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
	planWorld(MOVES, { tables: { [table_]: [{ file: long(JS) }] }, ...extra });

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
	const { rewrites } = planWorld(MOVES, { files: { node_modules: null } });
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
