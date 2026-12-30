// tools/test/mutation/tools/structure/plan-sweeps.test.js

/**
 * ==============================================================================
 * MODULE: Sweeps, Scans And The Edits Decided By Hand
 * DESCRIPTION:
 * Some code covers many modules at once: a pattern over the loaded names, a prefix
 * completed while it runs, a list of sibling folders. It follows only when what it
 * covers stays the same; otherwise the step is refused, or the edit somebody
 * decided for that place is applied.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { openPlan, planWorld, table } = worlds;
const LUA = '~/linux/still/s.lua';
const JS = '{tools}/zz/x.cjs';

const MODULES = {
	'linux/still/s.lua': 'linux/still/s.lua',
	// All under one new name.
	'linux/oo/a.lua': 'linux/nn/oo/a.lua',
	'linux/oo/b.lua': 'linux/nn/oo/b.lua',
	'linux/oo/init.lua': 'linux/nn/oo/init.lua',
	// Renamed on the way, still alone under one name.
	'linux/tip/tip_x.lua': 'linux/uu/hint/x.lua',
	'linux/tip/tip_y.lua': 'linux/uu/hint/y.lua',
	// Under a name something else has.
	'linux/cc/a.lua': 'linux/dd/a.lua',
	'linux/dd/z.lua': 'linux/dd/z.lua',
	// Apart.
	'linux/ss/a.lua': 'linux/s1/a.lua',
	'linux/ss/b.lua': 'linux/s2/b.lua',
	'linux/ss/c.lua': 'linux/s3/c.lua',
	'linux/ss/d.lua': 'linux/s4/d.lua',
	'linux/s1/k.lua': 'linux/s1/k.lua',
	// Inside itself.
	'linux/in/a.lua': 'linux/in/deep/a.lua',
	'linux/in/b.lua': 'linux/in/b.lua',
	// One of them retired.
	'linux/rr/a.lua': 'linux/r1/a.lua',
	'linux/rr/b.lua': null,
	// The same prefix in two trees.
	'linux/both/a.lua': 'linux/x1/a.lua',
	'_shared/lua/both/b.lua': '_shared/x2/b.lua',
	'linux/pair/a.lua': 'linux/new/pair/a.lua',
	'_shared/lua/pair/b.lua': '_shared/new/pair/b.lua',
	'linux/tr/a.lua': 'linux/s1/tr_a.lua',
	'linux/tr/b.lua': 'linux/s2/tr_b.lua',
	'linux/tr/c.lua': 'linux/s3/tr_c.lua',
	// One word after the move, and two.
	'linux/thin_a.lua': 'linux/uv/a.lua',
	'linux/thin_b.lua': 'linux/uv/b.lua',
	'linux/wide_a.lua': 'linux/uw/vv/a.lua',
	'linux/wide_b.lua': 'linux/uw/vv/b.lua',
	'linux/same_a.lua': 'linux/ux/yy/init.lua',
	'linux/same_b.lua': 'linux/ux/yy/b.lua',
	// The folder itself is one of the new names.
	'linux/lone/lone_x.lua': 'linux/uq/qq/x.lua',
	'linux/top/a.lua': 'linux/uz/zz/init.lua',
	'linux/top/b.lua': 'linux/uz/zz/b.lua',
	'_shared/lua/off/o.lua': null,
	'_shared/lua/stay/s.lua': '_shared/lua_free/s.lua',
	'linux/name.lua': 'linux/ab/name.lua',
	'linux/name_two.lua': 'linux/ab/name_two.lua'
};
const sweep = (pattern) => `for n in pairs(package.loaded) do if n:match(${pattern}) then`;

table(test, () => planWorld(MODULES), [
	[
		'a sweep whose modules leave together follows them',
		LUA,
		sweep('"^oo%."'),
		'lua-prefix-pattern: "^oo%." => "^nn%.oo%." (~/linux/oo/a.lua)'
	],
	[
		'in single quotes, without the last dot',
		LUA,
		sweep("'^oo'"),
		"lua-prefix-pattern: '^oo' => '^nn%.oo' (~/linux/oo/a.lua)"
	],
	[
		'one whose modules are renamed on the way',
		LUA,
		sweep('"^tip%."'),
		'lua-prefix-pattern: "^tip%." => "^uu%.hint%." (~/linux/tip/tip_x.lua)'
	],
	[
		'one that would cover more after the move is refused',
		LUA,
		sweep('"^cc%."'),
		'lua-prefix-split: "^cc%." => (prefix sweep scatters: cc.a -> dd.a) (~/linux/cc/a.lua)'
	],
	[
		'one whose modules part is refused, naming three',
		LUA,
		sweep('"^ss%."'),
		'lua-prefix-split: "^ss%." => (prefix sweep scatters: ss.a -> s1.a, ss.b -> s2.b, ss.c -> s3.c, …) (~/linux/ss/a.lua)'
	],
	[
		'or all three',
		LUA,
		sweep('"^tr%."'),
		'lua-prefix-split: "^tr%." => (prefix sweep scatters: tr.a -> s1.tr_a, tr.b -> s2.tr_b, tr.c -> s3.tr_c) (~/linux/tr/a.lua)'
	],
	[
		'one of a single module, renamed on the way',
		LUA,
		sweep('"^lone%."'),
		'lua-prefix-pattern: "^lone%." => "^uq%.qq%." (~/linux/lone/lone_x.lua)'
	],
	[
		'one whose modules keep one word in common is refused',
		LUA,
		sweep('"^thin"'),
		'lua-prefix-split: "^thin" => (prefix sweep scatters: thin_a -> uv.a, thin_b -> uv.b) (~/linux/thin_a.lua)'
	],
	[
		'two words are enough',
		LUA,
		sweep('"^wide"'),
		'lua-prefix-pattern: "^wide" => "^uw%.vv" (~/linux/wide_a.lua)'
	],
	[
		'the folder of the others counts',
		LUA,
		sweep('"^same"'),
		'lua-prefix-pattern: "^same" => "^ux%.yy" (~/linux/same_a.lua)'
	],
	[
		'but not after a dot',
		LUA,
		sweep('"^top%."'),
		'lua-prefix-pattern: "^top%." => "^uz%." (~/linux/top/a.lua)'
	],
	[
		'one whose modules stay below it needs nothing',
		LUA,
		sweep('"^in%."'),
		'lua-prefix-pattern: "^in%." => "^in%." ()'
	],
	['one whose modules do not move needs nothing', LUA, sweep('"^still%."')],
	['one that covers nothing needs nothing', LUA, sweep('"^none%."')],
	[
		'one that loses a retired module is refused',
		LUA,
		sweep('"^rr%."'),
		'lua-prefix-split: "^rr%." => (prefix sweep scatters: rr.a -> r1.a, rr.b -> (gone)) (~/linux/rr/a.lua)'
	],
	[
		'one that covers two trees that part is refused',
		LUA,
		sweep('"^both%."'),
		'lua-prefix-split: "^both%." => (prefix sweep follows two trees apart) ()'
	],
	[
		'one that covers two trees that agree follows',
		LUA,
		sweep('"^pair%."'),
		'lua-prefix-pattern: "^pair%." => "^new%.pair%." (~/linux/pair/a.lua)'
	],
	[
		'one on the start of a name',
		LUA,
		sweep('"^name"'),
		'lua-prefix-pattern: "^name" => "^ab%.name" (~/linux/name.lua)'
	],
	[
		'a pattern in a file that sweeps nothing is a name',
		LUA,
		'x = n:match("^oo%.a$")',
		'lua-module-escaped: oo%.a => nn%.oo%.a (~/linux/oo/a.lua)'
	],
	['or nothing', LUA, 'x = n:match("^oo%.")'],
	['a text names no module', '~/linux/x.txt', 'x = "oo.a"'],
	['a tool sweeps nothing', '{tools}/linux/x.cjs', sweep('"^oo%."')],
	['another language sweeps nothing', JS, sweep('"^oo%."')],
	[
		'a prefix completed while it runs is refused when nobody listed it',
		LUA,
		'require("oo." .. name)',
		'lua-prefix-split: oo. => (unlisted runtime prefix) ()'
	],
	[
		'by every way to load it',
		LUA,
		"x = package.loaded['oo.' .. n]\nh.load_module('tip.' .. n)\nh.fresh_module(\"cc.\" .. n)",
		'lua-prefix-split: oo. => (unlisted runtime prefix) ()',
		'lua-prefix-split: tip. => (unlisted runtime prefix) ()',
		'lua-prefix-split: cc. => (unlisted runtime prefix) ()'
	],
	['a prefix of no moving module needs nothing', LUA, 'require("still." .. name)'],
	['a prefix handed to something else is a text', LUA, 'f("oo." .. name)']
]);

const PREFIXES = {
	RUNTIME_PREFIXES: [
		{ file: 'linux/still/s.lua', old: 'oo.', names: ['a', 'b', 'unknown'] },
		{ file: 'linux/still/s.lua', old: 'ss.', names: ['a', 'b'] },
		{ file: 'linux/still/s.lua', old: 'cc.', names: ['unknown'] },
		{ file: 'linux/still/s.lua', old: 'both.', names: ['b'] },
		{ file: 'linux/other.lua', old: 'in.', names: ['a'] }
	]
};
table(test, () => planWorld(MODULES, { tables: PREFIXES }), [
	[
		'a listed prefix follows the names it builds',
		LUA,
		'require("oo." .. name)',
		'lua-prefix: oo. => nn.oo. (~/linux/oo/a.lua)'
	],
	[
		'and is refused when they part',
		LUA,
		'require("ss." .. name)',
		'lua-prefix-split: ss. => (names scatter: s1.a, s2.b) (~/linux/ss/a.lua)'
	],
	[
		'one that builds only stand-ins stays',
		LUA,
		'require("cc." .. name)',
		'lua-prefix: cc. => cc. ()'
	],
	[
		'one that builds a shared name',
		LUA,
		'require("both." .. name)',
		'lua-prefix: both. => x2. (~/_shared/lua/both/b.lua)'
	],
	[
		'one listed for another file is not listed',
		LUA,
		'require("in." .. name)',
		'lua-prefix-split: in. => (unlisted runtime prefix) ()'
	]
]);

const RUNTIME = (expect, more = {}) => ({
	RUNTIME_EDITS: [{ file: 'linux/still/s.lua', from: 'OLD', to: 'NEW', expect, ...more }]
});
const edited = (expect, more) => () => planWorld(MODULES, { tables: RUNTIME(expect, more) });
table(test, edited([['linux', 'oo.a', 'nn.oo.a']]), [
	[
		'an edit whose module arrives where it says is applied',
		LUA,
		'x = OLD',
		'lua-rewrite: OLD => NEW (~/linux/oo/a.lua)'
	],
	['only where its text stands', LUA, 'x = 1'],
	['only in its file', '~/linux/other.lua', 'x = OLD']
]);
table(
	test,
	edited([
		['linux', 'oo.a', 'nn.oo.a'],
		['linux', 'oo.b', 'elsewhere.b'],
		['linux', 'none.x', 'n.x']
	]),
	[
		[
			'one whose modules arrive elsewhere is refused by name',
			LUA,
			'x = OLD',
			'lua-prefix-split: OLD => (edit expects oo.b, none.x) (~/linux/oo/a.lua)'
		]
	]
);
table(
	test,
	edited([
		['linux', 'still.s', 'later.s'],
		['linux', 'oo.a', 'nn.oo.a']
	]),
	[['one that waits for a later step is left', LUA, 'x = OLD']]
);
table(
	test,
	edited([
		['linux', 'still.s', 'later.s'],
		['linux', 'oo.a', 'wrong.a']
	]),
	[
		[
			'but refused at once when another of its modules is lost',
			LUA,
			'x = OLD',
			'lua-prefix-split: OLD => (edit expects oo.a) ()'
		]
	]
);
table(test, edited([['linux', 'past.s', 'still.s']]), [
	['one whose modules moved before is applied', LUA, 'x = OLD', 'lua-rewrite: OLD => NEW ()']
]);
table(test, edited([['linux', 'oo.a', 'nn.oo.a']], { prefix: 'oo.' }), [
	[
		'a prefix an edit rewrites is left to it',
		LUA,
		'x = OLD\nrequire("oo." .. name)',
		'lua-rewrite: OLD => NEW (~/linux/oo/a.lua)'
	]
]);

const own = (entry) => () => {
	const edit = { file: worlds.at('linux/still/s.lua'), from: 'OLD', to: 'NEW', ...entry };
	return planWorld(MODULES, { tables: { FOLDER_EDITS: [edit] } });
};
table(test, own({ empties: 'linux/oo' }), [
	[
		'a scan edited by hand when its folder empties',
		LUA,
		'x = OLD',
		'folder-edit: OLD => NEW (~/linux/oo)'
	],
	[
		'is refused when its text is gone',
		LUA,
		'x = 1',
		'folder-edit-stale: OLD => (~/linux/still/s.lua no longer holds the listed text) (~/linux/oo)'
	],
	['another file is not concerned', '~/linux/other.lua', 'x = OLD']
]);
table(test, own({ empties: 'linux/in' }), [
	['a folder that keeps a file is not empty', LUA, 'x = OLD']
]);
table(test, own({ empties: 'linux/none' }), [['nor is one that never held any', LUA, 'x = OLD']]);
table(test, own({ empties: 'linux/still' }), [['nor is one nothing leaves', LUA, 'x = OLD']]);
table(test, own({ moves: 'linux/oo/a.lua' }), [
	['an edit due when one file moves', LUA, 'x = OLD', 'folder-edit: OLD => NEW (~/linux/oo/a.lua)']
]);
table(test, own({ moves: 'linux/still/s.lua' }), [['not when it stays', LUA, 'x = OLD']]);
table(test, own({ moves: 'linux/rr/b.lua' }), [['nor when it retires', LUA, 'x = OLD']]);
table(test, own({ moves: 'linux/none.lua' }), [['nor when nobody has it', LUA, 'x = OLD']]);
table(test, own({ moves: 'linux/still/s.lua', from: 'n:match("^ss%.") or require("ss." .. n)' }), [
	[
		'a sweep or a prefix a listed edit covers is left to it',
		LUA,
		'package.loaded = n:match("^ss%.") or require("ss." .. n)'
	]
]);

table(
	test,
	() =>
		planWorld(MODULES, { tables: { SYNTHETIC_PATHS: [{ file: worlds.at('linux/still/s.lua') }] } }),
	[
		[
			'a file of made-up paths keeps them, and its module names follow',
			LUA,
			'a = "linux/oo/a.lua"\nrequire("oo.a")\nx = SHARED .. "/lua"',
			'shared-root: _shared/lua => _shared (~/_shared/lua)',
			'lua-module: oo.a => nn.oo.a (~/linux/oo/a.lua)'
		],
		[
			'another file keeps none',
			'~/linux/other.lua',
			'a = "linux/oo/a.lua"',
			'path: linux/oo/a.lua => ~/linux/nn/oo/a.lua (tree; ~/linux/oo/a.lua)'
		]
	]
);

table(test, own({ from: 'f("ss.")', moves: 'linux/none.lua' }), [
	[
		'an edit of another place covers no sweep and no prefix',
		LUA,
		`${sweep('"^ss%."')} require("ss." .. n)`,
		'lua-prefix-split: "^ss%." => (prefix sweep scatters: ss.a -> s1.a, ss.b -> s2.b, ss.c -> s3.c, …) (~/linux/ss/a.lua)',
		'lua-prefix-split: ss. => (unlisted runtime prefix) ()'
	]
]);
table(test, own({ file: 'other', from: 'require("ss." ..', moves: 'linux/none.lua' }), [
	[
		'nor does the edit of another file',
		LUA,
		'require("ss." .. n)',
		'lua-prefix-split: ss. => (unlisted runtime prefix) ()'
	]
]);
table(test, edited([['linux', 'oo.a', 'nn.oo.a']], { prefix: 'zz.' }), [
	[
		'another prefix than the edit’s is refused',
		LUA,
		'require("oo." .. name)',
		'lua-prefix-split: oo. => (unlisted runtime prefix) ()'
	]
]);
table(test, edited([['linux', 'oo.a', 'nn.oo.a']], { file: 'other', prefix: 'oo.' }), [
	[
		'so is that prefix in another file',
		LUA,
		'require("oo." .. name)',
		'lua-prefix-split: oo. => (unlisted runtime prefix) ()'
	]
]);

const LOOP = 'for m in "${MODS[@]}"; do lua -e "pcall(require, \'${m}\')"; done';
table(test, () => planWorld(MODULES), [
	[
		'a shell list of the modules a line of Lua loads',
		'{tools}/zz/x.sh',
		`MODS=( "both.b" "off.o" "none.x" "pair.b" )\n${LOOP}`,
		'lua-module-list: MODS=( "both.b" "off.o" "none.x" "pair.b" ) => MODS=( "x2.b" "off.o" "none.x" "new.pair.b" ) (~/_shared)'
	],
	['one that holds no moving module', '{tools}/zz/x.sh', `MODS=("off.o" "none.x")\n${LOOP}`],
	['one no loop reads', '{tools}/zz/x.sh', `OTHERS=("both.b")\n${LOOP}`],
	[
		'one a loop does not load',
		'{tools}/zz/x.sh',
		'MODS=("both.b")\nfor m in "${MODS[@]}"; do echo "$m"; done'
	],
	[
		'one another variable loads',
		'{tools}/zz/x.sh',
		'MODS=("both.b")\nfor m in "${MODS[@]}"; do lua -e "require(\'${n}\')"; done'
	],
	['another language has no such list', '{docs}/x.txt', `MODS=("both.b")\n${LOOP}`]
]);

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

test('the switch of the shared root is the step that leaves nothing in it', () => {
	const { switchesSharedRoot } = openPlan({});
	const switches = (moves) => switchesSharedRoot(new Map(Object.entries(moves)));
	const LEAVES = { '_shared/lua/a.lua': '_shared/x/a.lua' };
	assert.equal(switches(LEAVES), true);
	assert.equal(switches({ '_shared/lua/a.lua': null }), true, 'retired too');
	assert.equal(
		switches({ ...LEAVES, '_shared/lua/b.lua': '_shared/lua/b.lua' }),
		false,
		'one stays'
	);
	assert.equal(switches({ ...LEAVES, 'linux/b.lua': '_shared/lua/b.lua' }), false, 'one arrives');
	assert.equal(switches({ '_shared/luajit/a.lua': '_shared/x/a.lua' }), false, 'another folder');
	assert.equal(switches({}), false, 'it is empty already');
});
