// tools/test/mutation/tools/structure/plan-joins.test.js

/**
 * ==============================================================================
 * MODULE: A Path Built From Pieces
 * DESCRIPTION:
 * path.join(SHARED, 'data', 'x.json') names a file no search for its path finds.
 * The pieces are read together, from the constant they start at when the file
 * defines it, and written back in the form the call had: one piece per folder, or
 * one argument where the call took one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import paths from '../../../../lib/paths.cjs';
import worlds from '../lib/structure-plan-world.cjs';

const { at, long, openPlan, planWorld, table } = worlds;

const MOVES = {
	'linux/oo/a.lua': 'linux/nn/deep/a.lua',
	'linux/oo/b.lua': 'linux/nn/deep/b.lua',
	'linux/ss/a.lua': 'linux/tt/a.lua',
	'linux/ss/b.lua': 'linux/uu/b.lua',
	'linux/hh/a.lua': 'linux/zz/qq/a.lua',
	'linux/hh/b.lua': 'linux/zz/rr/b.lua',
	'linux/kk/a.lua': 'linux/kk/a.lua',
	'linux/kk/b.lua': 'linux/tt/kk_b.lua',
	'linux/gg/a.lua': null,
	'linux/xx/a.lua': 'linux/tt/xx_a.lua',
	'linux/xx/b.lua': '_shared/bb/xx_b.lua',
	'linux/still/s.lua': 'linux/still/s.lua',
	'linux/oo/sub/c.lua': 'linux/nn/deep/sub/c.lua',
	'linux/keep/deep/a/k.lua': 'linux/keep/deep/c/k.lua',
	'linux/pp/ss/a.lua': 'linux/tt/pp_a.lua',
	'linux/pp/ss/b.lua': 'linux/uu/pp_b.lua',
	'linux/ii/a.lua': 'linux/ii/deep/a.lua',
	'linux/ii/b.lua': 'linux/ii/b.lua',
	'linux/only/sub/a.lua': 'linux/once/sub/a.lua',
	'_shared/out/a.json': 'linux/outs/a.json',
	'_shared/rr/x.json': '_shared/aa/rr/x.json',
	'linux/ww/d.lua': 'linux/vv/d.lua',
	'macos/ww/d.lua': 'macos/vv/d.lua',
	'linux/ww/e.lua': 'linux/vv/e.lua',
	'macos/ww/e.lua': 'macos/uu/e.lua',
	'linux/ww/still.lua': 'linux/ww/still.lua',
	'_shared/mm/x.json': '_shared/aa/data/x.json',
	'_shared/mm/deep/y.json': '_shared/aa/data/deep/y.json',
	'_shared/kept/k.json': '_shared/kept/k.json',
	'_shared/lua/tt/p.lua': '_shared/aa/engine/p.lua'
};
const open = () => planWorld(MOVES, { files: { '~/rr/x.json': '', 'rr/x.json': '' } });
const JS = '{tools}/zz/x.cjs';
const TREES_PIECES = paths.TREES_REL.split('/')
	.map((name) => `'${name}'`)
	.join(', ');
const ROOT = "const ROOT = path.resolve(__dirname, '..', '..');\n";
const TREES = `${ROOT}const SP = path.join(ROOT, ${TREES_PIECES});\n`;
const LINUX = `${TREES}const LINUX = path.join(SP, 'linux');\n`;
const SHARED = `${TREES}const DATA = path.join(SP, '_shared');\n`;

test('the literals that end a call are the path, one piece each', () => {
	const { joinedPaths } = openPlan({});
	const read = (text) =>
		joinedPaths(text).map(({ callee, before, parts, more }) => [
			callee,
			before.trim(),
			parts.join(' '),
			more
		]);
	for (const [text, ...expected] of [
		["path.join(ROOT, 'a', 'b.x')", ['path.join', 'ROOT,', 'a b.x', false]],
		['join( "a" , "b" )', ['join', '', 'a b', false]],
		["path.join(ROOT, 'a.x')", ['path.join', 'ROOT,', 'a.x', false]],
		["f('a')"],
		["shared('a', name)", ['shared', '', 'a', true]],
		["f('a', 'b', name)", ['f', '', 'a b', true]],
		["f('a', name, 'b')", ['f', '', 'a', true]],
		["f(x.y(), 'a', 'b')", ['f', 'x.y(),', 'a b', false]],
		["f(dirname(X), 'a', 'b')", ['f', 'dirname(X),', 'a b', false]],
		["f('a/b', 'c')", ['f', '', 'a/b c', false]],
		["f('a b', 'c')"],
		["f('a', 'b c')"],
		["f('')"],
		['f(1)'],
		["f('a',\n\t'b')", ['f', '', 'a b', false]]
	])
		assert.deepEqual(read(text), expected, text);
	assert.deepEqual(joinedPaths('x = path.join(ROOT, \'a\' , "b");'), [
		{
			more: false,
			after: '',
			named: ['ROOT'],
			index: 20,
			prefix: 'path.join(ROOT, ',
			text: '\'a\' , "b"',
			parts: ['a', 'b'],
			quote: "'",
			callee: 'path.join',
			before: 'ROOT, ',
			separator: ' , '
		}
	]);
	assert.equal(joinedPaths("f('a', true)")[0].after, 'true');
	assert.equal(joinedPaths("f('a', x.y)")[0].after, 'x.y');
});

test('a script’s constants are followed to the folder they hold', () => {
	const { jsConstants } = openPlan({});
	const known = (text, file = JS) => {
		const { __dirname: own, ...rest } = Object.fromEntries(jsConstants(long(text), long(file)));
		return rest;
	};
	assert.equal(jsConstants('', long(JS)).get('__dirname'), long('{tools}/zz'));
	for (const [text, expected] of [
		["const A = path.join(__dirname, '..', 'b');", { A: '{tools}/b' }],
		["let A = path.resolve(__dirname, '..', '..')", { A: '' }],
		["var A = path.join(__dirname, 'b/')", { A: '{tools}/zz/b' }],
		["const A = path.join(__dirname, '..', '..', '..')", {}],
		["const A = path.join(X, 'b')", {}],
		['const A = path.join(__dirname, X)', {}],
		['const A = path.join()', {}],
		["const A = path.join('b', 'c')", {}],
		["const A = path.join('b', __dirname, 'c')", {}],
		['const A = path.join(__dirname, x())', {}],
		["const A = join(__dirname, 'b')", {}],
		["const { join } = require('path');\nconst A = join(__dirname, 'b')", { A: '{tools}/zz/b' }],
		["const { join, x } = require('node:path');\nconst A = resolve(__dirname, 'b')", {}],
		[
			"const { basename, resolve } = require( 'node:path' );\nconst A = resolve(__dirname, 'b')",
			{ A: '{tools}/zz/b' }
		],
		["const { dirname } = require('path');\nconst A = join(__dirname, 'b')", {}],
		["const A = shared('b', 'c')", { A: at('_shared/b/c') }],
		["const A = paths.shared('b')", { A: at('_shared/b') }],
		['const A = shared()', { A: at('_shared') }],
		["const A = shared('b', c)", {}],
		[
			"const B = path.join(__dirname, 'b');\nconst A = path.dirname(B)",
			{ B: '{tools}/zz/b', A: '{tools}/zz' }
		],
		[
			"const B = path.resolve(__dirname, '..', '..');\nconst A = path.dirname( B )",
			{ B: '', A: '' }
		],
		['const A = path.dirname(B)', {}],
		[
			"const B = path.join(__dirname, 'b');\nconst A = `${B}/c/d`",
			{ B: '{tools}/zz/b', A: '{tools}/zz/b/c/d' }
		],
		["const B = path.resolve(__dirname, '..', '..');\nconst A = `${B}/c`", { B: '', A: 'c' }],
		[
			"const B = path.resolve(__dirname, '..', '..');\nconst A = path.join(B, 'c')",
			{ B: '', A: 'c' }
		],
		['const A = `${B}/c`', {}],
		[`const A = '${paths.TREES_REL}/linux';`, { A: at('linux') }],
		["const A = 'tools/'", { A: '{tools}' }],
		["const A = '{docs}'", { A: '{docs}' }],
		["const A = 'other/b'", {}],
		[
			"const A = path.join(B, 'c');\nconst B = path.join(__dirname, 'b');",
			{ B: '{tools}/zz/b', A: '{tools}/zz/b/c' }
		],
		["const A = '{tools}/b';\nconst A = '{tools}/c';", { A: '{tools}/b' }],
		[
			"const R = '{tools}/b';\nfunction main(root = R) {\n\tconst A = path.join(root, 'c');\n}",
			{ R: '{tools}/b', root: '{tools}/b', A: '{tools}/b/c' }
		],
		[
			"const R = '{tools}/b';\nfunction (a, root = R, b = OTHER) {}",
			{ R: '{tools}/b', root: '{tools}/b' }
		],
		[
			"const R = '{tools}/b';\nconst Q = '{tools}/c';\nfunction f(R = Q) {}",
			{ R: '{tools}/b', Q: '{tools}/c' }
		],
		["A = '{tools}/b'", {}],
		["const A = '{tools}/b' + c", {}]
	])
		assert.deepEqual(known(text), JSON.parse(long(JSON.stringify(expected))), text);
});

table(test, open, [
	[
		'pieces from a constant follow the file',
		JS,
		`${LINUX}path.join(LINUX, 'oo', 'a.lua')`,
		"join: path.join(LINUX, 'oo', 'a.lua' => path.join(LINUX, 'nn', 'deep', 'a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	[
		'one piece from a constant is a path too',
		JS,
		`${LINUX}path.join(LINUX, 'oo')`,
		"join: path.join(LINUX, 'oo' => path.join(LINUX, 'nn/deep' (~/linux/oo; now ~/linux/nn/deep)"
	],
	[
		'a piece that holds a separator stays one',
		JS,
		`${LINUX}path.join(LINUX, 'oo/a.lua')`,
		'path: oo/a.lua => ~/linux/nn/deep/a.lua (driver; ~/linux/oo/a.lua)',
		"join: path.join(LINUX, 'oo/a.lua' => path.join(LINUX, 'nn/deep/a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	[
		'the first pieces stay when they hold',
		JS,
		`${TREES}path.join(SP, 'linux', 'oo/a.lua')`,
		'path: oo/a.lua => ~/linux/nn/deep/a.lua (driver; ~/linux/oo/a.lua)',
		"join: path.join(SP, 'linux', 'oo/a.lua' => path.join(SP, 'linux', 'nn/deep/a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	[
		'and only as far as they hold',
		JS,
		`${TREES}path.join(SP, 'linux/oo', 'a.lua')`,
		'dir: linux/oo => ~/linux/nn/deep (tree; ~/linux/oo)',
		"join: path.join(SP, 'linux/oo', 'a.lua' => path.join(SP, 'linux/nn/deep/a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	[
		'as many of them as hold',
		JS,
		`${TREES}path.join(SP, 'linux', 'keep', 'deep/a/k.lua')`,
		"join: path.join(SP, 'linux', 'keep', 'deep/a/k.lua' => path.join(SP, 'linux', 'keep', 'deep/c/k.lua' (~/linux/keep/deep/a/k.lua; now ~/linux/keep/deep/c/k.lua)"
	],
	[
		'whatever separators they hold',
		JS,
		`${TREES}path.join(SP, 'linux/keep', 'deep/a/k.lua')`,
		'dir-successor: linux/keep => ~/linux/keep/deep/c (tree; ~/linux/keep)',
		"join: path.join(SP, 'linux/keep', 'deep/a/k.lua' => path.join(SP, 'linux/keep', 'deep/c/k.lua' (~/linux/keep/deep/a/k.lua; now ~/linux/keep/deep/c/k.lua)"
	],
	[
		'pieces from the repository root',
		JS,
		`${ROOT}path.join(ROOT, ${TREES_PIECES}, 'linux', 'oo', 'a.lua')`,
		"join: path.join(ROOT, 'apps', 'ergoptia', 'src', 'linux', 'oo', 'a.lua' => path.join(ROOT, 'apps', 'ergoptia', 'src', 'linux', 'nn', 'deep', 'a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	[
		'the separator and the quotes are those of the call',
		JS,
		`${LINUX}path.join(LINUX, "oo" , "a.lua")`,
		'join: path.join(LINUX, "oo" , "a.lua" => path.join(LINUX, "nn" , "deep" , "a.lua" (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)'
	],
	['a file that stays needs nothing', JS, `${LINUX}path.join(LINUX, 'still', 's.lua')`],
	[
		'a retired file has no pieces',
		JS,
		`${LINUX}path.join(LINUX, 'gg', 'a.lua')`,
		"join-split: path.join(LINUX, 'gg', 'a.lua' => path.join(LINUX, (split) (~/linux/gg/a.lua)"
	],
	[
		'a file never committed follows its folder',
		JS,
		`${LINUX}path.join(LINUX, 'oo', 'made.txt')`,
		"join: path.join(LINUX, 'oo', 'made.txt' => path.join(LINUX, 'nn', 'deep', 'made.txt' (~/linux/oo/made.txt; now ~/linux/nn/deep/made.txt)"
	],
	[
		'at any depth below it',
		JS,
		`${LINUX}path.join(LINUX, 'oo', 'made', 'x.txt')`,
		"join: path.join(LINUX, 'oo', 'made', 'x.txt' => path.join(LINUX, 'nn', 'deep', 'made', 'x.txt' (~/linux/oo/made/x.txt; now ~/linux/nn/deep/made/x.txt)"
	],
	[
		'beside the constant too',
		JS,
		`${LINUX}const S = path.join(LINUX, 'still');\npath.join(S, '..', 'oo', 'made.txt')`,
		"join: path.join(S, '..', 'oo', 'made.txt' => path.join(S, '..', 'nn', 'deep', 'made.txt' (~/linux/oo/made.txt; now ~/linux/nn/deep/made.txt)"
	],
	[
		'from the repository root too',
		JS,
		`${ROOT}path.join(ROOT, ${TREES_PIECES}, 'linux', 'oo', 'made.txt')`,
		"join: path.join(ROOT, 'apps', 'ergoptia', 'src', 'linux', 'oo', 'made.txt' => path.join(ROOT, 'apps', 'ergoptia', 'src', 'linux', 'nn', 'deep', 'made.txt' (~/linux/oo/made.txt; now ~/linux/nn/deep/made.txt)"
	],
	['not when that folder scatters', JS, `${LINUX}path.join(LINUX, 'ss', 'made.txt')`],
	['not when it stays', JS, `${LINUX}path.join(LINUX, 'still', 'made.txt')`],
	['nothing above the constant is followed', JS, `${LINUX}path.join(LINUX, 'none', 'made.txt')`],
	[
		'a scattered folder follows to the nearest one',
		JS,
		`${LINUX}path.join(LINUX, 'hh')`,
		"join: path.join(LINUX, 'hh' => path.join(LINUX, 'zz' (~/linux/hh; now ~/linux/zz)"
	],
	['one that keeps a file keeps its name', JS, `${LINUX}path.join(LINUX, 'kk')`],
	[
		'one that empties over the driver follows to its root',
		JS,
		`${LINUX}path.join(LINUX, 'ss')`,
		"join: path.join(LINUX, 'ss' => path.join(LINUX, '.' (~/linux/ss; now ~/linux)"
	],
	[
		'one that scatters over two trees is refused',
		JS,
		`${LINUX}path.join(LINUX, 'xx')`,
		"join-split: path.join(LINUX, 'xx' => path.join(LINUX, (split) (~/linux/xx)"
	],
	[
		'a climb from the constant is kept',
		JS,
		`${LINUX}path.join(LINUX, '..', '_shared', 'mm', 'x.json')`,
		"join: path.join(LINUX, '..', '_shared', 'mm', 'x.json' => path.join(LINUX, '..', '_shared', 'aa', 'data', 'x.json' (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)"
	],
	[
		'a climb out of the repository is none of ours',
		JS,
		`${ROOT}path.join(ROOT, '..', '..', 'made.txt')`
	]
]);

const OO = `${LINUX}const OO = path.join(LINUX, 'oo');\n`;
table(test, open, [
	[
		'a constant that moves carries its files',
		JS,
		`${OO}path.join(OO, 'a.lua')`,
		"join: path.join(LINUX, 'oo' => path.join(LINUX, 'nn/deep' (~/linux/oo; now ~/linux/nn/deep)"
	],
	[
		'a constant that scatters is spelled from its nearest folder',
		JS,
		`${LINUX}const HH = path.join(LINUX, 'hh');\npath.join(HH, 'a.lua')`,
		"join: path.join(LINUX, 'hh' => path.join(LINUX, 'zz' (~/linux/hh; now ~/linux/zz)",
		"join: path.join(HH, 'a.lua' => path.join(HH, 'qq/a.lua' (~/linux/hh/a.lua; now ~/linux/zz/qq/a.lua)"
	],
	[
		'a constant with no such folder is refused',
		JS,
		`${LINUX}const XX = path.join(LINUX, 'xx');\npath.join(XX, 'a.lua')`,
		"join-split: path.join(LINUX, 'xx' => path.join(LINUX, (split) (~/linux/xx)",
		"join-split: path.join(XX, 'a.lua' => path.join(XX, (split) (~/linux/xx/a.lua)"
	],
	[
		'a climb out of a constant that moves is recounted',
		JS,
		`${OO}path.join(OO, '..', 'still', 's.lua')`,
		"join: path.join(LINUX, 'oo' => path.join(LINUX, 'nn/deep' (~/linux/oo; now ~/linux/nn/deep)",
		"join: path.join(OO, '..', 'still', 's.lua' => path.join(OO, '..', '..', 'still', 's.lua' (~/linux/still/s.lua; now ~/linux/still/s.lua)"
	],
	[
		'to a folder too',
		JS,
		`${OO}path.join(OO, '..', 'still')`,
		"join: path.join(LINUX, 'oo' => path.join(LINUX, 'nn/deep' (~/linux/oo; now ~/linux/nn/deep)",
		"join: path.join(OO, '..', 'still' => path.join(OO, '..', '..', 'still' (~/linux/still; now ~/linux/still)"
	],
	[
		'a constant that holds one folder',
		JS,
		`${LINUX}const O = path.join(LINUX, 'only');\npath.join(O, 'sub', 'a.lua')`,
		"join: path.join(LINUX, 'only' => path.join(LINUX, 'once' (~/linux/only; now ~/linux/once)"
	],
	[
		'a piece that stays below a constant that moves',
		JS,
		`${OO}x = OO + 'sub/c.lua'`,
		"join: path.join(LINUX, 'oo' => path.join(LINUX, 'nn/deep' (~/linux/oo; now ~/linux/nn/deep)"
	],
	[
		'the folder of a constant is one too',
		JS,
		`${LINUX}const F = path.join(LINUX, 'still', 's.lua');\npath.join(path.dirname(F), '..', 'oo', 'a.lua')`,
		"join: path.join(path.dirname(F), '..', 'oo', 'a.lua' => path.join(path.dirname(F), '..', 'nn', 'deep', 'a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	[
		'but refused when it moves',
		JS,
		`${LINUX}const F = path.join(LINUX, 'oo', 'a.lua');\npath.join(path.dirname(F), 'b.lua')`,
		"join: path.join(LINUX, 'oo', 'a.lua' => path.join(LINUX, 'nn', 'deep', 'a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)",
		"join-split: path.join(path.dirname(F), 'b.lua' => path.join(path.dirname(F), (split) (~/linux/oo)"
	],
	['the folder of an unknown name is none', JS, "path.join(path.dirname(F), 'oo', 'a.lua')"],
	[
		'a base named for the shared tree is the shared tree',
		JS,
		"resolve(SHARED_ROOT, 'mm/x.json')",
		"source-check: 'mm/x.json' => 'aa/data/x.json' (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)",
		"join: resolve(SHARED_ROOT, 'mm/x.json' => resolve(SHARED_ROOT, 'aa/data/x.json' (~/_shared/mm/x.json; now ~/_shared/aa/data/x.json)"
	],
	[
		'in small letters too',
		JS,
		"resolve(sharedDir, 'mm', 'deep')",
		"join: resolve(sharedDir, 'mm', 'deep' => resolve(sharedDir, 'aa', 'data', 'deep' (~/_shared/mm/deep; now ~/_shared/aa/data/deep)"
	],
	['a base of another name is not', JS, "resolve(shared.dir, 'none', 'x.json')"]
]);

table(test, open, [
	[
		'pieces from the repository root',
		JS,
		`f(${TREES_PIECES}, 'linux', 'oo', 'a.lua')`,
		"join: f('apps', 'ergoptia', 'src', 'linux', 'oo', 'a.lua' => f('apps', 'ergoptia', 'src', 'linux', 'nn', 'deep', 'a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
	[
		'pieces from a tree',
		JS,
		"f('linux', 'oo', 'a.lua')",
		"join: f('linux', 'oo', 'a.lua' => f('linux', 'nn', 'deep', 'a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)"
	],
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
