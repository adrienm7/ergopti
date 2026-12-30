// tools/test/mutation/tools/structure/plan-joins-pieces.test.js

/**
 * ==============================================================================
 * MODULE: Pieces Without A Known Base
 * DESCRIPTION:
 * A call may join its pieces onto a name the file does not define, onto the
 * folder of any driver, or by an addition. The pieces are then read from the
 * tree, from the shared resolver that takes them, or from the constant they are
 * added to.
 * ==============================================================================
 */

import test from 'node:test';

import paths from '../../../../lib/paths.cjs';
import moves from '../lib/structure-plan-moves.cjs';
import worlds from '../lib/structure-plan-world.cjs';

const { planWorld, table } = worlds;
const { JOINS } = moves;

const open = () => planWorld(JOINS, { files: { '~/rr/x.json': '', 'rr/x.json': '' } });
const JS = '{tools}/zz/x.cjs';
const TREES_PIECES = paths.TREES_REL.split('/')
	.map((name) => `'${name}'`)
	.join(', ');
const ROOT = "const ROOT = path.resolve(__dirname, '..', '..');\n";
const TREES = `${ROOT}const SP = path.join(ROOT, ${TREES_PIECES});\n`;
const LINUX = `${TREES}const LINUX = path.join(SP, 'linux');\n`;
const SHARED = `${TREES}const DATA = path.join(SP, '_shared');\n`;

const OO = `${LINUX}const OO = path.join(LINUX, 'oo');\n`;

table(test, open, [
	[
		'pieces from the repository root',
		JS,
		`f(${TREES_PIECES}, 'linux', 'oo', 'a.lua')`,
		`join: f(${TREES_PIECES}, 'linux', 'oo', 'a.lua' => f(${TREES_PIECES}, 'linux', 'nn', 'deep', 'a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)`
	],
	[
		'pieces from a tree',
		JS,
		"f('linux', 'oo', 'a.lua')",
		"join: f('linux', 'oo', 'a.lua' => f('linux', 'nn', 'deep', 'a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	['a page joins no path', '{docs}/x.md', "f('linux', 'oo', 'a.lua')"],
	['a tree alone needs nothing', JS, "f('linux', x)"],
	[
		'the pieces of a shared resolver',
		JS,
		"shared('mm', 'x.json')",
		"join: shared('mm', 'x.json' => shared('aa', 'data', 'x.json' (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)"
	],
	[
		'one piece and a name to join',
		JS,
		"shared('mm', name)",
		"join: shared('mm' => shared('aa', 'data' (~/_shared/mm; now ~/_shared/aa/data)"
	],
	[
		'one piece and a flag is one argument',
		JS,
		"shared_json('mm', true)",
		"join: shared_json('mm' => shared_json('aa/data' (~/_shared/mm; now ~/_shared/aa/data)"
	],
	[
		'one piece with a separator is one argument',
		JS,
		"shared_json('mm/deep', name)",
		'dir: mm/deep => ~/_shared/aa/data/deep (shared; ~/_shared/mm/deep)',
		"join: shared_json('mm/deep' => shared_json('aa/data/deep' (~/_shared/mm/deep; now ~/_shared/aa/data/deep)"
	],
	['one piece of another call is a word', JS, "other('mm', name)"],
	[
		'even when it names a folder',
		JS,
		"other('linux/oo', name)",
		'dir: linux/oo => ~/linux/nn/deep (tree; ~/linux/oo)'
	],
	['pieces of another call are no shared path', JS, "other('mm', 'x.json')"],
	[
		'the shared tree is read before a folder beside the trees',
		JS,
		"shared('rr', 'x.json')",
		"join: shared('rr', 'x.json' => shared('aa', 'rr', 'x.json' (~/_shared/rr/x.json; now ~/_shared/aa/rr/x.json)"
	],
	[
		'a shared file that leaves the tree is refused',
		JS,
		"shared('out', 'a.json')",
		"join-split: shared('out', 'a.json' => shared((split) (~/_shared/out/a.json)"
	],
	['one never committed there is left', JS, "shared('out', 'made.json')"],
	['pieces that stay need nothing', JS, "f('linux', 'still', 's.lua')"],
	[
		'nor those of a file never committed beside them',
		JS,
		`f(${TREES_PIECES}, 'linux', 'still', 'made.txt')`
	],
	['nor in a folder that scatters', JS, `f(${TREES_PIECES}, 'linux', 'ss', 'made.txt')`],
	[
		'a folder that scatters within itself keeps its pieces',
		JS,
		"f('linux', 'ii')",
		"join-successor: f('linux', 'ii' => f('linux', 'ii' (~/linux/ii; now ~/linux/ii)"
	],
	[
		'an expression that names the shared tree',
		JS,
		"f(paths.shared(), 'mm', 'x.json')",
		"join: f(paths.shared(), 'mm', 'x.json' => f(paths.shared(), 'aa', 'data', 'x.json' (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)"
	],
	[
		'a file never committed follows its folder there too',
		JS,
		"f('linux', 'oo', 'made', 'x.txt')",
		"join: f('linux', 'oo', 'made', 'x.txt' => f('linux', 'nn', 'deep', 'made', 'x.txt' (~/linux/oo; now ~/linux/nn/deep/made/x.txt)"
	],
	[
		'not when the folder scatters or stays',
		JS,
		"f('linux', 'ss', 'x.txt') + f('linux', 'still', 'x.txt')"
	],
	['a folder that keeps files keeps its name there too', JS, "f('linux', 'kk')"],
	[
		'a scattered one follows, for review',
		JS,
		"f('linux', 'hh')",
		"join-successor: f('linux', 'hh' => f('linux', 'zz' (~/linux/hh; now ~/linux/zz)"
	],
	[
		'one over two trees is refused',
		JS,
		"f('linux', 'xx')",
		"join-split: f('linux', 'xx' => f((split) (~/linux/xx)"
	],
	[
		'even beside the old shared root',
		JS,
		"f('linux', 'xx', SHARED + '/lua')",
		'shared-root: _shared/lua => _shared (~/_shared/lua)',
		"join-split: f('linux', 'xx' => f((split) (~/linux/xx)"
	],
	[
		'a retired file is refused',
		JS,
		"f('linux', 'gg', 'a.lua')",
		"join-split: f('linux', 'gg', 'a.lua' => f((split) (~/linux/gg/a.lua)"
	],
	['pieces nobody has need nothing', JS, "f('linux', 'none', 'a.lua')"],
	[
		'the old shared root is the switch’s to rewrite',
		JS,
		"shared('lua', name)",
		'shared-root: _shared/lua => _shared (~/_shared/lua)'
	]
]);

table(test, open, [
	[
		'a file every driver has follows where they agree',
		JS,
		"path.join(DRIVERS, driver, 'ww', 'd.lua')",
		"join: path.join(DRIVERS, driver, 'ww', 'd.lua' => path.join(DRIVERS, driver, 'vv', 'd.lua' (~/macos/ww/d.lua; now ~/macos/vv/d.lua)"
	],
	['not where they part', JS, "path.join(DRIVERS, driver, 'ww', 'e.lua')"],
	['not when it stays', JS, "path.join(DRIVERS, driver, 'ww', 'still.lua')"],
	['not with one name before the pieces', JS, "path.join(driver, 'ww', 'd.lua')"],
	['not with one piece', JS, "path.join(DRIVERS, driver, 'ww/d.lua')"],
	['not for a folder', JS, "path.join(DRIVERS, driver, 'oo', 'deep')"],
	['not for a climb', JS, "path.join(DRIVERS, driver, '..', 'linux', 'oo', 'a.lua')"],
	['not for a file no driver has', JS, "path.join(DRIVERS, driver, 'none', 'd.lua')"]
]);

table(test, open, [
	[
		'a path added to a constant',
		JS,
		`${LINUX}x = LINUX + 'oo/a.lua'`,
		'path: oo/a.lua => ~/linux/nn/deep/a.lua (driver; ~/linux/oo/a.lua)',
		"lua-module-quoted: LINUX + 'oo/a.lua' => LINUX + 'nn/deep/a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	[
		'a folder added to one',
		JS,
		`${TREES}x = SP + "linux/oo"`,
		'dir: linux/oo => ~/linux/nn/deep (tree; ~/linux/oo)'
	],
	['added to an unknown name', JS, "x = Y + 'oo/a.lua'"],
	[
		'added to a constant outside the trees',
		JS,
		`${ROOT}x = ROOT + '${paths.TREES_REL}/linux/oo/a.lua'`,
		'path: ~/linux/oo/a.lua => ~/linux/nn/deep/a.lua (repo; ~/linux/oo/a.lua)'
	],
	[
		'added to a constant that moves with it',
		JS,
		`${OO}x = OO + '../oo/a.lua'`,
		"lua-module-quoted: OO + '../oo/a.lua' => OO + 'a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)",
		"join: path.join(LINUX, 'oo' => path.join(LINUX, 'nn/deep' (~/linux/oo; now ~/linux/nn/deep)"
	],
	[
		'a climb added to one that moves is left as written',
		JS,
		`${OO}x = OO + '../still/s.lua'`,
		"join: path.join(LINUX, 'oo' => path.join(LINUX, 'nn/deep' (~/linux/oo; now ~/linux/nn/deep)"
	],
	[
		'added to one it leaves',
		JS,
		`${LINUX}const S = path.join(LINUX, 'ss');\nx = S + '../oo/a.lua'`,
		"dir-split: S + '../oo/a.lua' => (split) (~/linux/oo/a.lua)",
		"join: path.join(LINUX, 'ss' => path.join(LINUX, '.' (~/linux/ss; now ~/linux)"
	],
	[
		'a scattered folder added to one is left',
		JS,
		`${TREES}x = SP + 'linux/ss'`,
		'dir-split: linux/ss => (split) (tree; ~/linux/ss)'
	],
	['one below another too', JS, `${LINUX}x = LINUX + 'pp/ss'`],
	[
		'another language has no such constant',
		'{docs}/x.md',
		`const LINUX = '${paths.TREES_REL}/linux';\nx = LINUX + 'oo/a.lua'`,
		'path: oo/a.lua => ~/linux/nn/deep/a.lua (driver; ~/linux/oo/a.lua)'
	],
	[
		'the folder of a template',
		JS,
		`${TREES}path.join(SP, \`_shared/mm/\${code}.json\`)`,
		'dir: _shared/mm => ~/_shared/aa/data (tree; ~/_shared/mm)',
		'join: path.join(SP, `_shared/mm/${ => path.join(SP, `_shared/aa/data/${ (~/_shared/mm; now ~/_shared/aa/data)'
	],
	[
		'of a bare resolve too',
		JS,
		`${TREES}resolve(SP, \`../src/_shared/mm/\${code}.json\`)`,
		'dir: ../src/_shared/mm => ~/_shared/aa/data (embedded; keeping ../src/; ~/_shared/mm)',
		'join: resolve(SP, `../src/_shared/mm/${ => resolve(SP, `_shared/aa/data/${ (~/_shared/mm; now ~/_shared/aa/data)'
	],
	[
		'on an unknown name',
		JS,
		'path.join(Y, `_shared/mm/${code}.json`)',
		'dir: _shared/mm => ~/_shared/aa/data (tree; ~/_shared/mm)'
	],
	[
		'even with the whole path',
		JS,
		`path.join(Y, \`${paths.TREES_REL}/linux/oo/\${code}.lua\`)`,
		'dir: ~/linux/oo => ~/linux/nn/deep (repo; ~/linux/oo)'
	],
	[
		'a template whose constant moves with it',
		JS,
		`${OO}path.join(OO, \`sub/\${code}.lua\`)`,
		"join: path.join(LINUX, 'oo' => path.join(LINUX, 'nn/deep' (~/linux/oo; now ~/linux/nn/deep)"
	],
	['one that keeps its name', JS, `${TREES}path.join(SP, \`_shared/kept/\${code}.json\`)`],
	['one that is refused', JS, `${LINUX}path.join(LINUX, \`xx/\${code}.lua\`)`],
	[
		'a folder added to a name',
		JS,
		`${SHARED}path.join(DATA, 'mm/' + code)`,
		"join: path.join(DATA, 'mm/' + => path.join(DATA, 'aa/data/' + (~/_shared/mm; now ~/_shared/aa/data)"
	],
	['added to a name on an unknown base', JS, "path.join(Y, 'mm/' + code)"],
	[
		'even with the whole path there',
		JS,
		`path.join(Y, '${paths.TREES_REL}/linux/oo/' + code)`,
		'dir: ~/linux/oo => ~/linux/nn/deep (repo; ~/linux/oo)'
	],
	[
		'a folder whose constant moves with it',
		JS,
		`${OO}path.join(OO, 'sub/' + code)`,
		"join: path.join(LINUX, 'oo' => path.join(LINUX, 'nn/deep' (~/linux/oo; now ~/linux/nn/deep)"
	],
	['refused there too', JS, `${LINUX}path.join(LINUX, 'xx/' + code)`]
]);

const LUA = '~/linux/still/s.lua';
const BASE = 'local root = helpers.driver_root() .. "/"\n';
table(test, open, [
	[
		'a Lua constant on the driver root',
		LUA,
		`${BASE}x = root .. "oo/a.lua"`,
		'path: oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)',
		'lua-concat: root .. "oo/a.lua" => root .. "nn/deep/a.lua" (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)'
	],
	[
		'a slash in front is kept',
		LUA,
		`${BASE}x = root .. '/oo/a.lua'`,
		'path: /oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)',
		"lua-concat: root .. '/oo/a.lua' => root .. '/nn/deep/a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	[
		'on the shared root',
		LUA,
		'local dir = Paths.shared_root() .. "/mm"\nx = dir .. "/x.json"',
		'dir: /mm => ~/_shared/aa/data (shared; ~/_shared/mm)',
		'lua-concat: dir .. "/x.json" => dir .. "/x.json" (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)'
	],
	[
		'a folder piece keeps its last slash',
		LUA,
		'local r = shared_root() .. "/"\nx = r .. "mm/" .. code',
		'lua-concat: r .. "mm/" => r .. "aa/data/" (~/_shared/mm; now ~/_shared/aa/data)'
	],
	[
		'a piece that stays in a folder that moves',
		LUA,
		'local d = shared_root() .. "/mm"\nx = d .. "x.json"',
		'dir: /mm => ~/_shared/aa/data (shared; ~/_shared/mm)'
	],
	['a slash alone names the constant', LUA, `${BASE}x = root .. "/"`],
	[
		'a constant on another',
		LUA,
		`${BASE}local gg = root .. "/still"\nx = gg .. "/../oo/a.lua"`,
		'path: /../oo/a.lua => ~/linux/nn/deep/a.lua (file; ~/linux/oo/a.lua)',
		'lua-concat: gg .. "/../oo/a.lua" => gg .. "/../nn/deep/a.lua" (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)'
	],
	[
		'another name for it',
		LUA,
		`${BASE}\tlocal again = root\nx = again .. "oo/a.lua"`,
		'path: oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)',
		'lua-concat: again .. "oo/a.lua" => again .. "nn/deep/a.lua" (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)'
	],
	[
		'through the text of several pieces',
		LUA,
		'local dir = driver_root() .. "/../" .. "_shared"\nx = dir .. "/mm/x.json"',
		'path: /mm/x.json => ~/_shared/aa/data/x.json (shared; ~/_shared/mm/x.json)',
		'lua-concat: dir .. "/mm/x.json" => dir .. "/aa/data/x.json" (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)'
	],
	[
		'the root alone is read by its paths',
		LUA,
		'local root = driver_root()\nx = root .. "oo/a.lua"',
		'path: oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)'
	],
	[
		'a folder nobody has is no constant',
		LUA,
		`${BASE}local no = root .. "none"\nx = no .. "/../oo/a.lua"`,
		'path: /../oo/a.lua => ~/linux/nn/deep/a.lua (file; ~/linux/oo/a.lua)'
	],
	[
		'nor one outside the trees',
		LUA,
		`${BASE}local no = root .. "/../.."\nx = no .. "/src/linux/oo/a.lua"`,
		'path: /src/linux/oo/a.lua => ~/linux/nn/deep/a.lua (embedded; keeping /src/; ~/linux/oo/a.lua)'
	],
	[
		'nor is a call',
		LUA,
		`${BASE}local no = f(root) .. "/"\nx = no .. "/oo/a.lua"`,
		'path: /oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)'
	],
	[
		'nor two roots',
		LUA,
		`${BASE}local no = root .. root\nx = no .. "/oo/a.lua"`,
		'path: /oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)'
	],
	[
		'nor a text alone',
		LUA,
		'local no = "~/linux"\nx = no .. "/oo/a.lua"',
		'path: /oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)'
	],
	[
		'nor a text before a root',
		LUA,
		`${BASE}local no = "/" .. root\nx = no .. "/oo/a.lua"`,
		'path: /oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)'
	],
	[
		'nor a number',
		LUA,
		'local no = 3\nx = no .. "/oo/a.lua"',
		'path: /oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)'
	],
	[
		'nor what a call adds to one',
		LUA,
		`${BASE}local no = root .. f(x)\nx = no .. "/oo/a.lua"`,
		'path: /oo/a.lua => ~/linux/nn/deep/a.lua (root; ~/linux/oo/a.lua)'
	],
	[
		'a shared file has no driver root',
		'~/_shared/z.lua',
		`${BASE}x = root .. "mm/x.json"`,
		'path: mm/x.json => ~/_shared/aa/data/x.json (file; ~/_shared/mm/x.json)'
	],
	['a refused piece is left', LUA, `${BASE}x = root .. "xx"`],
	[
		'another language has no such constant',
		'~/linux/x.py',
		`${BASE}x = root .. "/oo/a.lua"`,
		'path: /oo/a.lua => ~/linux/nn/deep/a.lua (file; ~/linux/oo/a.lua)'
	]
]);
