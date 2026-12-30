// tools/test/mutation/tools/structure/plan-own-place.test.js

/**
 * ==============================================================================
 * MODULE: A File That Finds Itself, And The Tables Decided By Hand
 * DESCRIPTION:
 * A Lua file finds its root by matching the end of its own path or by climbing
 * from it. When the file moves, both are spelled again from the new place. The
 * requirements file names each driver's folders in that driver's own section.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { long, openPlan, planWorld, table } = worlds;

const NEXT = 'local src = debug.getinfo(1, "S").source\n';

/** The ends a file of `old` matches, once it is at `target`. */
const tails = (text, old = 'linux/mm/llm/x-y.lua', target = 'linux/ai/x-y.lua') =>
	openPlan({})
		.ownTails(text, old, target)
		.map((row) => `${row.old} => ${row.new}`);

test('a file that matches the end of its own path matches the new one', () => {
	for (const [text, ...expected] of [
		['s:match("^(.*)/mm/llm/x%-y%.lua$")', '/mm/llm/x%-y%.lua$ => /ai/x%-y%.lua$'],
		['s:match("^(.*)/mm/llm/[^/]+$")', '/mm/llm/[^/]+$ => /ai/[^/]+$'],
		['s:match("^(.*)/llm/x%-y%.lua$")'],
		['s:match("^(.*)/x%-y%.lua$")'],
		['s:match("^(.*)/other/x%-y%.lua$")'],
		['s:match("^(.*)/oo/llm/x%-y%.lua$")'],
		['s:match("^(.*)/mm/llm/z%.lua$")'],
		['s:match("^(.*)/mm/llm/x%-y%.lua")']
	])
		assert.deepEqual(tails(text), expected, text);
});

test('the end keeps the folders above it, and only while the file stays below them', () => {
	const inside = (text) => tails(text, 'linux/mm/llm/x.lua', 'linux/mm/new/deep/x.lua');
	assert.deepEqual(inside('"/llm/x%.lua$" "/mm/llm/[^/]+$" "/llm/[^/]+$"'), [
		'/llm/x%.lua$ => /new/deep/x%.lua$',
		'/mm/llm/[^/]+$ => /mm/new/deep/[^/]+$',
		'/llm/[^/]+$ => /new/deep/[^/]+$'
	]);
	assert.deepEqual(inside('"/x%.lua$" "/[^/]+$"'), []);
	assert.deepEqual(tails('"/mm/[^/]+$"', 'linux/mm/x.lua', 'linux/mm/z.lua'), [], 'a new name');
	assert.deepEqual(tails('"/mm/x%.lua$"', 'linux/mm/x.lua', 'linux/aa/z.lua'), [
		'/mm/x%.lua$ => /aa/z%.lua$'
	]);
	assert.deepEqual(tails('"/mm/x%.lua$"', 'linux/mm/x.lua', '_shared/aa/x.lua'), [
		'/mm/x%.lua$ => /aa/x%.lua$'
	]);
	assert.deepEqual(tails('"/mm/[^/]+$"', 'linux/mm/x.lua', 'linux/x.lua'), [
		'/mm/[^/]+$ => /[^/]+$'
	]);
	assert.deepEqual(tails('"/a%.b/x%.lua$"', 'linux/a.b/x.lua', 'linux/c.d/x.lua'), [
		'/a%.b/x%.lua$ => /c%.d/x%.lua$'
	]);
});

test('the same end joined with a separator is spelled in the same way', () => {
	const joined = (...names) => `"^(.*)"${names.map((name) => ` .. sep .. "${name}"`).join('')}`;
	const old = 'linux/mm/llm/x.lua';
	for (const [text, target, ...expected] of [
		[
			joined('mm', 'llm', 'x%.lua$'),
			'linux/ai/deep/x.lua',
			`${joined('mm', 'llm', 'x%.lua$')} => ${joined('ai', 'deep', 'x%.lua$')}`
		],
		[
			joined('mm', 'llm', 'x%.lua'),
			'linux/a-i/x.lua',
			`${joined('mm', 'llm', 'x%.lua')} => ${joined('a%-i', 'x%.lua')}`
		],
		[
			joined('llm', 'x%.lua$'),
			'linux/mm/new/x.lua',
			`${joined('llm', 'x%.lua$')} => ${joined('new', 'x%.lua$')}`
		],
		[joined('llm', 'x%.lua$'), 'linux/ai/x.lua'],
		[joined('mm', 'llm', 'x%.lua$'), old],
		[joined('mm', 'llm', 'z%.lua$'), 'linux/ai/x.lua'],
		[joined('mm', 'llm', 'x$'), 'linux/ai/x.lua'],
		[
			"'^(.*)' .. SEP .. 'mm' .. SEP .. 'llm' .. SEP .. 'x%.lua$'",
			'linux/ai/x.lua',
			"'^(.*)' .. SEP .. 'mm' .. SEP .. 'llm' .. SEP .. 'x%.lua$' => '^(.*)' .. SEP .. 'ai' .. SEP .. 'x%.lua$'"
		]
	])
		assert.deepEqual(tails(text, old, target), expected, `${text} -> ${target}`);
});

/** The climbs of a file that goes from `linux/mm/llm/` to `target`. */
const climbs = (text, target = 'linux/ai/engine/deep/x.lua') =>
	openPlan({})
		.ownClimbs(text, 'linux/mm/llm/x.lua', target)
		.map((row) => `${row.old} => ${row.new}`);
const up = (count, name = 'src', wrap = false) =>
	Array.from({ length: count }).reduce(
		(code, _, i) => `NativePath.dirname(${wrap && i > 0 ? `assert(${code})` : code})`,
		name
	);

test('a climb from the file’s own place counts the folders of the new one', () => {
	for (const [text, ...expected] of [
		[`${NEXT}return ${up(3)}`, `${up(3)} => ${up(4)}`],
		[`${NEXT}return ${up(3, 'src', true)}`, `${up(3, 'src', true)} => ${up(4, 'src', true)}`],
		[`${NEXT}return ${up(2)}`],
		[`${NEXT}return ${up(4)}`],
		[`${NEXT}return ${up(9)}`],
		[`${NEXT}return ${up(3, 'other')}`],
		[`local src = "x"\nreturn ${up(3)}`],
		[`${NEXT}return NativePath.dirname(NativePath.dirname(NativePath.dirname(src or x)))`],
		[`${NEXT}${NEXT}return ${up(3)}`, `${up(3)} => ${up(4)}`]
	])
		assert.deepEqual(climbs(text), expected, text);
	const deeper = 'linux/mm/llm/a/b/x.lua';
	assert.deepEqual(climbs(`${NEXT}return ${up(2, 'src', true)}`, deeper), [
		`${up(2, 'src', true)} => ${up(4, 'src', true)}`
	]);
	assert.deepEqual(climbs(`${NEXT}return ${up(5)}`, deeper), [], 'above the trees');
	assert.deepEqual(climbs(`${NEXT}return ${up(3)}`, 'linux/x.lua'), [`${up(3)} => ${up(1)}`]);
	assert.deepEqual(climbs(`${NEXT}return ${up(3)}`, 'linux/a/b/x.lua'), [], 'the same depth');
	assert.deepEqual(climbs(`${NEXT}return ${up(3)}`, 'macos/x.lua'), [], 'another tree');
});

test('a climb of one line per folder gains or loses lines', () => {
	const first = 'local dir = NativePath.dirname(src)';
	const next = 'dir = NativePath.dirname(dir) or dir';
	const last = 'dir = dir and NativePath.dirname(dir)';
	const code = (...lines) => `${NEXT}${lines.join('\n')}\nreturn dir`;
	const rows = (lines, target) => climbs(code(...lines), target).map((row) => row.split(' => '));
	assert.deepEqual(rows([first, next, last]), [
		[[first, next, last].join('\n'), [first, next, last, last].join('\n')]
	]);
	assert.deepEqual(rows([first, last, `\t${next} -- up`]), [
		[
			[first, last, `\t${next} -- up`].join('\n'),
			[first, last, `\t${next} -- up`, `\t${next}`].join('\n')
		]
	]);
	assert.deepEqual(rows([first, next, next], 'linux/x.lua'), [
		[[first, next, next].join('\n'), first]
	]);
	assert.deepEqual(rows([`\t${first} or src -- here`], 'linux/mm/llm/a/b/x.lua'), [
		[
			`\t${first} or src -- here`,
			[`\t${first} or src -- here`, `\t${last}`, `\t${last}`].join('\n')
		]
	]);
	assert.deepEqual(rows([first, next], 'linux/mm/new/deep/x.lua'), [
		[[first, next].join('\n'), [first, next, next].join('\n')]
	]);
	assert.deepEqual(climbs(`${first}\n${next}\n${next}\n${NEXT}`).length, 1, 'from the first line');
	assert.deepEqual(rows([first, next, 'other()', next]), [], 'two folders up is left');
	assert.deepEqual(rows([first, next, next], 'linux/a/b/x.lua'), [], 'the same depth');
	assert.deepEqual(rows([first, next, next], 'macos/a/x.lua'), [], 'another tree');
	assert.deepEqual(rows([first, next, next, next, next]), [], 'over everything');
	assert.deepEqual(rows(['local dir = NativePath.dirname(other)', next, next]), [], 'another path');
	assert.deepEqual(
		climbs(`${NEXT}${first}\n${next}\n${last}`),
		[`${[first, next, last].join('\n')} => ${[first, next, last, last].join('\n')}`],
		'at the end of the file'
	);
	assert.deepEqual(rows([first], 'linux/mm/llm/x.lua'), [], 'a file that stays');
	assert.deepEqual(rows([first], 'linux/mm/x.lua'), [], 'a folder it leaves');
});

const MOVES = {
	'linux/mm/llm/x.lua': 'linux/ai/engine/deep/x.lua',
	'linux/mm/llm/y.lua': 'linux/ai/engine/deep/y.lua',
	'linux/still/s.lua': 'linux/still/s.lua',
	'linux/mm/llm/z.txt': 'linux/ai/engine/deep/z.txt',
	'linux/up/w.lua': 'linux/up/w.lua',
	'linux/up/v.lua': 'linux/up/one/v.lua',
	'linux/gg/a.lua': null
};
table(test, () => planWorld(MOVES), [
	[
		'a Lua file that moves spells its own end and its climbs again',
		'~/linux/mm/llm/x.lua',
		`${NEXT}s:match("^(.*)/mm/llm/x%.lua$")\nreturn ${up(3)}`,
		'lua-tail: /mm/llm/x%.lua$ => /ai/engine/deep/x%.lua$ (~/linux/mm/llm/x.lua)',
		'lua-climb: NativePath.dirname(NativePath.dirname(NativePath.dirname(src))) => NativePath.dirname(NativePath.dirname(NativePath.dirname(NativePath.dirname(src)))) (~/linux/mm/llm/x.lua)'
	],
	[
		'one that stays spells neither',
		'~/linux/still/s.lua',
		`${NEXT}s:match("^(.*)/still/s%.lua$")\nreturn ${up(3)}`
	],
	[
		'another language has neither',
		'~/linux/mm/llm/x.txt',
		`${NEXT}s:match("^(.*)/mm/llm/x%.lua$")`
	],
	[
		'not even when it moves',
		'~/linux/mm/llm/z.txt',
		's:match("^(.*)/mm/llm/[^/]+$")',
		'dir: /mm/llm => ~/linux/ai/engine/deep (root; ~/linux/mm/llm)'
	],
	[
		'a path from its own folder to a file that stays',
		'~/linux/up/v.lua',
		'x = "../still/s.lua"',
		'path: ../still/s.lua => ~/linux/still/s.lua (file; ~/linux/still/s.lua)'
	],
	[
		'to a folder that stays',
		'~/linux/up/v.lua',
		'x = "../still"',
		'dir: ../still => ~/linux/still (file; ~/linux/still)'
	],
	[
		'with the separators of Windows',
		'~/linux/up/v.lua',
		'x = "..\\still\\s.lua"',
		'path: ..\\still\\s.lua => ~/linux/still/s.lua (file; ~/linux/still/s.lua)'
	],
	['to a file nobody has', '~/linux/up/v.lua', 'x = "../none/s.lua"'],
	[
		'to a file that moves',
		'~/linux/up/v.lua',
		'x = "../mm/llm/x.lua"',
		'path: ../mm/llm/x.lua => ~/linux/ai/engine/deep/x.lua (file; ~/linux/mm/llm/x.lua)'
	],
	['a bare name is not read from its own folder', '~/linux/up/v.lua', 'x = "w.lua"'],
	['not from a file that stays', '~/linux/still/s.lua', 'x = "../still/s.lua"'],
	['not from a file that retires', '~/linux/gg/a.lua', 'x = "../still/s.lua"'],
	['not a path that climbs from no folder', '~/linux/up/v.lua', 'x = "still/s.lua"']
]);

const REQUIREMENTS = '~/_shared/mm/features/requirements.toml';
const OWNERS = {
	'linux/aa/one.lua': 'linux/bb/one.lua',
	'linux/aa/two.lua': 'linux/bb/two.lua',
	'linux/ss/a.lua': 'linux/s1/a.lua',
	'linux/ss/b.lua': 'linux/s2/b.lua',
	'linux/pre/fix_a.lua': 'linux/new/fix_a.lua',
	'linux/pre/fix_b.lua': 'linux/new/fix_b.lua',
	'linux/pre/apart_a.lua': 'linux/new/apart_a.lua',
	'linux/pre/apart_b.lua': 'linux/old/apart_b.lua',
	'linux/pre/half_a.lua': 'linux/new/half_a.lua',
	'linux/pre/half_b.lua': 'linux/pre/half_b.lua',
	'linux/pre/name_a.lua': 'linux/new/a.lua',
	'linux/pre/kept_a.lua': 'linux/pre/kept_a.lua',
	'linux/pre/still_a.lua': 'linux/pre/still_a.lua',
	'linux/both/x.lua': 'linux/b1/x.lua',
	'macos/both/x.lua': 'macos/b2/x.lua',
	'macos/both/y.lua': 'macos/b2/y.lua',
	'macos/aa/one.lua': 'macos/cc/one.lua',
	'linux/pre/kept_a.lua.txt': 'linux/new/kept_a.lua.txt',
	'linux/fold/a.lua': 'linux/fold/a.lua',
	'linux/folder.lua': 'linux/new/folder.lua',
	'linux/away/a.lua': '_shared/zz/a.lua',
	'linux/leave/fix_a.lua': '_shared/zz/fix_a.lua',
	'linux/alike/x.lua': 'linux/al/x.lua',
	'macos/alike/x.lua': 'macos/al/x.lua',
	'_shared/aa/deep/z.json': '_shared/zz/deep/z.json',
	'_shared/aa/x.json': '_shared/zz/x.json',
	'_shared/lua/text/x.lua': '_shared/core/text/x.lua',
	'_shared/lua/kept/y.lua': '_shared/kept/y.lua',
	'linux/gone/g.lua': null
};
const sections = () =>
	planWorld(OWNERS, { tables: { DRIVER_SECTION_FILES: [{ file: long(REQUIREMENTS) }] } });
const toml = (driver, ...lines) => `[detection.${driver}.owners]\n${lines.join('\n')}`;

table(test, sections, [
	[
		'a folder of a driver’s section is that driver’s',
		REQUIREMENTS,
		toml('linux', '"aa/" = 1'),
		'lua-module-quoted: "aa/" = 1 => "bb/" = 1 (~/linux/aa)'
	],
	[
		'each section by its own driver',
		REQUIREMENTS,
		`${toml('linux', '"aa/" = 1')}\n${toml('macos', '"aa/" = 2')}`,
		'lua-module-quoted: "aa/" = 1 => "bb/" = 1 (~/linux/aa)',
		'lua-module-quoted: "aa/" = 2 => "cc/" = 2 (~/macos/aa)'
	],
	[
		'a file',
		REQUIREMENTS,
		toml('linux', '\t"aa/one.lua" = 1 # why'),
		'lua-module-quoted: \t"aa/one.lua" = 1 # why => \t"bb/one.lua" = 1 # why (~/linux/aa/one.lua)'
	],
	[
		'the start of a name, whose files move together',
		REQUIREMENTS,
		toml('linux', '"pre/fix_" = 1'),
		'lua-module-quoted: "pre/fix_" = 1 => "new/fix_" = 1 (~/linux/pre/fix_)'
	],
	[
		'not when they part',
		REQUIREMENTS,
		toml('linux', '"pre/apart_" = 1'),
		'dir-split: pre/apart_ => (split) (~/linux/pre/apart_)'
	],
	[
		'nor when one stays',
		REQUIREMENTS,
		toml('linux', '"pre/half_" = 1'),
		'dir-split: pre/half_ => (split) (~/linux/pre/half_)'
	],
	[
		'nor when they lose that start',
		REQUIREMENTS,
		toml('linux', '"pre/name_" = 1'),
		'dir-split: pre/name_ => (split) (~/linux/pre/name_)'
	],
	['one whose files stay needs nothing', REQUIREMENTS, toml('linux', '"pre/still_" = 1')],
	['one no file has needs nothing', REQUIREMENTS, toml('linux', '"pre/none_" = 1')],
	[
		'a scattered folder is refused',
		REQUIREMENTS,
		toml('linux', '"ss/" = 1'),
		'dir-split: ss/ => (split) (~/linux/ss)'
	],
	[
		'a folder that leaves the driver is refused',
		REQUIREMENTS,
		toml('linux', '"away/" = 1'),
		'dir-split: away/ => (split) (~/linux/away)'
	],
	[
		'so is a file',
		REQUIREMENTS,
		toml('linux', '"away/a.lua" = 1'),
		'dir-split: away/a.lua => (split) (~/linux/away/a.lua)'
	],
	[
		'so is the start of a name',
		REQUIREMENTS,
		toml('linux', '"leave/fix_" = 1'),
		'dir-split: leave/fix_ => (split) (~/linux/leave/fix_)'
	],
	[
		'so is a retired file',
		REQUIREMENTS,
		toml('linux', '"gone/g.lua" = 1'),
		'dir-split: gone/g.lua => (split) (~/linux/gone/g.lua)'
	],
	['a file that stays needs nothing', REQUIREMENTS, toml('linux', '"pre/kept_a.lua" = 1')],
	['whatever starts like it', REQUIREMENTS, toml('linux', '"fold/" = 1', '"fol/" = 1')],
	[
		'a key of the shared tree’s name is still the driver’s',
		REQUIREMENTS,
		toml('linux', '"aa/x.json" = 1', '"aa/deep/" = 1')
	],
	[
		'a line two drivers spell alike is written once',
		REQUIREMENTS,
		`${toml('linux', '"alike/" = 1')}\n${toml('macos', '"alike/" = 1')}`,
		'lua-module-quoted: "alike/" = 1 => "al/" = 1 (~/linux/alike)'
	],
	['a folder that stays needs nothing', REQUIREMENTS, toml('linux', '"none/" = 1')],
	[
		'a line two drivers spell differently is refused',
		REQUIREMENTS,
		`${toml('linux', '"both/" = 1')}\n${toml('macos', '"both/" = 1')}`,
		'lua-module-quoted: "both/" = 1 => "b1/" = 1 (~/linux/both)',
		'dir-split: both/ => (split) (~/macos/both)'
	],
	['a section of no driver is no driver’s', REQUIREMENTS, toml('android', '"aa/" = 1')],
	['nor is the next table', REQUIREMENTS, `${toml('linux')}\n[other]\n"aa/" = 1`],
	[
		'another line of the section is read as any text',
		REQUIREMENTS,
		toml('linux', 'a = "aa/x.json"'),
		'path: aa/x.json => ~/_shared/zz/x.json (root; ~/_shared/aa/x.json)'
	],
	['another file has no such section', '~/_shared/mm/other.toml', toml('linux', '"aa/" = 1')]
]);

table(test, () => planWorld(OWNERS), [
	[
		'a module a requirement looks for follows its driver',
		REQUIREMENTS,
		toml('linux', '"a" = ["\\"aa\\.one\\"", "aa\\.one"]'),
		'path-regex: aa\\.one => bb\\.one (~/linux/aa/one.lua)'
	],
	[
		'or the shared tree',
		REQUIREMENTS,
		toml('linux', '"a" = "text\\.x"'),
		'path-regex: text\\.x => core\\.text\\.x (~/_shared/lua/text/x.lua)'
	],
	[
		'one two drivers’ sections name is refused',
		REQUIREMENTS,
		`${toml('linux', '"a" = "both\\.x"')}\n${toml('macos', '"a" = "both\\.x"')}`,
		'dir-split: both\\.x => (split) (~/linux/both/x.lua)'
	],
	[
		'one outside a driver’s section is a text',
		REQUIREMENTS,
		`[detection.android.x]\n"a" = "aa\\.one"`
	],
	['even when the shared tree has it', REQUIREMENTS, `[detection.android.x]\n"a" = "text\\.x"`],
	['or before any section', REQUIREMENTS, '"a" = "text\\.x"'],
	['one that keeps its name needs nothing', REQUIREMENTS, toml('linux', '"a" = "kept\\.y"')],
	[
		'one nobody has or that retires is left',
		REQUIREMENTS,
		toml('linux', '"a" = ["no\\.one", "gone\\.g"]')
	],
	['another file looks for nothing', '~/_shared/mm/other.toml', toml('linux', '"a" = "aa\\.one"')]
]);
