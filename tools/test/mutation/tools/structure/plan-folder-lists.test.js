// tools/test/mutation/tools/structure/plan-folder-lists.test.js

/**
 * ==============================================================================
 * MODULE: Lists Of Sibling Folders
 * DESCRIPTION:
 * A scanner lists the folders of a driver it reads. When a step moves a file
 * from one of them into a new folder beside it, the list gains that folder in
 * its own form, or the scan stops covering the file.
 * ==============================================================================
 */

import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { planWorld, table } = worlds;
const JS = '{tools}/zz/x.cjs';

const FOLDERS = {
	'linux/pp/a.lua': 'linux/qq/a.lua',
	'linux/pp/b.lua': 'linux/pp/b.lua',
	'linux/rr/c.lua': 'linux/rr/c.lua',
	'linux/tt/d.lua': 'linux/tt/d.lua',
	'linux/top.lua': 'linux/top.lua',
	'linux/up/u.lua': 'linux/u.lua',
	'macos/mo/x.lua': 'macos/mo/x.lua',
	'linux/tests/unit/pp/t.lua': 'linux/tests/unit/vv/t.lua',
	'linux/tests/unit/ww/u.lua': 'linux/tests/unit/ww/u.lua',
	'linux/deep/one/two/a.lua': 'linux/deep/one/other/a.lua',
	'linux/gone/a.lua': null,
	'macos/pp/a.lua': 'macos/mm/a.lua',
	'macos/rr/b.lua': 'macos/rr/b.lua',
	'macos/tt/b.lua': 'macos/tt/b.lua',
	'_shared/pp/a.lua': '_shared/zz/a.lua',
	'_shared/rr/a.lua': '_shared/rr/a.lua'
};
table(test, () => planWorld(FOLDERS), [
	[
		'a list of sibling folders gains the one a file enters',
		'~/linux/rr/c.lua',
		'L = { "pp", "rr" }',
		'tree-list: { "pp", "rr" } => { "pp", "rr", "qq" } (~/linux)'
	],
	[
		'in the form of its last element',
		'~/linux/rr/c.lua',
		"L = [ 'rr/' , 'pp/' ]",
		"tree-list: [ 'rr/' , 'pp/' ] => [ 'rr/' , 'pp/', 'qq/' ] (~/linux)"
	],
	[
		'whatever the form of the others',
		'~/linux/rr/c.lua',
		'L = { \'pp/\', "rr" }',
		'tree-list: { \'pp/\', "rr" } => { \'pp/\', "rr", "qq" } (~/linux)'
	],
	[
		'of three or more',
		'~/linux/rr/c.lua',
		"L = { 'pp/', 'rr/', \"tt\" }",
		"tree-list: { 'pp/', 'rr/', \"tt\" } => { 'pp/', 'rr/', \"tt\", \"qq\" } (~/linux)"
	],
	['a file that rises to the driver enters no folder', '~/linux/rr/c.lua', 'L = { "up", "rr" }'],
	['a folder of another driver is no sibling', '~/linux/rr/c.lua', 'L = { "pp", "mo" }'],
	['once', '~/linux/rr/c.lua', 'L = { "pp", "rr", "qq" }'],
	['not with one sibling, which may be a word', '~/linux/rr/c.lua', 'L = { "pp", "none" }'],
	['not when none is left', '~/linux/rr/c.lua', 'L = { "rr", "tt" }'],
	[
		'a shared file’s list is read for every driver',
		'~/_shared/rr/a.lua',
		'L = { "pp", "rr" }',
		'tree-list: { "pp", "rr" } => { "pp", "rr", "qq", "mm" } (~/linux)'
	],
	[
		'so is a tool’s',
		JS,
		"L = ['pp', 'rr']",
		"tree-list: ['pp', 'rr'] => ['pp', 'rr', 'qq', 'mm'] (~/linux)"
	],
	['the plan’s own lists are its vocabulary', '{tools}/audit/structure/x.cjs', "L = ['pp', 'rr']"],
	['another file type lists nothing', '{docs}/x.md', "L = ['pp', 'rr']"],
	[
		'folders of a suite',
		'~/linux/rr/c.lua',
		'L = { "pp", "ww" }',
		'tree-list: { "pp", "ww" } => { "pp", "ww", "vv" } (~/linux)'
	],
	['a folder without a sibling is in no list', '~/linux/rr/c.lua', '(two|one)'],
	[
		'an alternation gains it too',
		'~/linux/rr/c.lua',
		'x = "(pp|rr)/"',
		'tree-list: (pp|rr) => (pp|rr|qq) (~/linux)'
	],
	[
		'without a group of its own',
		JS,
		'/(?:tt|pp)/',
		'tree-list: (?:tt|pp) => (?:tt|pp|qq|mm) (~/linux)'
	],
	['endings are no folders', JS, '/x\\.(pp|rr)/'],
	[
		'one base per line',
		'~/linux/rr/c.lua',
		'L = {\n\tROOT .. "pp",\n\tROOT .. "rr",\n}',
		'tree-list: \tROOT .. "pp",\n\tROOT .. "rr", => \tROOT .. "pp",\n\tROOT .. "rr",\n\tROOT .. "qq", (~/linux)'
	],
	[
		'with a call and a slash',
		'~/linux/rr/c.lua',
		"L = {\n\tr() .. 'pp/',\n\tr() .. 'rr/',\n\tx,\n}",
		"tree-list: \tr() .. 'pp/',\n\tr() .. 'rr/', => \tr() .. 'pp/',\n\tr() .. 'rr/',\n\tr() .. 'qq/', (~/linux)"
	],
	[
		'one line per folder it enters',
		'~/_shared/rr/a.lua',
		'L = {\n\tROOT .. "pp",\n\tROOT .. "rr",\n}',
		'tree-list: \tROOT .. "pp",\n\tROOT .. "rr", => \tROOT .. "pp",\n\tROOT .. "rr",\n\tROOT .. "qq",\n\tROOT .. "mm", (~/linux)'
	],
	[
		'lines of another base are another list',
		'~/linux/rr/c.lua',
		'L = {\n\tROOT .. "pp",\n\tOTHER .. "rr",\n}'
	],
	[
		'so are lines of another indent',
		'~/linux/rr/c.lua',
		'L = {\n\tROOT .. "pp",\n\t\tROOT .. "rr",\n}'
	],
	['one line is no list', '~/linux/rr/c.lua', 'L = {\n\tROOT .. "pp",\n}'],
	['a list whose folders stay', '~/linux/rr/c.lua', 'L = {\n\tROOT .. "tt",\n\tROOT .. "rr",\n}'],
	[
		'a list that ends the file',
		'~/linux/rr/c.lua',
		'\tROOT .. "rr",\n\tROOT .. "pp",',
		'tree-list: \tROOT .. "rr",\n\tROOT .. "pp", => \tROOT .. "rr",\n\tROOT .. "pp",\n\tROOT .. "qq", (~/linux)'
	]
]);
