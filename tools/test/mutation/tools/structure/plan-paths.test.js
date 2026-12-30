// tools/test/mutation/tools/structure/plan-paths.test.js

/**
 * ==============================================================================
 * MODULE: How A Path Is Written
 * DESCRIPTION:
 * One moved file is named from the repository root, from its tree, from the file
 * that names it, from the shared tree or behind a folder that only resembles one.
 * Each spelling must lead to the same new place, and a text that only looks like a
 * path must be left alone.
 * ==============================================================================
 */

import path from 'node:path';
import test from 'node:test';

import paths from '../../../../lib/paths.cjs';
import worlds from '../lib/structure-plan-world.cjs';

const { planWorld, table } = worlds;
// A page of the application, one folder above its trees.
const PAGE = `${path.posix.dirname(paths.TREES_REL)}/x.md`;
const SRC = path.posix.basename(paths.TREES_REL);

const MOVES = {
	'linux/oo/a.lua': 'linux/nn/deep/a.lua',
	'linux/oo/b.lua': 'linux/nn/deep/b.lua',
	'linux/ss/a.lua': 'linux/tt/a.lua',
	'linux/ss/b.lua': 'linux/uu/b.lua',
	'linux/gg/a.lua': null,
	'linux/kk/still.lua': 'linux/kk/still.lua',
	'linux/mm/own.json': 'linux/mm/own.json',
	'linux/mm/both.json': 'linux/mm/both.json',
	'macos/oo/c.lua': 'macos/nn/c.lua',
	'linux/oo/c.lua': 'linux/nn/deep/c.lua',
	'linux/ww/d.lua': 'linux/vv/d.lua',
	'macos/ww/d.lua': 'macos/vv/d.lua',
	'linux/ww/e.lua': 'linux/vv/e.lua',
	'macos/ww/e.lua': 'macos/ww/e.lua',
	'linux/ww/f.lua': null,
	'linux/ww/still.lua': 'linux/ww/still.lua',
	'macos/ww/still.lua': 'macos/ww/still.lua',
	'macos/ww/g.lua': 'macos/vv/g.lua',
	'linux/ww/g.lua': 'linux/ww/g.lua',
	'macos/ww/h.lua': 'macos/vv/h.lua',
	'linux/ww/h.lua': 'linux/uu/h.lua',
	'linux/top.lua': 'linux/vv/top.lua',
	'windows/ww/w.txt': 'windows/vv/w.txt',
	'windows/ww/v.txt': 'windows/vv/v.txt',
	'linux/ww/v.txt': 'linux/uu/v.txt',
	'linux/ww/w.txt': 'linux/vv/w.txt',
	'linux/rr/x.lua': 'linux/vv/x.lua',
	'_shared/mm/z.ahk': '_shared/zz/data/z.ahk',
	'_shared/mm/x.json': '_shared/zz/data/x.json',
	'_shared/mm/both.json': '_shared/zz/data/both.json',
	'_shared/lua/tt/p.lua': '_shared/zz/engine/p.lua',
	'_shared/lua/root.lua': '_shared/zz/engine/root.lua',
	'_shared/kk/page.js': '_shared/kk/page.js',
	'windows/oo/s.ahk': 'windows/nn/s.ahk',
	'windows/oo/t.ahk': 'windows/pp/t.ahk',
	'windows/tests/unit/u.ahk': 'windows/tests/unit/qq/u.ahk',
	'windows/tests/run.ahk': 'windows/tests/run.ahk'
};
const open = () =>
	planWorld(MOVES, { files: { '{docs}/x.md': '', 'rr/x.lua': '', '~/rr/x.lua': '' } });

table(test, open, [
	[
		'a path from the repository root',
		'{docs}/x.md',
		'see ~/linux/oo/a.lua.',
		'path: ~/linux/oo/a.lua => ~/linux/nn/deep/a.lua (repo; ~/linux/oo/a.lua)'
	],
	[
		'the same behind a slash that joins the root',
		'{docs}/x.md',
		'root .. "/~/linux/oo/a.lua"',
		'path: /~/linux/oo/a.lua => ~/linux/nn/deep/a.lua (repo; ~/linux/oo/a.lua)'
	],
	[
		'a path from its tree',
		'{docs}/x.md',
		'(linux/oo/a.lua)',
		'path: linux/oo/a.lua => ~/linux/nn/deep/a.lua (tree; ~/linux/oo/a.lua)'
	],
	[
		'the same behind a slash',
		'{docs}/x.md',
		'${TREES}/linux/oo/a.lua',
		'path: /linux/oo/a.lua => ~/linux/nn/deep/a.lua (tree; ~/linux/oo/a.lua)'
	],
	[
		'a path with the separators of Windows',
		'{docs}/x.md',
		'linux\\oo\\a.lua',
		'path: linux\\oo\\a.lua => ~/linux/nn/deep/a.lua (tree; ~/linux/oo/a.lua)'
	],
	[
		'the same escaped in a string',
		'{docs}/x.ps1',
		'"linux\\\\oo\\\\a.lua"',
		'path: linux\\\\oo\\\\a.lua => ~/linux/nn/deep/a.lua (tree; ~/linux/oo/a.lua)'
	],
	['a comment marker starts no path', '{docs}/x.md', '//linux/oo/a.lua'],
	[
		'an empty authority does',
		'{docs}/x.md',
		'file:///linux/oo/a.lua',
		'path: ///linux/oo/a.lua => ~/linux/nn/deep/a.lua (embedded; keeping ///; ~/linux/oo/a.lua)'
	],
	[
		'a bundle that embeds a tree keeps what precedes it',
		'{docs}/x.md',
		'App/Resources/linux/oo/a.lua',
		'path: App/Resources/linux/oo/a.lua => ~/linux/nn/deep/a.lua (embedded; keeping App/Resources/; ~/linux/oo/a.lua)'
	],
	[
		'a retired file is named as such',
		'{docs}/x.md',
		'linux/gg/a.lua',
		'path: linux/gg/a.lua => (retired) (tree; ~/linux/gg/a.lua; now ~/)'
	],
	['a file that stays needs nothing', '{docs}/x.md', '~/linux/kk/still.lua'],
	['a file nobody has needs nothing', '{docs}/x.md', '~/linux/kk/none.lua'],
	[
		'a path relative to a file outside the trees',
		'{tools}/zz/t.cjs',
		"'../../~/linux/oo/a.lua'",
		'path: ../../~/linux/oo/a.lua => ~/linux/nn/deep/a.lua (file; ~/linux/oo/a.lua)'
	],
	[
		'one from the folder of the file',
		PAGE,
		`'./${SRC}/linux/oo/a.lua'`,
		`path: ./${SRC}/linux/oo/a.lua => ~/linux/nn/deep/a.lua (file; ~/linux/oo/a.lua)`
	],
	[
		'a bare path is relative to no folder but a tree',
		PAGE,
		`'${SRC}/linux/oo/a.lua'`,
		`path: ${SRC}/linux/oo/a.lua => ~/linux/nn/deep/a.lua (embedded; keeping ${SRC}/; ~/linux/oo/a.lua)`
	],
	[
		'the same path twice is one rewrite',
		'{docs}/x.md',
		'linux/oo/a.lua linux/oo/a.lua',
		'path: linux/oo/a.lua => ~/linux/nn/deep/a.lua (tree; ~/linux/oo/a.lua)'
	]
]);

table(test, open, [
	[
		'a file never committed follows its folder',
		'{docs}/x.md',
		'~/linux/oo/made.lua',
		'path: ~/linux/oo/made.lua => ~/linux/nn/deep/made.lua (repo; ~/linux/oo)'
	],
	[
		'from its tree too',
		'{docs}/x.md',
		'linux/oo/made.lua',
		'path: linux/oo/made.lua => ~/linux/nn/deep/made.lua (tree; ~/linux/oo)'
	],
	[
		'inside a bundle too',
		'{docs}/x.md',
		'App/linux/oo/made.lua',
		'path: App/linux/oo/made.lua => ~/linux/nn/deep/made.lua (embedded; keeping App/; ~/linux/oo)'
	],
	[
		'as an argument of a shared resolver too',
		'{docs}/x.cjs',
		"shared('mm/made.json')",
		'path: mm/made.json => ~/_shared/zz/data/made.json (shared; ~/_shared/mm)'
	],
	['not when the folder scatters', '{docs}/x.md', '~/linux/ss/made.lua'],
	['not when the folder stays', '{docs}/x.md', '~/linux/kk/made.lua'],
	['not when no such folder exists', '{docs}/x.md', '~/linux/none/made.lua'],
	['a bare shared name does not', '~/linux/kk/still.lua', '"mm/made.json"'],
	[
		'nor a driver folder a shared resolver is given',
		'~/linux/kk/still.lua',
		'Paths.shared("oo/made.lua")'
	],
	['not from a bare name, which may be anything', '~/linux/kk/still.lua', '"oo/made.lua"'],
	[
		'not out of the old shared root, which has its own rule',
		'{docs}/x.md',
		'~/_shared/lua/made.lua',
		'shared-root: _shared/lua => _shared (~/_shared/lua)'
	]
]);

table(test, open, [
	[
		'a driver file names another from the driver root',
		'~/linux/kk/still.lua',
		'"oo/a.lua"',
		'path: oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)'
	],
	[
		'or from its own folder',
		'~/linux/oo/none.lua',
		'"a.lua"',
		'path: a.lua => ~/linux/nn/deep/a.lua (file; ~/linux/oo/a.lua)'
	],
	[
		'or by a climb',
		'~/linux/kk/still.lua',
		'"../oo/a.lua"',
		'path: ../oo/a.lua => ~/linux/nn/deep/a.lua (file; ~/linux/oo/a.lua)'
	],
	['a climb is relative to nothing else', '~/linux/kk/still.lua', '"./oo/a.lua"'],
	[
		'a shared file by its place under the shared root',
		'~/linux/kk/still.lua',
		'"mm/x.json"',
		'path: mm/x.json => ~/_shared/zz/data/x.json (shared; ~/_shared/mm/x.json)'
	],
	['the own file of the driver comes first', '~/linux/kk/still.lua', '"mm/both.json"'],
	[
		'unless a shared resolver takes it',
		'~/linux/kk/still.lua',
		'Paths.shared("mm/both.json")',
		'path: mm/both.json => ~/_shared/zz/data/both.json (shared; ~/_shared/mm/both.json)'
	],
	[
		'with a slash in front too',
		'~/linux/kk/still.lua',
		'Paths.shared("/mm/both.json")',
		'path: /mm/both.json => ~/_shared/zz/data/both.json (shared; ~/_shared/mm/both.json)'
	],
	[
		'a full path stays one, even there',
		'~/linux/kk/still.lua',
		'Paths.shared("~/linux/oo/a.lua")',
		'path: ~/linux/oo/a.lua => ~/linux/nn/deep/a.lua (repo; ~/linux/oo/a.lua)'
	],
	[
		'a shared Lua file from the old Lua root',
		'~/linux/kk/still.lua',
		'LUA .. "/tt/p.lua"',
		'path: /tt/p.lua => ~/_shared/zz/engine/p.lua (shared; ~/_shared/lua/tt/p.lua)'
	],
	['no other kind of file is read from there', '~/linux/kk/still.lua', 'LUA .. "/tt/p.json"'],
	['nor a path that climbs in the middle', '~/linux/kk/still.lua', 'LUA .. "/tt/../tt/p.lua"'],
	[
		'a shared file reads no second shared root',
		'~/_shared/kk/page.js',
		"'mm/x.json'",
		'path: mm/x.json => ~/_shared/zz/data/x.json (root; ~/_shared/mm/x.json)'
	]
]);

table(test, open, [
	[
		'a shared file names a driver file where all drivers move it alike',
		'~/_shared/kk/page.js',
		"'/ww/d.lua'",
		'path: /ww/d.lua => ~/macos/vv/d.lua (driver; ~/macos/ww/d.lua)'
	],
	[
		'whatever the length of their names',
		'~/_shared/kk/page.js',
		"'/ww/w.txt'",
		'path: /ww/w.txt => ~/windows/vv/w.txt (driver; ~/windows/ww/w.txt)'
	],
	['nor their order', '~/_shared/kk/page.js', "'/ww/v.txt'"],
	['not where the next one keeps it', '~/_shared/kk/page.js', "'/ww/g.lua'"],
	['not where two send it apart', '~/_shared/kk/page.js', "'/ww/h.lua'"],
	['not where one of them keeps it', '~/_shared/kk/page.js', "'/ww/e.lua'"],
	[
		'a retired one is named as such',
		'~/_shared/kk/page.js',
		"'/ww/f.lua'",
		'path: /ww/f.lua => (retired) (driver; ~/linux/ww/f.lua; now ~/)'
	],
	['a file every driver keeps needs nothing', '~/_shared/kk/page.js', "'/ww/still.lua'"],
	[
		'one only one driver has follows it',
		'~/_shared/kk/page.js',
		"'/oo/a.lua'",
		'path: /oo/a.lua => ~/linux/nn/deep/a.lua (driver; ~/linux/oo/a.lua)'
	],
	['a bare name is no driver file', '~/_shared/kk/page.js', "'/top.lua'"],
	['nor is a path from the own folder', '~/_shared/kk/page.js', "'./ww/d.lua'"],
	['a driver file does not name the file of another', '~/macos/ww/still.lua', '"oo/a.lua"'],
	[
		'a file of that name outside the trees is another',
		'~/linux/kk/still.lua',
		'ROOT .. "/rr/x.lua"',
		'path: /rr/x.lua => ~/linux/vv/x.lua (root; ~/linux/rr/x.lua)'
	],
	['a climb is none either', '~/_shared/kk/page.js', "'../ww/d.lua'"]
]);

table(test, open, [
	[
		'an include is relative to its file',
		'~/windows/oo/s.ahk',
		'#Include ..\\oo\\t.ahk',
		'path: ..\\oo\\t.ahk => ~/windows/pp/t.ahk (file; ~/windows/oo/t.ahk)'
	],
	[
		'through the name of the file it stands in',
		'~/windows/oo/s.ahk',
		'#Include %A_LineFile%\\..\\t.ahk',
		'path: %A_LineFile%\\..\\t.ahk => ~/windows/pp/t.ahk (file; after %A_LineFile%/../; ~/windows/oo/t.ahk)'
	],
	[
		'through the folder of the script',
		'~/windows/oo/s.ahk',
		'#Include %A_ScriptDir%\\t.ahk',
		'path: %A_ScriptDir%\\t.ahk => ~/windows/pp/t.ahk (file; after %A_ScriptDir%/; ~/windows/oo/t.ahk)'
	],
	[
		'which is unknown in a test another script includes',
		'~/windows/tests/unit/z.ahk',
		'#Include %A_ScriptDir%\\u.ahk'
	],
	[
		'but known in a test launched alone',
		'~/windows/tests/unit/z.ahk',
		'#SingleInstance Force\n#Include %A_ScriptDir%\\u.ahk',
		'path: %A_ScriptDir%\\u.ahk => ~/windows/tests/unit/qq/u.ahk (file; after %A_ScriptDir%/; ~/windows/tests/unit/u.ahk)'
	],
	['no other language has that folder', '~/windows/oo/z.txt', '%A_ScriptDir%\\t.ahk'],
	[
		'a lead names the driver root too',
		'~/windows/oo/s.ahk',
		'%A_ScriptDir%\\oo\\t.ahk',
		'path: %A_ScriptDir%\\oo\\t.ahk => ~/windows/pp/t.ahk (root; after %A_ScriptDir%/; ~/windows/oo/t.ahk)'
	],
	['never the shared root', '~/windows/oo/s.ahk', '%A_ScriptDir%\\mm\\x.json']
]);

table(test, open, [
	[
		'a tool of one driver names its files bare',
		'{tools}/zz/linux-x.cjs',
		"'oo/a.lua'",
		'path: oo/a.lua => ~/linux/nn/deep/a.lua (driver; ~/linux/oo/a.lua)'
	],
	['a bare name without a folder is not one', '{tools}/zz/linux-x.cjs', "'top.lua'"],
	[
		'the driver is read before a file of that name elsewhere',
		'{tools}/zz/linux-x.cjs',
		"'rr/x.lua'",
		'path: rr/x.lua => ~/linux/vv/x.lua (driver; ~/linux/rr/x.lua)'
	],
	[
		'a climb to the shared tree names it',
		'{tools}/zz/windows-x.cjs',
		"'../../_shared/mm/z.ahk'",
		'path: ../../_shared/mm/z.ahk => ~/_shared/zz/data/z.ahk (embedded; keeping ../../; ~/_shared/mm/z.ahk)'
	],
	['a tool of no driver names none', '{tools}/zz/x.cjs', "'oo/a.lua'"],
	[
		'a Windows tool names a suite file from the suite',
		'{tools}/zz/windows-x.cjs',
		"'unit/u.ahk'",
		'path: unit/u.ahk => ~/windows/tests/unit/qq/u.ahk (tests-relative; keeping ~/windows/tests; ~/windows/tests/unit/u.ahk)'
	],
	[
		'and a driver file by a climb out of it',
		'{tools}/zz/windows-x.cjs',
		"'../oo/s.ahk'",
		'path: ../oo/s.ahk => ~/windows/nn/s.ahk (tests-relative; keeping ~/windows/tests; ~/windows/oo/s.ahk)'
	],
	[
		'a climb out of the driver names the tree it lands in',
		'{tools}/zz/windows-x.cjs',
		"'../../linux/oo/s.ahk'",
		'path: ../../linux/oo/s.ahk => ~/linux/nn/deep/s.ahk (embedded; keeping ../../; ~/linux/oo)'
	],
	['another driver has no such suite', '{tools}/zz/linux-x.cjs', "'unit/u.ahk'"],
	[
		'a fake root named for the shared tree',
		'{tools}/zz/x.cjs',
		"'/owned-shared/mm/x.json'",
		'path: /owned-shared/mm/x.json => ~/_shared/zz/data/x.json (shared-alias; keeping /owned-shared/; ~/_shared/mm/x.json)'
	],
	[
		'or under a folder of its own',
		'{tools}/zz/x.cjs',
		"'/fake/shared/mm/x.json'",
		'path: /fake/shared/mm/x.json => ~/_shared/zz/data/x.json (shared-alias; keeping /fake/shared/; ~/_shared/mm/x.json)'
	],
	[
		'the shared tree itself is read first',
		'{tools}/zz/x.cjs',
		"'/a-shared/_shared/mm/x.json'",
		'path: /a-shared/_shared/mm/x.json => ~/_shared/zz/data/x.json (embedded; keeping /a-shared/; ~/_shared/mm/x.json)'
	],
	['not when the name only ends alike', '{tools}/zz/x.cjs', "'/fake/unshared/mm/x.json'"]
]);
