// tools/test/test-split-folder.cjs

/**
 * ==============================================================================
 * MODULE: Folder Splitter Test
 * DESCRIPTION:
 * The split-folder command and its two libraries must place every file the map names, let a
 * late file of a branch follow through a `*` row, list a lost file, refuse
 * a doubled place, rewrite each spelling of a moved file and nothing that only looks like
 * one, keep the depth hops of a moved file true, and change nothing when it
 * runs a second time.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { parseMap, planSplit, rowsOfRange } = require('../lib/modules/path-moves.cjs');
const {
	bareMentions,
	emptied,
	rewriteFile,
	rootedPatterns
} = require('../lib/modules/path-rewrites.cjs');
const { followNames } = require('../lib/modules/anchored-names.cjs');

const MAP = 'kit/box/a.cjs\tkit/box/one/a.cjs\nkit/box/*-list.json\tkit/box/lists/\n';
const tracked = [
	'kit/box/a.cjs',
	'kit/box/b.cjs',
	'kit/box/x-list.json',
	'kit/lib/u.cjs',
	'main.cjs'
];
/** One folder up; the fixtures spell every hop with it. */
const UP = '..';
const above = (level) => `.parents[${level}]`;
const ids = { kit: 'kit', 'kit.box': 'kit/box' };

const folders = (files) => {
	const known = new Set(files);
	for (const file of files)
		for (let at = file; at.includes('/'); ) {
			at = at.slice(0, at.lastIndexOf('/'));
			known.add(at);
		}
	return (p) => known.has(p);
};

// The map.
assert.throws(() => parseMap('kit/a\n'), /expected/);
assert.throws(() => parseMap('kit/a\tkit/b\nkit/a\tkit/c\n'), /given twice/);
assert.throws(() => parseMap('kit/*.json\tkit/lists\n'), /ending in/);
assert.throws(() => parseMap('kit/*/a.json\tkit/lists/\n'), /last segment/);

// The plan.
const rows = parseMap(`# comment\n\n${MAP}`);
const { places, moves } = planSplit(rows, tracked);
assert.deepEqual(moves, [
	{ from: 'kit/box/a.cjs', to: 'kit/box/one/a.cjs' },
	{ from: 'kit/box/x-list.json', to: 'kit/box/lists/x-list.json' }
]);
assert.deepEqual(planSplit(rows, tracked.slice(1)).gone, ['kit/box/a.cjs'], 'removed since');
assert.throws(() => planSplit(rows, [...tracked, 'kit/box/one/a.cjs']), /both exist/);
assert.throws(
	() => planSplit(parseMap('kit/box/a.cjs\tz\nkit/box/b.cjs\tz\n'), tracked),
	/both go to/
);

assert.deepEqual(
	planSplit(parseMap('kit/**\tset/\nkit/lib/u.cjs\tu.cjs\n'), tracked).moves.map(({ to }) => to),
	['u.cjs', 'set/box/a.cjs', 'set/box/b.cjs', 'set/box/x-list.json'],
	'a ** row takes a whole folder, and an exact row wins'
);
assert.throws(() => parseMap('kit/**.cjs\tset/\n'), /last segment/);

// A file at the new place that the * row does not name was never at the old one.
assert.deepEqual(
	[...planSplit(rows, [...tracked, 'kit/box/lists/y-list.json', 'kit/box/lists/notes.md']).places],
	[...places, ['kit/box/y-list.json', 'kit/box/lists/y-list.json']]
);

// Every spelling of a moved file, from a file that stays.
const patterns = rootedPatterns(places, ids);
const context = { places, patterns, exists: folders(tracked) };
const stay = (text) => rewriteFile(text, 'main.cjs', 'main.cjs', context);
for (const [before, after] of [
	['node kit/box/a.cjs --check', 'node kit/box/one/a.cjs --check'],
	['See kit/box/a.cjs.', 'See kit/box/one/a.cjs.'],
	["require('./kit/box/a.cjs')", "require('./kit/box/one/a.cjs')"],
	["require('./kit/box/a')", "require('./kit/box/one/a')"],
	[`node ${UP}/${UP}/kit/box/a.cjs`, `node ${UP}/${UP}/kit/box/one/a.cjs`],
	['. "$here\\kit\\box\\a.cjs"', '. "$here\\kit\\box\\one\\a.cjs"'],
	['"$ROOT/kit/box/a.cjs"', '"$ROOT/kit/box/one/a.cjs"'],
	['"${REPO_DIR}/kit/box/a.cjs"', '"${REPO_DIR}/kit/box/one/a.cjs"'],
	["'{kit.box}/x-list.json'", "'{kit.box}/lists/x-list.json'"],
	['ROOT .. "/kit/box/a.cjs"', 'ROOT .. "/kit/box/one/a.cjs"'],
	["load('box/a.cjs')", "load('box/one/a.cjs')"],
	["tool('box', 'a.cjs')", "tool('box', 'one/a.cjs')"],
	["'{kit}/box/x-list.json'", "'{kit}/box/lists/x-list.json'"],
	["rel('kit', 'box/a.cjs')", "rel('kit', 'box/one/a.cjs')"],
	["rel('kit', 'box', 'a.cjs')", "rel('kit', 'box', 'one/a.cjs')"],
	["`${repoPath('{kit.box}')}/a.cjs`", "`${repoPath('{kit.box}')}/one/a.cjs`"],
	["rel('kit.box') + '/a.cjs'", "rel('kit.box') + '/one/a.cjs'"],
	["rel('kit.box', 'a.cjs')", "rel('kit.box', 'one/a.cjs')"],
	["`node ${rel('kit.box')}/a.cjs`", "`node ${rel('kit.box')}/one/a.cjs`"],
	["join(ROOT, 'kit', 'box', 'a.cjs')", "join(ROOT, 'kit', 'box', 'one/a.cjs')"],
	['/^node kit\\/box\\/a\\.cjs$/', '/^node kit\\/box\\/one\\/a\\.cjs$/'],
	["RegExp('kit/box/a\\\\.cjs')", "RegExp('kit/box/one/a\\\\.cjs')"],
	["join(__dirname, 'kit/box/a.cjs')", "join(__dirname, 'kit/box/one/a.cjs')"]
])
	assert.equal(stay(before), after);
for (const same of [
	'kit/box/b.cjs',
	'other/kit/box/a.cjs',
	'kit/box/a.cjs.bak',
	'/^node kit\\/box\\/b\\.cjs$/',
	'. "$here\\kit\\box\\b.cjs"',
	"rel('kit.boxes', 'a.cjs')",
	'https://example.org/kit/box/a.cjs',
	'kit/box/a.cjs // move-folder: history'
])
	assert.equal(stay(same), same);

// A sibling that stays reaches the moved file, and the moved file reaches back.
assert.equal(
	rewriteFile("require('./a.cjs')", 'kit/box/b.cjs', 'kit/box/b.cjs', context),
	"require('./one/a.cjs')"
);
const moved = (text, name = 'a.cjs') =>
	rewriteFile(text, `kit/box/${name}`, `kit/box/one/${name}`, context);
for (const [before, after] of [
	[`require('${UP}/lib/u.cjs')`, `require('${UP}/${UP}/lib/u.cjs')`],
	["require('./b.cjs')", `require('${UP}/b.cjs')`],
	["join(__dirname, 'x-list.json')", `join(__dirname, '${UP}/lists/x-list.json')`],
	[`path.startsWith('${UP}/')`, `path.startsWith('${UP}/')`],
	["require('./' + name)", "require('./' + name)"],
	["name.replace(/^box\\./, '')", "name.replace(/^box\\./, '')"],
	[`'- ${UP}/{}/: the logs'.format(LOGS)`, `'- ${UP}/{}/: the logs'.format(LOGS)`],
	[`'$ORIGIN/${UP}/lib'`, `'$ORIGIN/${UP}/lib'`],
	[`'@loader_path/${UP}/lib'`, `'@loader_path/${UP}/lib'`],
	[`write('sources = "${UP}/${UP}/text/a"')`, `write('sources = "${UP}/${UP}/text/a"')`],
	[`resolve(__dirname, '${UP}', '${UP}')`, `resolve(__dirname, '${UP}', '${UP}', '${UP}')`],
	[`resolve(__dirname, '${UP}/${UP}')`, `resolve(__dirname, '${UP}/${UP}/${UP}')`],
	[
		`resolve(__dirname, '${UP}/${UP}/out/new.txt')`,
		`resolve(__dirname, '${UP}/${UP}/${UP}/out/new.txt')`
	]
])
	assert.equal(moved(before), after);
assert.equal(
	moved(`Path(__file__).resolve()${above(2)} / Path(__file__)${above(0)}`, 'p.py'),
	`Path(__file__).resolve()${above(3)} / Path(__file__)${above(0)}`
);
assert.equal(
	moved(`join(os.path.dirname(os.path.abspath(__file__)), "${UP}", "${UP}")`, 'p.py'),
	`join(os.path.dirname(os.path.abspath(__file__)), "${UP}", "${UP}", "${UP}")`
);
assert.equal(
	moved('os.path.dirname(os.path.dirname(os.path.abspath(__file__)))', 'p.py'),
	'os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))'
);
assert.equal(moved(`$PSScriptRoot '${UP}\\${UP}'`, 'p.ps1'), `$PSScriptRoot '${UP}\\${UP}\\${UP}'`);
assert.equal(moved(`$PSScriptRoot '${UP}\\gone'`, 'p.ps1'), `$PSScriptRoot '${UP}\\gone'`);
// A file that goes into the folder it names reaches it as its own.
const inside = { ...context, exists: folders([...tracked, 'kit/box/one/c.cjs']) };
assert.equal(
	rewriteFile("list('./one/')", 'kit/box/a.cjs', 'kit/box/one/a.cjs', inside),
	"list('./')"
);
// A Python file that goes up counts one folder less.
assert.equal(
	rewriteFile('Path(__file__).parent.parent.parent', 'kit/box/deep/p.py', 'kit/box/p.py', context),
	'Path(__file__).parent.parent'
);
// Another module's file, or a program held in a string, is not counted from here.
for (const same of [
	`Path(owner.__file__)${above(2)}`,
	`from pathlib import Path\nPROGRAM = "pathlib.Path(__file__)${above(2)}"`
])
	assert.equal(moved(same, 'p.py'), same);
assert.equal(moved('Path(__file__).resolve().parent.parent', 'p.py').split('.parent').length, 4);
assert.equal(moved('Path(__file__).resolve().parent', 'p.py').split('.parent').length, 2);

// After the split: nothing left to do, and a branch's late work still lands.
const after = [
	'kit/box/one/a.cjs',
	'kit/box/b.cjs',
	'kit/box/lists/x-list.json',
	'kit/box/late-list.json',
	'kit/lib/u.cjs',
	'kit/lib/v.cjs'
];
const again = planSplit(rows, after);
assert.deepEqual(again.moves, [
	{ from: 'kit/box/late-list.json', to: 'kit/box/lists/late-list.json' }
]);
const second = { places: again.places, patterns, exists: folders(after), late: true };
const late = (text) => rewriteFile(text, 'kit/box/a.cjs', 'kit/box/one/a.cjs', second);
assert.equal(late(`require('${UP}/${UP}/lib/u.cjs')`), `require('${UP}/${UP}/lib/u.cjs')`);
assert.equal(late(`require('${UP}/lib/v.cjs')`), `require('${UP}/${UP}/lib/v.cjs')`);
// Written from the new folder, before the file it names moved in its turn.
assert.equal(late(`require('${UP}/x-list.json')`), `require('${UP}/lists/x-list.json')`);
assert.equal(late("join(__dirname, 'x-list.json')"), `join(__dirname, '${UP}/lists/x-list.json')`);
assert.equal(
	rewriteFile('kit/box/x-list.json', 'main.cjs', 'main.cjs', { ...second, late: false }),
	'kit/box/lists/x-list.json',
	'a file moved by a * row keeps its old name known'
);

// kit/box/lists.cjs went into the folder that has its name: that name is the folder's now.
const same = planSplit(parseMap('kit/box/lists.cjs\tkit/box/lists/lists.cjs\n'), [
	'kit/box/lists/lists.cjs'
]).places;
const out = planSplit(parseMap('kit/box/in/z.cjs\tkit/box/far/in/z.cjs\n'), [
	'kit/box/in/z.cjs'
]).places;
const leaving = { places: out, patterns: rootedPatterns(out, ids), exists: () => false };
for (const [before, after] of [
	['{kit}/box/in/z.cjs', '{kit}/box/far/in/z.cjs'],
	['{kit.box}/in/z.cjs', '{kit.box}/far/in/z.cjs'],
	["rel('kit.box') + '/in/z.cjs'", "rel('kit.box') + '/far/in/z.cjs'"],
	["rel('kit.box', 'in', 'z.cjs')", "rel('kit.box', 'far/in/z.cjs')"]
])
	assert.equal(rewriteFile(before, 'main.cjs', 'main.cjs', leaving), after, 'it left its folder');
const settled = { places: same, patterns: rootedPatterns(same, ids), exists: () => false };
for (const text of [
	'kit/box/lists/lists.cjs',
	'{kit.box}/lists/lists.cjs',
	"rel('kit.box', 'lists', 'lists.cjs')"
])
	assert.equal(rewriteFile(text, 'main.cjs', 'main.cjs', settled), text);

// A name many folders hold asks only the folder the file says: a large map never ended.
const crowd = new Map(
	Array.from({ length: 50 }, (_, at) => [`kit/f${at}/n.cjs`, `kit/f${at}/in/n.cjs`])
);
let asked = 0;
const watched = new Proxy({}, { ownKeys: () => (asked++, []) });
const crowded = { places: crowd, folders: emptied(crowd), ids: watched, exists: () => false };
assert.equal(
	followNames("const BOX = 'kit/f7';\njoin(BOX, 'n.cjs');", 'main.cjs', 'main.cjs', crowded),
	"const BOX = 'kit/f7';\njoin(BOX, 'in/n.cjs');"
);
assert.equal(asked, 2, 'the ids read once for the map, once for the one folder said');

// Names a script may build go to a person, and so does a pattern over an emptied folder.
const names = new Map([['a.cjs', 'kit/box/one']]);
const mentions = (text, dir = 'kit') =>
	bareMentions(text, dir, { names, emptied: ['kit/box'] }).map(({ line }) => line);
assert.deepEqual(mentions('x\nrun a.cjs.\nmy-a.cjs one/a.cjs\nold/a.cjs\n// a.cjs'), [2, 4]);
assert.deepEqual(mentions('run a.cjs', 'kit/box/one'), [], 'beside the moved file');
assert.deepEqual(
	mentions('"kit/box/*.cjs"\n"{kit.box}/x-*.json"\n"kit/box/**/*.cjs"\n"box2/*"'),
	[1, 2]
);

// A map read from Git: the branch's own files follow their neighbors.
const renames = [
	{ from: 'old/ui/a.js', to: 'pkg/src/ui/a.js' },
	{ from: 'old/ui/deep/b.js', to: 'pkg/src/ui/deep/b.js' },
	{ from: 'flat/c.js', to: 'flat/one/c.js' },
	{ from: 'flat/d.js', to: 'flat/two/d.js' }
];
const range = (late, taken = []) => rowsOfRange(renames, late, (file) => taken.includes(file));
assert.deepEqual(range(['old/ui/deep/new.js', 'old/ui/more/new.js', 'else/x.js']), {
	rows: [
		...renames,
		{ from: 'old/ui/deep/new.js', to: 'pkg/src/ui/deep/new.js' },
		{ from: 'old/ui/more/new.js', to: 'pkg/src/ui/more/new.js' }
	],
	unplaced: []
});
assert.deepEqual(range(['flat/new.js']).unplaced, [
	{ file: 'flat/new.js', folders: ['flat/one', 'flat/two'] }
]);
assert.deepEqual(range(['old/ui/new.js'], ['pkg/src/ui/new.js']).rows, renames, 'a taken place');

console.log('PASS: the folder splitter places files and follows every reference.');
