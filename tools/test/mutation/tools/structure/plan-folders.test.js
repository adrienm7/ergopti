// tools/test/mutation/tools/structure/plan-folders.test.js

/**
 * ==============================================================================
 * MODULE: A Folder Named As A Whole
 * DESCRIPTION:
 * A folder whose files leave together is renamed wherever it is named. One whose
 * files scatter has no single new name: a sentence gets the nearest folder that
 * holds them all, a list of folders one line per new home, and live code that
 * neither can serve is refused rather than guessed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { at, long, openPlan, planWorld, table } = worlds;

const MOVES = {
	// Leaves whole.
	'linux/oo/a.lua': 'linux/nn/deep/a.lua',
	'linux/oo/sub/b.lua': 'linux/nn/deep/sub/b.lua',
	'linux/oo/sub/more/c.lua': 'linux/nn/deep/sub/more/c.lua',
	// Scatters over the driver, and nothing stays.
	'linux/ss/a.lua': 'linux/tt/a.lua',
	'linux/ss/b.lua': 'linux/uu/b.lua',
	// Scatters below one new folder.
	'linux/hh/pp/a.lua': 'linux/zz/qq/a.lua',
	'linux/hh/pp/b.lua': 'linux/zz/rr/b.lua',
	// Scatters, and keeps a file.
	'linux/kk/a.lua': 'linux/kk/a.lua',
	'linux/kk/b.lua': 'linux/tt/kk_b.lua',
	'linux/kk/c.lua': 'linux/cc/kk_c.lua',
	'linux/kk/d.lua': 'linux/tt/sub/kk_d.lua',
	'linux/vv/deep/a.lua': 'linux/vv/deep/a.lua',
	'linux/vv/b.lua': 'linux/tt/vv_b.lua',
	// Scatters inside itself.
	'linux/ii/a.lua': 'linux/ii/xx/a.lua',
	'linux/ii/b.lua': 'linux/ii/yy/b.lua',
	// Loses a file no other folder gets.
	'linux/gg/a.lua': null,
	'linux/gg/b.lua': 'linux/ff/b.lua',
	'linux/gg/sub/c.lua': null,
	'linux/all/gone.lua': null,
	// Scatters over two trees.
	'linux/xx/a.lua': 'linux/tt/xx_a.lua',
	'linux/xx/b.lua': '_shared/aa/engine/xx_b.lua',
	// Data and code part.
	'linux/dd/a.lua': 'linux/tt/dd_a.lua',
	'linux/dd/b.lua': 'linux/uu/dd_b.lua',
	'linux/dd/c.json': 'linux/ff/dd_c.json',
	'linux/ee/a.lua': 'linux/tt/ee_a.lua',
	'linux/ee/b.json': 'linux/uu/ee_b.json',
	'linux/jj/a.json': 'linux/tt/a.json',
	'linux/jj/b.json': 'linux/uu/b.json',
	'linux/tests/unit/ll/test_a.lua': 'linux/tests/unit/mm/test_a.lua',
	'linux/tests/unit/ll/test_b.lua': 'linux/tests/unit/nn/test_b.lua',
	'linux/still/x.lua': 'linux/still/x.lua',
	'macos/still/x.lua': 'macos/still/x.lua',
	'_shared/mm/x.json': '_shared/aa/data/x.json',
	'_shared/mm/deep/y.json': '_shared/aa/data/deep/y.json',
	'linux/mm/z.json': 'linux/bb/z.json',
	'_shared/qq/a.json': '_shared/aa/qq_a.json',
	'_shared/qq/b.json': '_shared/bb/qq_b.json',
	'_shared/pp/a.json': '_shared/aa/xx/pp_a.json',
	'_shared/pp/b.json': '_shared/aa/yy/pp_b.json',
	'windows/mm/deep/z.ahk': 'windows/bb/deep/z.ahk',
	'windows/oo/sub/a.ahk': 'windows/nn/sub/a.ahk',
	'windows/ss/a.ahk': 'windows/tt/a.ahk',
	'windows/ss/b.ahk': 'windows/uu/b.ahk',
	'_shared/lua/tt/p.lua': '_shared/aa/engine/p.lua',
	'_shared/still/page.js': '_shared/still/page.js'
};
const open = () => planWorld(MOVES);

test('the plan knows every file of the index and every folder above one', () => {
	const plan = openPlan({ '{docs}/deep/é.md': '' });
	const known = [...plan.EXISTING].filter((name) => name.startsWith(long('{docs}')));
	assert.deepEqual(known, ['{docs}/deep/é.md', '{docs}', '{docs}/deep'].map(long));
});

test('each folder is known by where its files go', () => {
	const { directoryMap, SPLIT } = openPlan({});
	const where = Object.fromEntries(directoryMap(new Map(Object.entries(MOVES))));
	assert.deepEqual(where, {
		[at('linux/oo')]: at('linux/nn/deep'),
		[at('linux/oo/sub')]: at('linux/nn/deep/sub'),
		[at('linux/oo/sub/more')]: at('linux/nn/deep/sub/more'),
		[at('linux/vv')]: SPLIT,
		[at('linux/ee')]: SPLIT,
		[at('_shared/qq')]: SPLIT,
		[at('_shared/pp')]: SPLIT,
		[at('windows/mm')]: at('windows/bb'),
		[at('windows/mm/deep')]: at('windows/bb/deep'),
		[at('windows/oo')]: at('windows/nn'),
		[at('windows/oo/sub')]: at('windows/nn/sub'),
		[at('windows/ss')]: SPLIT,
		[at('linux/ss')]: SPLIT,
		[at('linux/hh')]: SPLIT,
		[at('linux/hh/pp')]: SPLIT,
		[at('linux/kk')]: SPLIT,
		[at('linux/ii')]: SPLIT,
		[at('linux/gg')]: at('linux/ff'),
		[at('linux/xx')]: SPLIT,
		[at('linux/dd')]: SPLIT,
		[at('linux/jj')]: SPLIT,
		[at('linux/tests')]: SPLIT,
		[at('linux/tests/unit')]: SPLIT,
		[at('linux/tests/unit/ll')]: SPLIT,
		[at('_shared/mm')]: at('_shared/aa/data'),
		[at('_shared/mm/deep')]: at('_shared/aa/data/deep'),
		[at('linux/mm')]: at('linux/bb'),
		[at('_shared/lua')]: at('_shared'),
		[at('_shared/lua/tt')]: at('_shared/aa/engine')
	});
});

table(test, open, [
	[
		'a folder that leaves whole takes its new name',
		'{docs}/x.md',
		'in ~/linux/oo, or',
		'dir: ~/linux/oo => ~/linux/nn/deep (repo; ~/linux/oo)'
	],
	['a dot after it may start an ending, so it is left', '{docs}/x.md', 'in ~/linux/oo.'],
	[
		'a closing slash is not part of it',
		'{docs}/x.md',
		'in linux/oo/',
		'dir: linux/oo => ~/linux/nn/deep (tree; ~/linux/oo)'
	],
	[
		'so does a folder inside it',
		'{docs}/x.md',
		'in linux/oo/sub, or',
		'dir: linux/oo/sub => ~/linux/nn/deep/sub (tree; ~/linux/oo/sub)'
	],
	['a folder that stays needs nothing', '{docs}/x.md', 'in linux/still, or'],
	['the folder part of a longer path is not named alone', '{docs}/x.md', 'linux/oo/none/x.txt'],
	['a name with an ending is a file', '{docs}/x.md', 'linux/oo.lua'],
	['a number is no folder', '{docs}/x.md', '1/2'],
	[
		'with the separators of Windows',
		'{docs}/x.md',
		'linux\\oo\\',
		'dir: linux\\oo => ~/linux/nn/deep (tree; ~/linux/oo)'
	],
	[
		'the folder a file loses to nothing follows the others',
		'{docs}/x.md',
		'linux/gg/',
		'dir: linux/gg => ~/linux/ff (tree; ~/linux/gg)'
	],
	['a folder that only retires files keeps its name', '{docs}/x.md', 'linux/all/']
]);

table(test, open, [
	[
		'one folder read against the tree by guess alone is no reference',
		'~/linux/still/x.lua',
		'x = root .. "/oo"'
	],
	['whatever its separator', '~/windows/still.ahk', 'x := root . "\\oo"'],
	[
		'an escaped separator says it is a path',
		'~/windows/still.ahk',
		'x := "\\\\oo"',
		'dir: \\\\oo => ~/windows/nn (file; ~/windows/oo)'
	],
	[
		'two folders of Windows are enough',
		'~/windows/still.ahk',
		'x := root . "\\oo\\sub"',
		'dir: \\oo\\sub => ~/windows/nn/sub (file; ~/windows/oo/sub)'
	],
	[
		'but a comment means it',
		'~/linux/still/x.lua',
		'-- see /oo there',
		'dir: /oo => ~/linux/nn/deep (root; ~/linux/oo)'
	],
	[
		'two folders are enough',
		'~/linux/still/x.lua',
		'x = root .. "/oo/sub"',
		'dir: /oo/sub => ~/linux/nn/deep/sub (root; ~/linux/oo/sub)'
	],
	[
		'the full path is enough',
		'~/linux/still/x.lua',
		'x = "~/linux/oo"',
		'dir: ~/linux/oo => ~/linux/nn/deep (repo; ~/linux/oo)'
	],
	[
		'a shared resolver is enough',
		'~/linux/still/x.lua',
		'x = Paths.shared("/mm")',
		'dir: /mm => ~/_shared/aa/data (shared; ~/_shared/mm)'
	],
	[
		'the folder of a shared file read before is shared too',
		'~/linux/still/x.lua',
		'a = r .. "/mm/x.json"\nb = r .. "/mm"',
		'path: /mm/x.json => ~/_shared/aa/data/x.json (shared; ~/_shared/mm/x.json)',
		'dir: /mm => ~/_shared/aa/data (shared; ~/_shared/mm)'
	],
	[
		'at every level of its path',
		'~/linux/still/x.lua',
		'a = r .. "/mm/deep/y.json"\nb = r .. "/mm/deep"\nc = r .. "/mm"',
		'path: /mm/deep/y.json => ~/_shared/aa/data/deep/y.json (shared; ~/_shared/mm/deep/y.json)',
		'dir: /mm/deep => ~/_shared/aa/data/deep (shared; ~/_shared/mm/deep)',
		'dir: /mm => ~/_shared/aa/data (shared; ~/_shared/mm)'
	],
	[
		'whatever its separators',
		'~/windows/still.ahk',
		'a := r . "\\mm\\deep\\y.json"\nb := r . "\\mm"\nc := r . "\\mm\\deep"',
		'path: \\mm\\deep\\y.json => ~/_shared/aa/data/deep/y.json (shared; ~/_shared/mm/deep/y.json)',
		'dir: \\mm => ~/_shared/aa/data (shared; ~/_shared/mm)',
		'dir: \\mm\\deep => ~/_shared/aa/data/deep (shared; ~/_shared/mm/deep)'
	],
	[
		'not on a base named for a driver',
		'~/linux/still/x.lua',
		'a = r .. "/mm/x.json"\nb = linux_root .. "/mm"',
		'path: /mm/x.json => ~/_shared/aa/data/x.json (shared; ~/_shared/mm/x.json)'
	],
	[
		'a folder of the driver read before is still a guess',
		'~/linux/still/x.lua',
		'a = r .. "/oo/a.lua"\nb = r .. "/oo"',
		'path: /oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)'
	],
	[
		'a tool’s other base is not the shared one',
		'{tools}/zz/x.cjs',
		"a = SHARED + '/mm/x.json';\nb = r + '/mm';",
		'path: /mm/x.json => ~/_shared/aa/data/x.json (shared; ~/_shared/mm/x.json)'
	],
	['the old shared root is left to its own rule', '{tools}/zz/x.py', 'x = SHARED / "/lua"']
]);

table(test, open, [
	[
		'a sentence names the nearest folder that holds them all',
		'{docs}/x.md',
		'in linux/hh/pp, or',
		'dir: linux/hh/pp => ~/linux/zz (tree; ~/linux/hh/pp)'
	],
	[
		'so does a comment of the code',
		'~/linux/still/x.lua',
		'-- in linux/hh/pp, or',
		'dir: linux/hh/pp => ~/linux/zz (tree; ~/linux/hh/pp)'
	],
	[
		'a sentence gets no name when that is the whole driver',
		'{docs}/x.md',
		'in linux/ss, or',
		'dir-split-prose: linux/ss => (split) (tree; ~/linux/ss)'
	],
	[
		'nor when it is the folder of all the trees',
		'{docs}/x.md',
		'in linux/xx, or',
		'dir-split-prose: linux/xx => (split) (tree; ~/linux/xx)'
	],
	[
		'the code cannot name that folder either',
		'~/linux/still/x.lua',
		'x = "linux/xx"',
		'dir-split: linux/xx => (split) (tree; ~/linux/xx)'
	],
	[
		'a comment line of JavaScript',
		'{tools}/zz/x.cjs',
		'x();\n// in linux/hh/pp, or',
		'dir: linux/hh/pp => ~/linux/zz (tree; ~/linux/hh/pp)'
	],
	[
		'the first line of a block',
		'{tools}/zz/x.cjs',
		'/* in linux/hh/pp, or',
		'dir: linux/hh/pp => ~/linux/zz (tree; ~/linux/hh/pp)'
	],
	[
		'the next lines of one',
		'{tools}/zz/x.cjs',
		'/*\n* in linux/hh/pp, or',
		'dir: linux/hh/pp => ~/linux/zz (tree; ~/linux/hh/pp)'
	],
	[
		'a comment line of a workflow',
		'{docs}/x.yml',
		'a: 1\n  # in linux/hh/pp, or',
		'dir: linux/hh/pp => ~/linux/zz (tree; ~/linux/hh/pp)'
	],
	[
		'a comment ends with its line',
		'{tools}/zz/x.cjs',
		"x(); // y\nf('linux/hh/pp')",
		'dir-successor: linux/hh/pp => ~/linux/zz (tree; ~/linux/hh/pp)'
	],
	[
		'a language whose comments are not known is code',
		'{docs}/x.toml',
		'# in linux/hh/pp, or',
		'dir-successor: linux/hh/pp => ~/linux/zz (tree; ~/linux/hh/pp)'
	],
	[
		'a shared folder follows to the shared root',
		'{tools}/zz/x.cjs',
		"f('_shared/qq')",
		'dir-successor: _shared/qq => ~/_shared (tree; ~/_shared/qq)'
	],
	[
		'but its name alone would then say nothing',
		'{tools}/zz/x.cjs',
		"shared('/qq')",
		'dir-split: /qq => (split) (shared; ~/_shared/qq)'
	],
	[
		'the name of one that has a nearer home follows',
		'{tools}/zz/x.cjs',
		"shared('/pp')",
		'dir-successor: /pp => ~/_shared/aa (shared; ~/_shared/pp)'
	],
	[
		'the code follows to the nearest folder, for review',
		'~/linux/still/x.lua',
		'x = "linux/hh/pp"',
		'dir-successor: linux/hh/pp => ~/linux/zz (tree; ~/linux/hh/pp)'
	],
	[
		'the code cannot name the whole driver instead',
		'~/linux/still/x.lua',
		'x = "linux/ss"',
		'dir-split: linux/ss => (split) (tree; ~/linux/ss)'
	],
	[
		'a folder that keeps a file keeps its name, for review',
		'~/linux/still/x.lua',
		'x = "linux/kk"',
		'dir-kept: linux/kk => linux/kk (tree; ~/linux/kk; now (split))'
	],
	['a folder that scatters within itself needs nothing', '~/linux/still/x.lua', 'x = "linux/ii"'],
	[
		'a folder above it would widen what the code names',
		'~/linux/still/x.lua',
		'x = "linux/tests/unit/ll"',
		'dir-split: linux/tests/unit/ll => (split) (tree; ~/linux/tests/unit/ll)'
	]
]);

table(test, open, [
	[
		'a list gets one line per new home',
		'{tools}/zz/x.cjs',
		"const L = [\n\t'linux/ss',\n\t'linux/still'\n];",
		"scope-split: \t'linux/ss', => \t'linux/tt',\n\t'linux/uu', (tree; ~/linux/ss; now (split))"
	],
	[
		'the last line needs no comma',
		'{tools}/zz/x.cjs',
		"const L = [\n\t'linux/still',\n\t'linux/ss'\n];",
		"scope-split: \t'linux/ss' => \t'linux/tt',\n\t'linux/uu' (tree; ~/linux/ss; now (split))"
	],
	[
		'a home that receives only data is no home of code',
		'{tools}/zz/x.cjs',
		"const L = [\n\t'linux/dd'\n];",
		"scope-split: \t'linux/dd' => \t'linux/tt',\n\t'linux/uu' (tree; ~/linux/dd; now (split))"
	],
	[
		'unless all of them do',
		'{tools}/zz/x.cjs',
		"const L = [\n\t'linux/jj'\n];",
		"scope-split: \t'linux/jj' => \t'linux/tt',\n\t'linux/uu' (tree; ~/linux/jj; now (split))"
	],
	[
		'the folder itself is the first while it keeps a file',
		'{tools}/zz/x.cjs',
		"const L = [\n\t'linux/kk'\n];",
		"scope-split: \t'linux/kk' => \t'linux/kk',\n\t'linux/cc',\n\t'linux/tt' (tree; ~/linux/kk; now (split))"
	],
	[
		'what stands around the name is kept',
		'~/linux/still/x.lua',
		'local L = {\n\tR .. "",\n\tR .. "~/linux/ss",\n\tR .. "y",\n}',
		'scope-split: \tR .. "~/linux/ss", => \tR .. "~/linux/tt",\n\tR .. "~/linux/uu", (repo; ~/linux/ss; now (split))'
	],
	[
		'a nested file that stays holds the folder open',
		'{tools}/zz/x.cjs',
		"const L = [\n\t'linux/vv'\n];",
		"scope-split: \t'linux/vv' => \t'linux/vv',\n\t'linux/tt' (tree; ~/linux/vv; now (split))"
	],
	[
		'one home of code is one line',
		'{tools}/zz/x.cjs',
		"const L = [\n\t'linux/ee'\n];",
		"scope-split: \t'linux/ee' => \t'linux/tt' (tree; ~/linux/ee; now (split))"
	],
	[
		'a list may stand at the margin',
		'{tools}/zz/x.cjs',
		"[\n'linux/ss',\n]",
		"scope-split: 'linux/ss', => 'linux/tt',\n'linux/uu', (tree; ~/linux/ss; now (split))"
	],
	[
		'a list may be all the file holds',
		'{tools}/zz/x.cjs',
		"[\n\t'linux/ss',",
		"scope-split: \t'linux/ss', => \t'linux/tt',\n\t'linux/uu', (tree; ~/linux/ss; now (split))"
	],
	[
		'a list of Windows folders',
		'~/windows/still.ahk',
		'L := [\n\t"windows\\ss",\n]',
		'scope-split: \t"windows\\ss", => \t"windows/tt",\n\t"windows/uu", (tree; ~/windows/ss; now (split))'
	],
	[
		'a property is no element',
		'{tools}/zz/x.cjs',
		"const L = [\n\t{},\n\tdir: 'linux/ss',\n];",
		'dir-split: linux/ss => (split) (tree; ~/linux/ss)'
	],
	[
		'nor is a quoted one',
		'{tools}/zz/x.cjs',
		"const L = [\n\t{},\n\t'dir': 'linux/ss',\n];",
		'dir-split: linux/ss => (split) (tree; ~/linux/ss)'
	],
	[
		'nor a value on its own line outside a list',
		'{tools}/zz/x.cjs',
		"f(\n\t'linux/ss',\n);",
		'dir-split: linux/ss => (split) (tree; ~/linux/ss)'
	],
	[
		'nor the last value of one that closes elsewhere',
		'{tools}/zz/x.cjs',
		"const L = [\n\t'linux/ss'\n\t.x\n];",
		'dir-split: linux/ss => (split) (tree; ~/linux/ss)'
	],
	[
		'a line that names it twice is refused',
		'{tools}/zz/x.cjs',
		"const L = [\n\t['linux/ss', 'linux/ss'],\n];",
		'dir-split: linux/ss => (split) (tree; ~/linux/ss)'
	]
]);
