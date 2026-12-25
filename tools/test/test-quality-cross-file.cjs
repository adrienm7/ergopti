// tools/test/test-quality-cross-file.cjs

/**
 * ==============================================================================
 * MODULE: Code Quality Across Files
 * DESCRIPTION:
 * What the code-quality scan counts once every file is read: duplicated runs,
 * import cycles, exports nothing spells, long files and long or complex
 * functions. Planted files sit exactly on each limit and one step beyond it, so
 * a bound that drifts by one, or a cycle that is no longer closed, fails here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const LIMITS = require('../lib/quality/limits.cjs');
const { measureFile, localCounts, crossFile, wordsOf } = require('../lib/quality/code.cjs');
const crossFileLib = require('../lib/quality/cross-file.cjs');
const { TREES_REL } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const { clones, importGraph, cycleMembers, deadExports } = crossFileLib;

// ==============================
// ======= 1/ One file =======
// ==============================

assert.equal(measureFile('a.py', 'x = 1'), null, 'a language the scan does not read');
for (const rel of ['a.js', 'a.cjs', 'a.mjs', 'a.ts', 'A.JS'])
	assert.equal(measureFile(rel, 'f();').lang, 'js', rel);
assert.equal(measureFile('a.lua', 'f()').lang, 'lua');
assert.equal(measureFile('a.js', 'a;\nb;').lines, 2);
assert.equal(measureFile('a.js', 'a;\nb;\n').lines, 2, 'a final line break opens no line');
assert.equal('tokens' in measureFile('a.js', 'a;'), false, 'tokens are not kept');
assert.deepEqual(measureFile('a.js', 'export const a = 1;').exports, ['a']);

const fn = (lines, complexity) => ({ line: 1, lines, complexity });
const { FILE_LINES, LONG_FILE_STEP, FUNCTION_LINES, FUNCTION_COMPLEXITY, CLONE_TOKENS } = LIMITS;
const COUNTS = [
	[FILE_LINES, [], {}],
	[FILE_LINES + 1, [], { long_file: 1 }],
	[FILE_LINES + LONG_FILE_STEP, [], { long_file: 1 }],
	[FILE_LINES + LONG_FILE_STEP + 1, [], { long_file: 2 }],
	[1, [fn(FUNCTION_LINES, FUNCTION_COMPLEXITY)], {}],
	[1, [fn(FUNCTION_LINES + 1, 1), fn(FUNCTION_LINES + 1, 1), fn(1, 1)], { long_function: 2 }],
	[1, [fn(1, FUNCTION_COMPLEXITY + 1), fn(1, 1)], { complex_function: 1 }]
];
for (const [lines, functions, expected] of COUNTS)
	assert.deepEqual(localCounts({ lines, functions }), expected);

assert.deepEqual(
	[...wordsOf('a1 $b _c 2d "e-f" a1')],
	['a1', '$b', '_c', 'd', 'e', 'f'],
	'each identifier once'
);
assert.deepEqual([...wordsOf('12 + 3')], []);

// ==============================
// ======= 2/ Clones =======
// ==============================

/** A line of `count` tokens nothing else holds. */
const line = (name, count) =>
	Array.from({ length: count }, (_, index) => `${name}${index}`).join(' ');
/** The Lua facts of texts, by file. */
const factsOf = (files) =>
	new Map(Object.entries(files).map(([file, text]) => [file, measureFile(file, text)]));
const cloneCounts = (files) => Object.fromEntries(clones(factsOf(files)));

const RUN = line('r', CLONE_TOKENS);
assert.deepEqual(cloneCounts({ 'a.lua': RUN, 'b.lua': RUN }), { 'a.lua': 1, 'b.lua': 1 });
assert.deepEqual(
	cloneCounts({ 'a.lua': line('r', CLONE_TOKENS - 1), 'b.lua': line('r', CLONE_TOKENS - 1) }),
	{},
	'a run one token short is no clone'
);
assert.deepEqual(cloneCounts({ 'a.lua': RUN, 'b.lua': line('s', CLONE_TOKENS) }), {});
assert.deepEqual(
	cloneCounts({
		'a.lua': `${line('r', CLONE_TOKENS - 2)} ab c`,
		'b.lua': `${line('r', CLONE_TOKENS - 2)} a bc`
	}),
	{},
	'the same letters cut into other tokens are no clone'
);
assert.deepEqual(
	cloneCounts({ 'a.lua': `x y ${RUN}`, 'b.lua': `z\n${RUN}` }),
	{},
	'only a run that starts a line is compared'
);
assert.deepEqual(
	cloneCounts({ 'a.lua': `x ${RUN}`, 'b.lua': `z\n${RUN}` }),
	{},
	'nor from its second word'
);
assert.deepEqual(cloneCounts({ 'a.lua': `x y\n${RUN}\nz`, 'b.lua': `w\n${RUN}` }), {
	'a.lua': 1,
	'b.lua': 1
});
assert.deepEqual(
	cloneCounts({ 'a.lua': `${RUN}\n1\n${RUN}` }),
	{ 'a.lua': 2 },
	'twice in one file'
);
assert.deepEqual(
	cloneCounts({ 'a.lua': Array.from({ length: 2 * CLONE_TOKENS - 1 }, () => 'q').join('\n') }),
	{},
	'a run overlapping itself is not its own twin'
);
assert.deepEqual(
	cloneCounts({ 'a.lua': Array.from({ length: 2 * CLONE_TOKENS }, () => 'q').join('\n') }),
	{ 'a.lua': 1 },
	'two repeats that touch are one run'
);
const OTHER = line('o', CLONE_TOKENS);
assert.deepEqual(
	cloneCounts({
		'a.lua': `${RUN}\n${OTHER}`,
		'b.lua': RUN,
		'c.lua': `x\n${OTHER}`
	}),
	{ 'a.lua': 1, 'b.lua': 1, 'c.lua': 1 },
	'two cloned runs that touch count once'
);
assert.deepEqual(
	cloneCounts({ 'a.lua': `${RUN}\n1\n${OTHER}`, 'b.lua': RUN, 'c.lua': OTHER }),
	{ 'a.lua': 2, 'b.lua': 1, 'c.lua': 1 },
	'one token between two cloned runs keeps them apart'
);
{
	// Runs are found in the order their hashes occur elsewhere, not in file order.
	const windows = (starts, hashes) => ({
		windows: { starts, hashes: hashes.map((h) => h.repeat(LIMITS.HASH_CHARS)).join('') }
	});
	const facts = new Map([
		['b', windows([0, 500], ['z', 'y'])],
		['a', windows([0, 90, 200], ['y', 'x', 'z'])]
	]);
	assert.deepEqual(Object.fromEntries(clones(facts)), { a: 2, b: 2 });
}

// ==============================
// ======= 3/ Import graph =======
// ==============================

const imports = (lang, ...list) => ({ lang, imports: list });
const graphOf = (files, places) =>
	Object.fromEntries(importGraph(new Map(Object.entries(files)), places));

assert.deepEqual(
	graphOf({
		'd/a.js': imports(
			'js',
			'./b.js',
			'./c',
			'./e',
			'./f',
			'./g',
			'./h',
			'../k.js',
			'./typed.js',
			'./none.js',
			'./a.js'
		),
		'd/b.js': imports('js'),
		'd/c.js': imports('js'),
		'd/e.cjs': imports('js'),
		'd/f.mjs': imports('js'),
		'd/g.ts': imports('js'),
		'd/h/index.js': imports('js'),
		'd/typed.ts': imports('js'),
		'k.js': imports('js', './d/typedxjs')
	})['d/a.js'],
	['d/b.js', 'd/c.js', 'd/e.cjs', 'd/f.mjs', 'd/g.ts', 'd/h/index.js', 'k.js', 'd/typed.ts'],
	'each form a JavaScript import takes, without itself nor an unknown file'
);
assert.deepEqual(
	graphOf({ 'a.lua': imports('lua', 'b'), 'b.lua': imports('lua') })['a.lua'],
	['b.lua'],
	'a file at the root'
);
assert.deepEqual(graphOf({ 'a.js': imports('js', './b.js.js'), 'b.js.ts': imports('js') }), {
	'a.js': ['b.js.ts'],
	'b.js.ts': []
});
assert.deepEqual(graphOf({ 'a.js': imports('js', './b.jsx'), 'b.tsx': imports('js') })['a.js'], []);

const LINUX = `${TREES_REL}/linux`;
const PACKAGES = repoPaths.rel('packages');
const MACOS = `${TREES_REL}/macos`;
const lua = {
	[`${LINUX}/main.lua`]: imports('lua', 'core.text', 'core.menu', 'absent', 'text'),
	[`${LINUX}/deep/core/text.lua`]: imports('lua'),
	[`${LINUX}/core/text.lua`]: imports('lua'),
	[`${LINUX}/core/menu/init.lua`]: imports('lua'),
	[`${LINUX}/core/only.lua`]: imports('lua'),
	[`${MACOS}/main.lua`]: imports('lua', 'core.text', 'core.menu', 'core.only'),
	[`${MACOS}/core/text.lua`]: imports('lua'),
	'z.js': imports('js', './core/text.lua')
};
const luaGraph = graphOf(lua);
assert.deepEqual(luaGraph[`${LINUX}/main.lua`], [
	`${LINUX}/core/text.lua`,
	`${LINUX}/core/menu/init.lua`,
	`${LINUX}/core/text.lua`
]);
assert.deepEqual(
	luaGraph[`${MACOS}/main.lua`],
	[`${MACOS}/core/text.lua`, `${LINUX}/core/menu/init.lua`, `${LINUX}/core/only.lua`],
	'the tree of the requiring file comes first, another one when it holds none'
);
assert.deepEqual(
	graphOf({
		[`${PACKAGES}/a/one/src/x.lua`]: imports('lua', 'dep'),
		[`${PACKAGES}/a/one/other/long/dep.lua`]: imports('lua'),
		[`${PACKAGES}/a/two/dep.lua`]: imports('lua')
	})[`${PACKAGES}/a/one/src/x.lua`],
	[`${PACKAGES}/a/one/other/long/dep.lua`],
	'a package is its own tree'
);
assert.deepEqual(
	graphOf({ 'a.lua': imports('lua', 'b'), 'b.luax': imports('lua'), 'b.js': imports('js') })[
		'a.lua'
	],
	[],
	'a Lua name never reaches a file of another language'
);
{
	const mounted = `${PACKAGES}/features/keys/src/common/engine.lua`;
	const files = {
		[`${LINUX}/main.lua`]: imports('lua', 'keys.engine'),
		[mounted]: imports('lua', 'main')
	};
	assert.deepEqual(graphOf(files)[`${LINUX}/main.lua`], [], 'without its place it is not found');
	assert.deepEqual(graphOf(files, new Map([[mounted, `${LINUX}/keys/engine.lua`]])), {
		[`${LINUX}/main.lua`]: [mounted],
		[mounted]: [`${LINUX}/main.lua`]
	});
}

// ==============================
// ======= 4/ Cycles =======
// ==============================

const cycle = (graph) => [...cycleMembers(new Map(Object.entries(graph)))].sort();
const CYCLES = [
	[{ a: ['b'], b: ['c'], c: [] }, []],
	[{ a: ['a'] }, []],
	[{ a: ['b'], b: ['a'] }, ['a', 'b']],
	[{ a: ['b'], b: ['c'], c: ['a'], d: ['a'] }, ['a', 'b', 'c']],
	[{ a: ['b', 'c'], b: ['d'], c: ['d'], d: [] }, []],
	[{ a: ['b', 'c'], b: [], c: ['a', 'b'] }, ['a', 'c']],
	[{ a: ['b'], b: ['c'], c: ['b', 'd'], d: ['e'], e: ['d'] }, ['b', 'c', 'd', 'e']],
	[{ a: ['b'], b: ['c', 'd'], c: ['b'], d: ['a'] }, ['a', 'b', 'c', 'd']],
	[{ a: ['b'], b: ['c'], c: ['d', 'a'], d: ['b'] }, ['a', 'b', 'c', 'd']],
	// b leads to a component already closed: it joins no cycle through it.
	[{ a: ['b'], b: ['a'], c: ['a', 'd'], d: ['a'] }, ['a', 'b']],
	// c reaches a first, then b: the later, higher index must not hide the cycle.
	[{ a: ['b'], b: ['c'], c: ['a', 'b'] }, ['a', 'b', 'c']],
	[{ a: ['outside'] }, []]
];
for (const [graph, expected] of CYCLES)
	assert.deepEqual(cycle(graph), expected, JSON.stringify(graph));

// ==============================
// ======= 5/ Dead exports =======
// ==============================

const words = new Map([
	['a.js', ['used', 'alone', 'twice']],
	['b.js', ['used', 'other']],
	['c.js', ['used']]
]);
const exporting = (...names) => ({ exports: names });
const dead = (facts) => Object.fromEntries(deadExports(new Map(Object.entries(facts)), words));
for (const file of words.keys())
	assert.deepEqual(dead({ [file]: exporting('used') }), {}, `${file}: others spell it`);
assert.deepEqual(dead({ 'a.js': exporting('used', 'alone', 'alone', 'unspelled') }), { 'a.js': 2 });
assert.deepEqual(dead({ 'b.js': exporting('alone') }), {}, 'spelled by one other file is alive');
assert.deepEqual(
	Object.fromEntries(
		deadExports(new Map([['a.js', exporting('w')]]), new Map([['a.js', ['w', 'w']]]))
	),
	{ 'a.js': 1 },
	'spelling it twice in its own file keeps it dead'
);

// ==============================
// ======= 6/ All together =======
// ==============================

{
	const long = `${RUN}\n`;
	const files = {
		'a.js': `import './b.js';\nexport const lonely = 1;\n${'\n'.repeat(FILE_LINES)}`,
		'b.js': "import './a.js';\n",
		'c.lua': long,
		'd.lua': long,
		'e.lua': 'local M = {}\nreturn M'
	};
	const spelled = new Map(Object.entries(files).map(([file, text]) => [file, wordsOf(text)]));
	assert.deepEqual(crossFile(factsOf(files), spelled), {
		'a.js': { long_file: 1, import_cycle: 1, dead_export: 1 },
		'b.js': { import_cycle: 1 },
		'c.lua': { duplicate_block: 1 },
		'd.lua': { duplicate_block: 1 }
	});
}

console.log('cross-file quality: ok');
