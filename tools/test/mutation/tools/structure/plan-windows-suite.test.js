// tools/test/mutation/tools/structure/plan-windows-suite.test.js

/**
 * ==============================================================================
 * MODULE: Paths In The Windows Suite
 * DESCRIPTION:
 * The Windows tests scan folders of the driver, climb out of their own, look a
 * source up by its name and match an include with an expression. Each of these
 * follows the file it reads, or the step is refused.
 * ==============================================================================
 */

import test from 'node:test';

import moves from '../lib/structure-plan-moves.cjs';
import worlds from '../lib/structure-plan-world.cjs';

const { planWorld, table } = worlds;
const open = () => planWorld(moves.LANGUAGES);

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
		`lua-module-quoted: Dir . "${'/..'.repeat(2)}\\y" => Dir . "${'/..'.repeat(4)}\\y" (~/windows/tests/unit/mover.ahk; now ~/windows/tests/unit/one/two/mover.ahk)`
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
