// tools/test/mutation/tools/structure/plan-other-languages.test.js

/**
 * ==============================================================================
 * MODULE: Paths In Shell, PowerShell, Python, Go And AutoHotkey
 * DESCRIPTION:
 * Each language joins a path its own way, and most count climbs from the file
 * that does it. When that file or its target moves, the climb is counted again
 * from the new place; when the new place cannot be spelled there, the step is
 * refused.
 * ==============================================================================
 */

import test from 'node:test';

import paths from '../../../../lib/paths.cjs';
import worlds from '../lib/structure-plan-world.cjs';

const { planWorld, table } = worlds;

const MOVES = {
	'linux/oo/a.lua': 'linux/nn/deep/a.lua',
	'linux/oo/b.sh': 'linux/nn/deep/b.sh',
	'linux/ss/a.lua': 'linux/tt/a.lua',
	'linux/ss/b.lua': 'linux/uu/b.lua',
	'linux/gg/a.lua': null,
	'linux/gg/b.lua': 'linux/ff/b.lua',
	'linux/away/a.lua': '_shared/zz/a.lua',
	'linux/still/s.lua': 'linux/still/s.lua',
	'linux/still/inner/i.lua': 'linux/still/moved/i.lua',
	'linux/still/run.sh': 'linux/still/run.sh',
	'linux/py/deep/m.py': 'linux/py/m.py',
	'linux/py/up.py': 'linux/py/more/deep/up.py',
	'linux/py/tool': 'linux/py/more/deep/tool',
	'linux/py2/m.py': 'linux/py3/m.py',
	'linux/py2/d.json': 'linux/py3/d.json',
	'linux/go/pkg3/z_test.go': 'linux/go/pkg4/z_test.go',
	'linux/still/fresh.ahk': 'linux/still/fresh.ahk',
	'windows/oo/solo.ahk': 'windows/nn/solo.ahk',
	'linux/still/renamed.ahk': 'linux/still/renamed.ahk',
	'_shared/gone/g.ahk': null,
	'windows/inner/a.ahk': 'windows/inner/deep/a.ahk',
	'windows/one/a.ahk': 'windows/one/a.ahk',
	'windows/one/b.ahk': 'windows/nn/one_b.ahk',
	'windows/text/t.txt': 'windows/text/t.txt',
	'windows/tests/unit/down/d.ahk': 'windows/tests/unit/d.ahk',
	'windows/tests/unit/side/s.ahk': 'windows/tests/unit/side2/s.ahk',
	'linux/py/data.json': 'linux/py/data.json',
	'linux/go/pkg/x_test.go': 'linux/net/go/pkg/x_test.go',
	'linux/go/pkg2/y_test.go': 'linux/go/pkg2/y_test.go',
	'_shared/mm/x.json': '_shared/aa/data/x.json',
	'_shared/mm/deep/y.json': '_shared/aa/data/deep/y.json',
	'_shared/kept/oo/a.ahk': '_shared/kept/oo/a.ahk',
	'_shared/lua/uu/r.lua': '_shared/zz/engine/r.lua',
	'_shared/kept/k.json': '_shared/kept/k.json',
	'_shared/lua/tt/p.lua': '_shared/zz/p.lua',
	'windows/oo/a.ahk': 'windows/nn/a.ahk',
	'windows/oo/renamed.ahk': 'windows/nn/fresh.ahk',
	'windows/oo/clash.ahk': 'windows/nn/same.ahk',
	'windows/other/same.ahk': 'windows/other/same.ahk',
	'windows/twice/dup.ahk': 'windows/nn/dup_1.ahk',
	'windows/again/dup.ahk': 'windows/again/dup.ahk',
	'windows/oo/gone.ahk': null,
	'windows/oo/away.ahk': '_shared/zz/away.ahk',
	'windows/keep/k.ahk': 'windows/keep/k.ahk',
	'windows/keep/l.ahk': 'windows/nn/l.ahk',
	'windows/keep/m.ahk': 'windows/nn/sub/m.ahk',
	'windows/keep/n.txt': 'windows/pp/n.txt',
	'windows/tests/unit/mover.ahk': 'windows/tests/unit/one/two/mover.ahk',
	'windows/tests/unit/still.ahk': 'windows/tests/unit/still.ahk',
	'windows/tests/unit/twin.ahk': 'windows/tests/unit/one/twin.ahk',
	'windows/tests/support/h.ahk': 'windows/tests/support/one/h.ahk',
	'windows/tests/loose/a.ahk': 'windows/tests/l1/a.ahk',
	'windows/tests/loose/b.ahk': 'windows/tests/l2/b.ahk',
	'windows/unit/twin.ahk': 'windows/nn/twin.ahk'
};
const open = () => planWorld(MOVES);

// The checkout from a script two folders deep, and from the trees.
const SRC_WIN = paths.TREES_REL.split('/').join('\\');
const SRC_PIECES = paths.TREES_REL.split('/')
	.map((name) => `'${name}'`)
	.join(', ');
const PS = '{tools}/zz/x.ps1';
const BASE = `$shared = Join-Path $PSScriptRoot '..\\..\\${SRC_WIN}\\_shared'\n`;
const LINUX = `$linux = Join-Path $PSScriptRoot '..\\..\\${SRC_WIN}\\linux'\n`;
const COMBINED = `$Base = [IO.Path]::Combine($RepoRoot, ${SRC_PIECES}, 'linux')\n`;

table(test, open, [
	[
		'a PowerShell path joined to a base',
		PS,
		`${BASE}Join-Path $shared 'mm\\x.json'`,
		"lua-module-quoted: Join-Path $shared 'mm\\x.json' => Join-Path $shared 'aa\\data\\x.json' (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)"
	],
	[
		'the name of a variable has no case',
		PS,
		`${BASE}Join-Path $Shared 'mm\\x.json'`,
		"lua-module-quoted: Join-Path $Shared 'mm\\x.json' => Join-Path $Shared 'aa\\data\\x.json' (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)"
	],
	[
		'a folder too',
		PS,
		`${BASE}Join-Path $shared 'mm'`,
		"lua-module-quoted: Join-Path $shared 'mm' => Join-Path $shared 'aa\\data' (~/_shared/mm; now ~/_shared/aa/data)"
	],
	['a path that stays', PS, `${BASE}Join-Path $shared 'kept\\k.json'`],
	['an unknown base', PS, "Join-Path $other 'mm\\x.json'"],
	['a scattered folder is left', PS, `${LINUX}Join-Path $linux 'ss'`],
	[
		'a file that leaves the base is refused',
		PS,
		`${LINUX}Join-Path $linux 'away\\a.lua'`,
		"dir-split: Join-Path $linux 'away\\a.lua' => (split) (~/linux/away/a.lua)"
	],
	['another language has no such join', '{tools}/zz/x.txt', `${LINUX}Join-Path $linux 'oo\\a.lua'`],
	[
		'the pieces of a combined path',
		PS,
		`${COMBINED}[IO.Path]::Combine($Base, 'oo', 'a.lua')`,
		"lua-module-quoted: [IO.Path]::Combine($Base, 'oo', 'a.lua') => [IO.Path]::Combine($Base, 'nn', 'deep', 'a.lua') (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	[
		'whatever the case',
		PS,
		`${COMBINED}[io.path]::combine($base, 'oo')`,
		"lua-module-quoted: [io.path]::combine($base, 'oo') => [IO.Path]::Combine($base, 'nn', 'deep') (~/linux/oo; now ~/linux/nn/deep)"
	],
	[
		'on a base joined the other way',
		PS,
		`${LINUX}[IO.Path]::Combine($linux, 'oo', 'a.lua')`,
		"lua-module-quoted: [IO.Path]::Combine($linux, 'oo', 'a.lua') => [IO.Path]::Combine($linux, 'nn', 'deep', 'a.lua') (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	['on an unknown base', PS, "[IO.Path]::Combine($other, 'oo', 'a.lua')"],
	['a file that stays', PS, `${COMBINED}[IO.Path]::Combine($Base, 'still', 's.lua')`],
	['a scattered folder', PS, `${COMBINED}[IO.Path]::Combine($Base, 'ss')`],
	[
		'a file that leaves the base',
		PS,
		`${COMBINED}[IO.Path]::Combine($Base, 'away', 'a.lua')`,
		"dir-split: [IO.Path]::Combine($Base, 'away', 'a.lua') => (split) (~/linux/away/a.lua)"
	]
]);

const PY = '~/linux/py/deep/m.py';
table(test, open, [
	[
		'a Python climb is counted from the new place',
		PY,
		'p = Path(__file__).parent.parent / "data.json"',
		'lua-module-quoted: Path(__file__).parent.parent / "data.json" => Path(__file__).parent / "data.json" (~/linux/py/data.json; now ~/linux/py/data.json)'
	],
	[
		'with a number too',
		PY,
		"p = Path(__file__).resolve().parents[1] / 'data.json'",
		"lua-module-quoted: Path(__file__).resolve().parents[1] / 'data.json' => Path(__file__).resolve().parents[0] / 'data.json' (~/linux/py/data.json; now ~/linux/py/data.json)"
	],
	[
		'the target moves as well',
		PY,
		'p = Path(__file__).absolute().parents[3] / "_shared/mm/x.json"',
		'path: _shared/mm/x.json => ~/_shared/aa/data/x.json (tree; ~/_shared/mm/x.json)',
		'lua-module-quoted: Path(__file__).absolute().parents[3] / "_shared/mm/x.json" => Path(__file__).absolute().parents[2] / "_shared/aa/data/x.json" (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)'
	],
	[
		'a target that moves alone',
		'~/linux/py/none.py',
		'p = Path(__file__).parents[2] / "_shared/mm/x.json"',
		'path: _shared/mm/x.json => ~/_shared/aa/data/x.json (tree; ~/_shared/mm/x.json)',
		'lua-module-quoted: Path(__file__).parents[2] / "_shared/mm/x.json" => Path(__file__).parents[2] / "_shared/aa/data/x.json" (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)'
	],
	[
		'a path that stays, however it is spelled',
		'~/linux/py/none.py',
		'p = Path(__file__).parents[1] / "py/data.json"'
	],
	[
		'the file and its target move together',
		'~/linux/py2/m.py',
		'p = Path(__file__).parent / "d.json"',
		'path: d.json => ~/linux/py3/d.json (file; ~/linux/py2/d.json)'
	],
	['a target nobody has', PY, 'p = Path(__file__).parent / "none.json"'],
	['a scattered folder', PY, 'p = Path(__file__).parents[2] / "ss"'],
	['nothing moves', '~/linux/py/none.py', 'p = Path(__file__).parent / "data.json"'],
	[
		'a script known by its first line',
		'~/linux/py/none',
		'#!/usr/bin/env python3\np = Path(__file__).parents[2] / "_shared/mm/x.json"',
		'path: _shared/mm/x.json => ~/_shared/aa/data/x.json (tree; ~/_shared/mm/x.json)',
		'lua-module-quoted: Path(__file__).parents[2] / "_shared/mm/x.json" => Path(__file__).parents[2] / "_shared/aa/data/x.json" (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)'
	],
	[
		'no other script',
		'~/linux/py/none',
		'#!/bin/sh\np = Path(__file__).parents[2] / "_shared/mm/x.json"',
		'path: _shared/mm/x.json => ~/_shared/aa/data/x.json (tree; ~/_shared/mm/x.json)'
	],
	[
		'a bare anchor keeps its folder',
		'~/linux/py/up.py',
		'ROOT = Path(__file__).resolve().parents[1]',
		'lua-module-quoted: Path(__file__).resolve().parents[1] => Path(__file__).resolve().parents[3] (~/linux/py/up.py; now ~/linux/py/more/deep/up.py)'
	],
	[
		'with names too',
		'~/linux/py/up.py',
		'ROOT = Path(__file__).parent.parent\n',
		'lua-module-quoted: Path(__file__).parent.parent => Path(__file__).parent.parent.parent.parent (~/linux/py/up.py; now ~/linux/py/more/deep/up.py)'
	],
	[
		'its own folder is the one it stood in',
		'~/linux/py/up.py',
		'ROOT = Path(__file__).parent',
		'lua-module-quoted: Path(__file__).parent => Path(__file__).parent.parent.parent (~/linux/py/up.py; now ~/linux/py/more/deep/up.py)'
	],
	['a folder it leaves is left', PY, 'ROOT = Path(__file__).parent'],
	['an anchor in a file that stays', '~/linux/py/none.py', 'ROOT = Path(__file__).parents[1]'],
	['an anchor that comes out the same', '~/linux/py2/m.py', 'ROOT = Path(__file__).parents[1]'],
	[
		'an anchor of a script known by its first line',
		'~/linux/py/tool',
		'#!/usr/bin/env python3\nROOT = Path(__file__).parents[1]',
		'lua-module-quoted: Path(__file__).parents[1] => Path(__file__).parents[3] (~/linux/py/tool; now ~/linux/py/more/deep/tool)'
	],
	['of no other script', '~/linux/py/tool', '#!/bin/sh\nROOT = Path(__file__).parents[1]'],
	['a climb over everything', '~/linux/py/up.py', 'ROOT = Path(__file__).parents[9]'],
	[
		'pieces joined with a slash',
		'{tools}/zz/x.py',
		'p = ROOT / "linux" / "oo" / "a.lua"',
		'join: "linux" / "oo" / "a.lua" => "linux" / "nn" / "deep" / "a.lua" (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)'
	],
	[
		'pieces before the tree are kept',
		'{tools}/zz/x.py',
		"p = ROOT / 'x' / 'linux' / 'oo'",
		"join: 'x' / 'linux' / 'oo' => 'x' / 'linux' / 'nn' / 'deep' (~/linux/oo; now ~/linux/nn/deep)"
	],
	[
		'pieces joined with commas',
		'{tools}/zz/x.py',
		'os.path.join(root, "linux", "oo", "a.lua")',
		'join: "linux", "oo", "a.lua" => "linux", "nn", "deep", "a.lua" (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)',
		'join: os.path.join(root, "linux", "oo", "a.lua" => os.path.join(root, "linux", "nn", "deep", "a.lua" (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)'
	],
	['a tree alone', '{tools}/zz/x.py', 'p = ROOT / "linux"'],
	['no tree', '{tools}/zz/x.py', 'p = ROOT / "oo" / "a.lua"'],
	[
		'a scattered folder in pieces is refused',
		'{tools}/zz/x.py',
		'p = ROOT / "linux" / "ss"',
		'dir-split: / "linux" / "ss" => (split) (~/linux/ss)'
	],
	[
		'a retired target of a climb is refused',
		PY,
		'p = Path(__file__).parents[2] / "gg/a.lua"',
		'path: gg/a.lua => (retired) (root; ~/linux/gg/a.lua; now ~/)',
		'dir-split: Path(__file__).parents[2] / "gg/a.lua" => (split) (~/linux/gg/a.lua)'
	],
	['but left in a comment', '{tools}/zz/x.py', '# p = ROOT / "linux" / "ss"'],
	['pieces that stay', '{tools}/zz/x.py', 'p = ROOT / "linux" / "py" / "data.json"'],
	['pieces nobody has', '{tools}/zz/x.py', 'p = ROOT / "linux" / "none"'],
	[
		'a module of the old shared root in pieces',
		'{tools}/zz/x.py',
		'p = ROOT / "_shared" / "lua" / "uu" / "r.lua"',
		'join: "_shared" / "lua" / "uu" / "r.lua" => "_shared" / "zz" / "engine" / "r.lua" (~/_shared/lua/uu/r.lua; now ~/_shared/zz/engine/r.lua)'
	],
	[
		'a folder of it',
		'{tools}/zz/x.py',
		'p = ROOT / "_shared" / "lua" / "uu"',
		'join: "_shared" / "lua" / "uu" => "_shared" / "zz" / "engine" (~/_shared/lua/uu; now ~/_shared/zz/engine)'
	],
	[
		'a file it never held',
		'{tools}/zz/x.py',
		'p = ROOT / "_shared" / "lua" / "none.lua"',
		'join: "_shared" / "lua" / "none.lua" => "_shared" / "none.lua" (~/_shared/none.lua; now ~/_shared/none.lua)'
	],
	[
		'the root itself',
		'{tools}/zz/x.py',
		'p = ROOT / "_shared" / "lua"',
		'join: "_shared" / "lua" => "_shared" (~/_shared/lua; now ~/_shared)'
	],
	['a folder of that name elsewhere', '{tools}/zz/x.py', 'p = ROOT / "linux" / "lua" / "none.lua"'],
	[
		'a retired file in pieces is refused',
		'{tools}/zz/x.py',
		'p = ROOT / "linux" / "gg" / "a.lua"',
		'dir-split: / "linux" / "gg" / "a.lua" => (split) (~/linux/gg/a.lua)'
	],
	[
		'with a wildcard',
		'{tools}/zz/x.py',
		'p = ROOT / "_shared" / "lua" / "?.lua"',
		'join: "_shared" / "lua" / "?.lua" => "_shared" / "?.lua" (~/_shared/?.lua; now ~/_shared/?.lua)'
	],
	['no other language', '{tools}/zz/x.txt', 'p = ROOT / "linux" / "oo" / "a.lua"']
]);

const SH = '~/linux/still/run.sh';
table(test, open, [
	[
		'a shell path on the folder of the script',
		SH,
		'sh "$SCRIPT_DIR/inner/i.lua"',
		'lua-module-quoted: $SCRIPT_DIR/inner/i.lua => $SCRIPT_DIR/moved/i.lua (file; ~/linux/still/inner/i.lua; now ~/linux/still/moved/i.lua)'
	],
	[
		'on the driver root',
		SH,
		'sh "$DRIVER/oo/b.sh"',
		'lua-module-quoted: $DRIVER/oo/b.sh => $DRIVER/nn/deep/b.sh (root; ~/linux/oo/b.sh; now ~/linux/nn/deep/b.sh)'
	],
	['a file that stays', SH, 'sh "$DRIVER/still/s.lua"'],
	['a retired one', SH, 'sh "$DRIVER/gg/a.lua"'],
	['one that leaves the driver', SH, 'sh "$DRIVER/away/a.lua"'],
	['a longer path', SH, 'sh "$DRIVER/oo/b.sh/x"'],
	['a shared file has no driver', '~/_shared/x.sh', 'sh "$DRIVER/oo/b.sh"'],
	['another language', '~/linux/still/run.txt', 'sh "$DRIVER/oo/b.sh"'],
	[
		'a shell folder on a variable that holds the root',
		SH,
		'cp -r "$driver_root/oo" "$1/oo"',
		'lua-module-quoted: $driver_root/oo => $driver_root/nn/deep (~/linux/oo; now ~/linux/nn/deep)',
		'lua-module-quoted: $1/oo => $1/nn/deep (~/linux/oo; now ~/linux/nn/deep)'
	],
	[
		'on the folder of the script',
		SH,
		'cp -r "$HERE/inner"',
		'lua-module-quoted: $HERE/inner => $HERE/moved (~/linux/still/inner; now ~/linux/still/moved)'
	],
	['on any other variable', SH, 'cp -r "$dest/oo"'],
	['on a scratch folder', SH, 'root=$(mktemp -d)\ncp -r "$root/oo"'],
	[
		'a scratch folder of another name',
		SH,
		'my_root=$(mktemp -d)\ncp -r "$root/oo"',
		'lua-module-quoted: $root/oo => $root/nn/deep (~/linux/oo; now ~/linux/nn/deep)'
	],
	['a scattered folder', SH, 'cp -r "$root/ss"'],
	['a folder that stays', SH, 'cp -r "$root/still"'],
	['a longer name', SH, 'cp -r "$root/oo.txt"'],
	['another language joins no folder', '~/linux/still/run.txt', 'cp -r "$driver_root/oo"'],
	[
		'a tool’s command on the root of its driver',
		'{tools}/linux/x.sh',
		'run "$3/oo/a.lua" "$ROOT/oo/b.sh"',
		'lua-module-quoted: $3/oo/a.lua => $3/nn/deep/a.lua (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)',
		'lua-module-quoted: $ROOT/oo/b.sh => $ROOT/nn/deep/b.sh (~/linux/oo/b.sh; now ~/linux/nn/deep/b.sh)'
	],
	['of no driver', '{tools}/zz/x.sh', 'run "$3/oo/a.lua"'],
	[
		'of a file that stays, retires, leaves or is not',
		'{tools}/linux/x.sh',
		'run "$3/still/s.lua" "$3/gg/a.lua" "$3/away/a.lua" "$3/oo/none.lua"'
	]
]);

table(test, open, [
	[
		'a Go path climbs from its package, which moves',
		'~/linux/go/pkg/x_test.go',
		'filepath.Join("..", "..", "still", "s.lua")',
		'join: filepath.Join("..", "..", "still", "s.lua" => filepath.Join("..", "..", "..", "still", "s.lua" (~/linux/still/s.lua; now ~/linux/still/s.lua)'
	],
	[
		'the target moves too',
		'~/linux/go/pkg/x_test.go',
		'filepath.Join("..", "..", "oo", "a.lua")',
		'join: filepath.Join("..", "..", "oo", "a.lua" => filepath.Join("..", "..", "..", "nn", "deep", "a.lua" (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)'
	],
	[
		'the target alone',
		'~/linux/go/pkg2/y_test.go',
		'filepath.Join("..", "..", "oo", "a.lua")',
		'join: filepath.Join("..", "..", "oo", "a.lua" => filepath.Join("..", "..", "nn", "deep", "a.lua" (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)'
	],
	['nothing moves', '~/linux/go/pkg2/y_test.go', 'filepath.Join("..", "..", "still", "s.lua")'],
	[
		'the climb comes out the same',
		'~/linux/go/pkg/x_test.go',
		'filepath.Join("..", "pkg", "x_test.go")',
		'path: x_test.go => ~/linux/net/go/pkg/x_test.go (file; ~/linux/go/pkg/x_test.go)',
		'join: filepath.Join("..", "pkg", "x_test.go" => filepath.Join("x_test.go" (~/linux/go/pkg/x_test.go; now ~/linux/net/go/pkg/x_test.go)'
	],
	[
		'a package that moves aside',
		'~/linux/go/pkg3/z_test.go',
		'filepath.Join("..", "..", "still", "s.lua")'
	],
	[
		'a path spelled the long way in a package that stays',
		'~/linux/go/pkg2/y_test.go',
		'filepath.Join("..", "pkg2", "y_test.go")'
	],
	[
		'a scattered folder or a retired file is refused',
		'~/linux/go/pkg2/y_test.go',
		'filepath.Join("..", "..", "ss") + filepath.Join("..", "..", "gg", "a.lua")',
		'join-split: filepath.Join("..", "..", "ss" => (split) (~/linux/ss)',
		'join-split: filepath.Join("..", "..", "gg", "a.lua" => (split) (~/linux/gg/a.lua)'
	],
	['another call', '~/linux/go/pkg/x_test.go', 'path.Join("..", "..", "oo", "a.lua")'],
	['a path that does not climb', '~/linux/go/pkg/x_test.go', 'filepath.Join("oo", "a.lua")'],
	['another language', '~/linux/go/pkg/x_test.txt', 'filepath.Join("..", "..", "oo", "a.lua")']
]);

const AHK = '~/windows/tests/unit/still.ahk';
const MOVER = '~/windows/tests/unit/mover.ahk';
table(test, open, [
	[
		'a scan of a folder that empties reads its new home',
		AHK,
		'_DriverDirConcat("oo")',
		'lua-module-quoted: _DriverDirConcat("oo") => _DriverDirConcat("nn") (~/windows/oo)'
	],
	[
		'one that keeps files reads both',
		AHK,
		'_DriverDirConcat("keep")',
		'lua-module-quoted: _DriverDirConcat("keep") => _DriverDirsConcat("keep", "nn") (~/windows/keep)'
	],
	[
		'the others of the call are kept',
		AHK,
		'_DriverDirsConcat("other", "keep/")',
		'lua-module-quoted: _DriverDirsConcat("other", "keep/") => _DriverDirsConcat("other", "keep", "nn") (~/windows/other)'
	],
	['one that stays needs nothing', AHK, '_DriverDirConcat("other")'],
	['however the call is written', AHK, '_DriverDirsConcat("other",  "again")'],
	['one whose files move within it', AHK, '_DriverDirConcat("inner")'],
	[
		'one that loses a single file reads both',
		AHK,
		'_DriverDirConcat("one")',
		'lua-module-quoted: _DriverDirConcat("one") => _DriverDirsConcat("one", "nn") (~/windows/one)'
	],
	['the new home may be in the call already', AHK, '_DriverDirsConcat("one", "nn")'],
	[
		'a folder without a script is kept',
		AHK,
		'_DriverDirsConcat("text", "oo")',
		'lua-module-quoted: _DriverDirsConcat("text", "oo") => _DriverDirsConcat("text", "nn") (~/windows/text)'
	],
	['a text of the driver scans nothing', '~/windows/tests/x.txt', '_DriverDirConcat("oo")'],
	['a scan outside the driver', '~/linux/x.ahk', '_DriverDirConcat("oo")'],
	['another scan', AHK, '_OtherDirConcat("oo")'],
	[
		'the name in the call is no folder reference',
		AHK,
		'_DriverDirConcat("tests/loose")',
		'lua-module-quoted: _DriverDirConcat("tests/loose") => _DriverDirsConcat("tests/l1", "tests/l2") (~/windows/tests/loose)'
	],
	[
		'a climb from the suite to a driver file',
		AHK,
		'TestsRoot . "/../oo/a.ahk"',
		'lua-module-quoted: TestsRoot . "/../oo/a.ahk" => TestsRoot . "/../nn/a.ahk" (~/windows/oo/a.ahk; now ~/windows/nn/a.ahk)'
	],
	[
		'with the other separator',
		AHK,
		'TestsRoot . "\\..\\oo\\a.ahk"',
		'lua-module-quoted: TestsRoot . "\\..\\oo\\a.ahk" => TestsRoot . "\\..\\nn\\a.ahk" (~/windows/oo/a.ahk; now ~/windows/nn/a.ahk)'
	],
	[
		'a file its own folder has too',
		AHK,
		'TestsRoot . "/../unit/twin.ahk"',
		'path: /../unit/twin.ahk => ~/windows/tests/unit/one/twin.ahk (file; ~/windows/tests/unit/twin.ahk)'
	],
	[
		'a file that stays, retires or leaves',
		AHK,
		'T . "/../other/same.ahk" T . "/../oo/gone.ahk" T . "/../oo/away.ahk"'
	],
	['outside the suite', '~/windows/keep/deep/z.ahk', 'TestsRoot . "/../oo/a.ahk"'],
	['in a text of the suite', '~/windows/tests/unit/x.txt', 'TestsRoot . "/../oo/a.ahk"']
]);

table(test, open, [
	[
		'a climb from the file’s own folder',
		MOVER,
		'SplitPath(A_LineFile, , &Dir)\nx := Dir . "/../..\\y"',
		'lua-module-quoted: Dir . "/../..\\y" => Dir . "/../../../..\\y" (~/windows/tests/unit/mover.ahk; now ~/windows/tests/unit/one/two/mover.ahk)'
	],
	[
		'and nothing after',
		MOVER,
		'SplitPath( A_LineFile, , &Dir )\nx := Dir . "\\.."',
		'lua-module-quoted: Dir . "\\.." => Dir . "\\..\\..\\.." (~/windows/tests/unit/mover.ahk; now ~/windows/tests/unit/one/two/mover.ahk)'
	],
	[
		'the same folder twice',
		MOVER,
		'SplitPath(A_LineFile, , &Dir)\nSplitPath(A_LineFile, , &Dir)\nx := Dir . "/.."',
		'lua-module-quoted: Dir . "/.." => Dir . "/../../.." (~/windows/tests/unit/mover.ahk; now ~/windows/tests/unit/one/two/mover.ahk)'
	],
	['another variable', MOVER, 'SplitPath(A_LineFile, , &Dir)\nx := Other . "/.."'],
	[
		'a climb to the folder the file now stands in',
		'~/windows/tests/unit/down/d.ahk',
		'SplitPath(A_LineFile, , &Dir)\nx := Dir . "/.."'
	],
	[
		'a climb that gets shorter',
		'~/windows/tests/unit/down/d.ahk',
		'SplitPath(A_LineFile, , &Dir)\nx := Dir . "/../.."',
		'lua-module-quoted: Dir . "/../.." => Dir . "/.." (~/windows/tests/unit/down/d.ahk; now ~/windows/tests/unit/d.ahk)'
	],
	[
		'a climb that comes out the same',
		'~/windows/tests/unit/side/s.ahk',
		'SplitPath(A_LineFile, , &Dir)\nx := Dir . "/.."'
	],
	[
		'another language splits no path',
		'~/linux/oo/b.sh',
		'SplitPath(A_LineFile, , &Dir)\nx := Dir . "/.."'
	],
	['a file that stays', AHK, 'SplitPath(A_LineFile, , &Dir)\nx := Dir . "/.."'],
	[
		'a climb over everything',
		MOVER,
		`SplitPath(A_LineFile, , &Dir)\nx := Dir . "${'/..'.repeat(9)}"`
	],
	[
		'the script’s folder in a test the suite includes',
		AHK,
		'A_ScriptDir . "\\..\\oo\\a.ahk"',
		'lua-module-quoted: A_ScriptDir . "\\..\\oo\\a.ahk" => A_ScriptDir . "\\..\\nn\\a.ahk" (~/windows/oo/a.ahk; now ~/windows/nn/a.ahk)',
		'ahk-scriptdir: A_ScriptDir . "\\..\\oo\\a.ahk" => A_ScriptDir . "\\..\\nn\\a.ahk" (~/windows/oo/a.ahk; now ~/windows/nn/a.ahk)'
	],
	[
		'a folder keeps its last separator',
		AHK,
		"A_ScriptDir . '\\..\\tests\\support\\'",
		"ahk-scriptdir: A_ScriptDir . '\\..\\tests\\support\\' => A_ScriptDir . '\\support\\one\\' (~/windows/tests/support; now ~/windows/tests/support/one)"
	],
	[
		'a retired file is refused',
		AHK,
		'A_ScriptDir . "\\..\\oo\\gone.ahk"',
		'dir-split: A_ScriptDir . "\\..\\oo\\gone.ahk" => (split) (~/windows/oo/gone.ahk)'
	],
	[
		'a folder that empties and scatters too',
		AHK,
		'A_ScriptDir . "\\..\\tests\\loose\\"',
		'dir-split: A_ScriptDir . "\\..\\tests\\loose\\" => (split) (~/windows/tests/loose)'
	],
	['one that keeps files does not', AHK, 'A_ScriptDir . "\\..\\keep\\"'],
	['a file that stays', AHK, 'A_ScriptDir . "\\..\\other\\same.ahk"'],
	[
		'a script of its own folder',
		'~/windows/keep/k.ahk',
		'A_ScriptDir . "\\..\\oo\\a.ahk"',
		'path: \\..\\oo\\a.ahk => ~/windows/nn/a.ahk (file; ~/windows/oo/a.ahk)'
	]
]);

table(test, open, [
	[
		'a production file found by its name',
		AHK,
		'_DriverFileSource("renamed.ahk")',
		'lua-module-quoted: "renamed.ahk" => "fresh.ahk" (~/windows/oo/renamed.ahk; now ~/windows/nn/fresh.ahk)'
	],
	['one that keeps its name', AHK, '_DriverFileSource("solo.ahk")'],
	[
		'one whose new name another has',
		AHK,
		'_DriverFileSource("clash.ahk")',
		'dir-split: "clash.ahk" => (split) (~/windows/oo/clash.ahk)'
	],
	[
		'the other one, which then shares it',
		AHK,
		'_DriverFileSource("same.ahk")',
		'dir-split: "same.ahk" => (split) (~/windows/other/same.ahk)'
	],
	['a name two files have', AHK, '_DriverFileSource("dup.ahk")'],
	['a retired file', AHK, '_DriverFileSource("gone.ahk")'],
	['a file of the suite is not one', AHK, 'f("h.ahk")'],
	['outside the driver', '~/linux/x.ahk', '_DriverFileSource("renamed.ahk")'],
	['in a text of the driver too', '~/windows/still.txt', '_DriverFileSource("renamed.ahk")'],
	[
		'an include in a regular expression',
		AHK,
		'"im)^#Include\\s+oo/a\\.ahk\\s*$"',
		'path-regex: oo/a\\.ahk => nn/a\\.ahk (~/windows/oo/a.ahk; now ~/windows/nn/a.ahk)'
	],
	[
		'of a file that retires, leaves or stays',
		AHK,
		'"oo/gone\\.ahk" "oo/away\\.ahk" "other/same\\.ahk"'
	],
	['of a longer path', AHK, '"x/oo/a\\.ahk"'],
	['in a text of the driver', '~/windows/still.txt', '"oo/a\\.ahk"'],
	['outside the driver as well', '~/linux/x.ahk', '"im)^#Include\\s+oo/a\\.ahk"'],
	[
		'with a climb to the shared tree',
		AHK,
		'"\\.\\./_shared/mm/x\\.json"',
		'path-regex: \\.\\./_shared/mm/x\\.json => \\.\\./_shared/aa/data/x\\.json (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)'
	],
	[
		'with a climb out of the suite',
		AHK,
		'"\\.\\./oo/a\\.ahk"',
		'path-regex: \\.\\./oo/a\\.ahk => \\.\\./nn/a\\.ahk (~/windows/oo/a.ahk; now ~/windows/nn/a.ahk)'
	],
	['with a climb that names nothing', AHK, '"\\.\\./none/a\\.ahk"'],
	['to a file that leaves the driver', AHK, '"\\.\\./oo/away\\.ahk"'],
	['to a retired shared file', AHK, '"\\.\\./_shared/gone/g\\.ahk"'],
	['in a text of the driver as well', '~/windows/still.txt', '"\\.\\./_shared/mm/x\\.json"'],
	[
		'to a file that stays, or retires',
		AHK,
		'"\\.\\./_shared/kept/k\\.json" "\\.\\./oo/gone\\.ahk"'
	],
	['in a shared file', '~/_shared/x.ahk', '"\\.\\./_shared/mm/x\\.json"']
]);

table(test, open, [
	[
		'a glob follows its folder',
		'{docs}/x.md',
		'"~/linux/oo/*.lua"',
		'dir: ~/linux/oo => ~/linux/nn/deep (repo; ~/linux/oo)',
		'source-check: "~/linux/oo/*.lua" => "~/linux/nn/deep/*.lua" (repo; ~/linux/oo; now ~/linux/nn/deep)'
	],
	[
		'from its tree',
		'{docs}/x.md',
		"'linux/oo/b_?.sh'",
		"source-check: 'linux/oo/b_?.sh' => 'linux/nn/deep/b_?.sh' (tree; ~/linux/oo; now ~/linux/nn/deep)"
	],
	[
		'inside a bundle',
		'{docs}/x.md',
		'"App/linux/oo/*.lua"',
		'dir: App/linux/oo => ~/linux/nn/deep (embedded; keeping App/; ~/linux/oo)',
		'source-check: "App/linux/oo/*.lua" => "App/linux/nn/deep/*.lua" (embedded; keeping App/; ~/linux/oo; now ~/linux/nn/deep)'
	],
	['not a bare name', '~/linux/still/s.lua', '"oo/deep/*.lua"'],
	[
		'nor one that names a folder of the driver',
		'~/linux/still/s.lua',
		'"still/inner/*.lua"',
		'dir: still/inner => ~/linux/still/moved (root; ~/linux/still/inner)'
	],
	[
		'not a scattered folder',
		'{docs}/x.md',
		'"linux/ss/*.lua"',
		'dir-split-prose: linux/ss => (split) (tree; ~/linux/ss)'
	],
	['not one that stays', '{docs}/x.md', '"linux/still/*.lua"'],
	[
		'nor the old shared root, which would widen',
		'{docs}/x.md',
		'"_shared/lua/*.lua"',
		'shared-root: _shared/lua => _shared (~/_shared/lua)',
		'dir: _shared/lua => ~/_shared (tree; ~/_shared/lua)'
	],
	['nor a glob in the folder part', '{docs}/x.md', '"linux/*/a.lua"']
]);
