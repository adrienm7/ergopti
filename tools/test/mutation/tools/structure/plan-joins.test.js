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
import moves from '../lib/structure-plan-moves.cjs';
import worlds from '../lib/structure-plan-world.cjs';

const { at, long, openPlan, planWorld, table } = worlds;

const open = () => planWorld(moves.JOINS, { files: { '~/rr/x.json': '', 'rr/x.json': '' } });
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
		`join: path.join(ROOT, ${TREES_PIECES}, 'linux', 'oo', 'a.lua' => path.join(ROOT, ${TREES_PIECES}, 'linux', 'nn', 'deep', 'a.lua' (~/linux/oo/a.lua; now ~/linux/nn/deep/a.lua)`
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
		`join: path.join(ROOT, ${TREES_PIECES}, 'linux', 'oo', 'made.txt' => path.join(ROOT, ${TREES_PIECES}, 'linux', 'nn', 'deep', 'made.txt' (~/linux/oo/made.txt; now ~/linux/nn/deep/made.txt)`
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
