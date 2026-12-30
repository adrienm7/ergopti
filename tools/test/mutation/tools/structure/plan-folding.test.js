// tools/test/mutation/tools/structure/plan-folding.test.js

/**
 * ==============================================================================
 * MODULE: Folders Left With One File
 * DESCRIPTION:
 * A folder that names a single file says nothing: the plan gives that file to the
 * parent folder, except where another driver has the same folder in full, where
 * codegen reads the folder by path, or where a test runner finds its suites by it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { openPlan } = worlds;

/**
 * The targets after the pass. `full` names folders that hold two more files,
 * `today` gives the entry count of each present folder.
 */
function fold(targets, { full = [], today = {}, markers = [] } = {}) {
	const plan = openPlan({}, { PLATFORM_MARKERS: markers });
	const more = full.flatMap((folder) => [`${folder}/more_1.txt`, `${folder}/more_2.txt`]);
	const map = new Map([...targets, ...more].map((target, index) => [`old/${index}`, target]));
	plan.foldSingletons(map, new Map(Object.entries(today)));
	const found = [...map.values()];
	assert.deepEqual(found.slice(targets.length), more);
	return found.slice(0, targets.length);
}

/** Each case: the folders' files, and where they go. A bare list goes nowhere. */
function table(cases) {
	for (const [name, targets, expected = targets, options] of cases)
		test(name, () => assert.deepEqual(fold(targets, options), expected));
}

const FEATURE = { full: ['linux/aa'] };
const SUITE = { full: ['linux/tests', 'linux/tests/unit', 'linux/tests/unit/aa'] };
/** The case of one file, below a folder that stays. */
const one = (from, to, options = FEATURE) => [[from], [to], options];

table([
	[
		'the file of a lone folder takes the folder name in front of its own',
		...one('linux/aa/bb/x.lua', 'linux/aa/bb_x.lua')
	],
	[
		'a file that already starts with the folder name keeps it',
		...one('linux/aa/bb/bb_x.lua', 'linux/aa/bb_x.lua')
	],
	['an entry point becomes the folder', ...one('linux/aa/bb/init.lua', 'linux/aa/bb.lua')],
	['a bridge becomes the folder', ...one('linux/aa/bb/bridge.lua', 'linux/aa/bb.lua')],
	[
		'a role folder folds without leaving its name',
		...one('linux/aa/engine/x.lua', 'linux/aa/x.lua')
	],
	['a folder of two files stays', ['linux/aa/x.lua', 'linux/aa/y.lua']],
	['the root of a tree is no folder to fold', ['linux/x.lua']],
	[
		'every driver folds',
		['windows/aa/x.ahk', 'macos/bb/y.lua'],
		['windows/aa_x.ahk', 'macos/bb_y.lua']
	],
	['the shared tree folds', ['_shared/aa/x.lua'], ['_shared/aa_x.lua']],
	['a folder outside the four trees is left alone', ['extensions/aa/x.lua']],
	['shared data keeps the folders codegen reads', ['_shared/aa/data/x.json', '_shared/aa/y.lua']],
	['shared data at the root keeps its folders', ['_shared/data/aa/x.json', '_shared/data/y.json']],
	['the data of a driver folds like its code', ...one('linux/aa/data/x.json', 'linux/aa/x.json')],
	['third-party code keeps its layout', ...one('linux/aa/vendor/x.lua', 'linux/aa/vendor/x.lua')],
	['a retired file is no entry', [null, 'linux/aa/bb/x.lua'], [null, 'linux/aa/bb_x.lua'], FEATURE]
]);

table([
	[
		'a folder another driver has in full stays',
		['linux/aa/x.lua', 'macos/aa/x.lua', 'macos/aa/y.lua']
	],
	[
		'the largest counterpart decides, whatever the order',
		['macos/aa/x.lua', 'macos/aa/y.lua', 'linux/aa/x.lua', 'windows/aa/x.ahk']
	],
	[
		'two lone counterparts both fold',
		['linux/aa/x.lua', 'macos/aa/x.lua'],
		['linux/aa_x.lua', 'macos/aa_x.lua']
	],
	[
		'at any depth',
		['linux/aa/bb/x.lua'],
		undefined,
		{ full: ['linux/aa', 'macos/aa', 'macos/aa/bb'] }
	],
	[
		'a counterpart is the same folder, not one whose name reads alike',
		['linux/aa/bb/x.lua'],
		['linux/aa/bb_x.lua'],
		{ full: ['linux/aa', 'macos/aabb'] }
	],
	[
		'the shared mirror counts as a counterpart',
		['linux/aa/x.lua', '_shared/aa/x.lua', '_shared/aa/y.lua']
	],
	[
		'a test folder follows no counterpart',
		['linux/tests/unit/aa/bb/test_x.lua'],
		['linux/tests/unit/aa/test_x.lua'],
		{
			full: [
				...SUITE.full,
				'macos/tests',
				'macos/tests/unit',
				'macos/tests/unit/aa',
				'macos/tests/unit/aa/bb'
			]
		}
	]
]);

table([
	['a folder with nothing but a README is retired', ...one('linux/aa/bb/README.md', null)],
	[
		'the folder it leaves with one file folds in turn',
		['linux/aa/bb/README.md', 'linux/aa/x.lua'],
		[null, 'linux/aa_x.lua'],
		{ full: ['linux'] }
	],
	[
		'a README that declares an absent platform domain stays',
		['linux/platform/bb/README.md'],
		undefined,
		{ full: ['linux/platform'], markers: [{ file: 'linux/platform/bb/README.md' }] }
	],
	[
		'the marker of another domain protects nothing',
		['linux/platform/bb/README.md'],
		[null],
		{ full: ['linux/platform'], markers: [{ file: 'linux/platform/cc/README.md' }] }
	],
	[
		'only the README of a declared domain is held',
		['linux/platform/bb/x.md'],
		['linux/platform/bb_x.md'],
		{ full: ['linux/platform'], markers: [{ file: 'linux/platform/bb/x.md' }] }
	],
	[
		'the README of a test folder goes to its parent',
		...one('linux/tests/unit/aa/bb/README.md', 'linux/tests/unit/aa/README.md', SUITE)
	]
]);

table([
	[
		'a folder holding one folder takes its content',
		['linux/aa/bb/x.lua', 'linux/aa/bb/y.lua'],
		['linux/aa/x.lua', 'linux/aa/y.lua']
	],
	[
		'a chain of folders ends as one file',
		['linux/aa/bb/cc/x.lua', 'linux/o.lua'],
		['linux/aa_x.lua', 'linux/o.lua']
	],
	[
		'a content whose name would meet its own folder is still hoisted',
		['linux/aa/bb/bb.lua', 'linux/aa/bb/y.lua'],
		['linux/aa/bb.lua', 'linux/aa/y.lua']
	],
	[
		'a test folder the plan creates takes the content of the one it creates',
		['linux/tests/unit/aa/bb/test_x.lua', 'linux/tests/unit/aa/bb/test_y.lua'],
		['linux/tests/unit/aa/test_x.lua', 'linux/tests/unit/aa/test_y.lua'],
		{ full: SUITE.full.slice(0, 2) }
	],
	[
		'so does one the plan empties down to one folder',
		['linux/tests/unit/aa/bb/test_x.lua', 'linux/tests/unit/aa/bb/test_y.lua'],
		['linux/tests/unit/aa/test_x.lua', 'linux/tests/unit/aa/test_y.lua'],
		{
			full: SUITE.full.slice(0, 2),
			today: { 'linux/tests/unit/aa': 2, 'linux/tests/unit/aa/bb': 2 }
		}
	],
	[
		'a test folder that held one folder today keeps it',
		['linux/tests/unit/aa/bb/test_x.lua', 'linux/tests/unit/aa/bb/test_y.lua'],
		undefined,
		{ full: SUITE.full.slice(0, 2), today: { 'linux/tests/unit/aa': 1 } }
	],
	[
		'a feature keeps the test folder that is all it holds today',
		['linux/aa/test/x.lua', 'linux/aa/test/y.lua'],
		undefined,
		{ full: ['linux'], today: { 'linux/aa': 1, 'linux/aa/test': 2 } }
	],
	[
		'a folder that repeats the name of its parent stays when their files share one',
		['linux/aa/bb/bb/z.lua', 'linux/aa/bb/bb/w.lua', 'linux/aa/bb/z.lua'],
		undefined,
		{ full: ['linux'] }
	],
	[
		'and a folder of one file today is not taken apart by the new one above it',
		['linux/tests/unit/aa/bb/test_x.lua'],
		undefined,
		{ full: SUITE.full.slice(0, 2), today: { 'linux/tests/unit/aa/bb': 1 } }
	]
]);

table([
	[
		'a name already taken leaves the file for review',
		['linux/aa/bb/x.lua', 'linux/aa/bb_x.lua'],
		undefined,
		FEATURE
	],
	[
		'a name a folder takes leaves the file for review',
		['linux/aa/bb/x', 'linux/aa/bb_x/y', 'linux/aa/bb_x/z'],
		undefined,
		FEATURE
	],
	[
		'a name another folder frees is taken in the next round',
		['linux/aa/bb/x', 'linux/aa/bb_x/y'],
		['linux/aa/bb_x', 'linux/aa/bb_x_y'],
		FEATURE
	],
	[
		'a folder whose content would meet a name of its parent stays',
		['linux/aa/bb/bb', 'linux/aa/bb/y.lua'],
		['linux/aa/bb', 'linux/aa/y.lua'],
		{ full: ['linux'] }
	],
	[
		'a test folder of one file today is left to its suite',
		['linux/tests/unit/aa/bb/test_x.lua'],
		undefined,
		{ ...SUITE, today: { 'linux/tests/unit/aa/bb': 1 } }
	],
	[
		'a test folder the plan empties down to one file folds',
		['linux/tests/unit/aa/bb/test_x.lua'],
		['linux/tests/unit/aa/test_x.lua'],
		{ ...SUITE, today: { 'linux/tests/unit/aa/bb': 2 } }
	],
	[
		'a code folder of one file today folds',
		['linux/aa/bb/x.lua'],
		['linux/aa/bb_x.lua'],
		{ ...FEATURE, today: { 'linux/aa/bb': 1 } }
	],
	[
		'a test never lands loose beside the features',
		['linux/tests/unit/bb/test_y.lua'],
		undefined,
		SUITE
	],
	[
		'a test of a core or platform domain never lands beside the domains',
		['linux/tests/unit/core/bb/test_y.lua', 'linux/tests/unit/platform/bb/test_y.lua'],
		undefined,
		{ full: [...SUITE.full, 'linux/tests/unit/core', 'linux/tests/unit/platform'] }
	],
	[
		'a test below a core domain folds into it',
		['linux/tests/unit/core/aa/bb/test_x.lua'],
		['linux/tests/unit/core/aa/test_x.lua'],
		{ full: [...SUITE.full, 'linux/tests/unit/core', 'linux/tests/unit/core/aa'] }
	],
	[
		'a shared test folder folds at any depth',
		['_shared/tests/aa/test_x.lua'],
		['_shared/tests/test_x.lua'],
		{ full: ['_shared/tests'] }
	],
	[
		'a test folder inside a feature gives its file unchanged',
		...one('linux/aa/test/x.lua', 'linux/aa/x.lua')
	]
]);
