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

import test from 'node:test';

import moves from '../lib/structure-plan-moves.cjs';
import worlds from '../lib/structure-plan-world.cjs';

const { at, planWorld, table } = worlds;

const open = () => planWorld(moves.TOOL_TEXT, { files: { 'mm/root.json': '' } });
const JS = '{tools}/zz/x.cjs';
// The folder whose files the site serves as they are.
const STATIC = 'static';
// The folder of the trees, escaped for a regular expression.
const TREES = at('').replaceAll('/', '\\/');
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
		`path-regex: ${TREES}linux\\/oo\\/a\\.lua => ${TREES}linux\\/nn\\/a\\.lua (repo; ~/linux/oo/a.lua; now ~/linux/nn/a.lua)`
	],
	[
		'behind a variable',
		JS,
		`/\\$ROOT\\/${at('linux/oo/a.lua').replaceAll('/', '\\/').replaceAll('.', '\\.')}/`,
		`path-regex: ${TREES}linux\\/oo\\/a\\.lua => ${TREES}linux\\/nn\\/a\\.lua (repo; ~/linux/oo/a.lua; now ~/linux/nn/a.lua)`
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
		`path-regex: ${TREES}_shared\\/mm\\/ids => ${TREES}_shared\\/aa\\/ids (~/_shared/mm/ids; now ~/_shared/aa/ids)`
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
	['a static file is of the site', JS, `x = '${STATIC}/dd/s.json'`],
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
