// tools/test/mutation/tools/structure/plan-map.test.js

/**
 * ==============================================================================
 * MODULE: The Move Map
 * DESCRIPTION:
 * Where every file goes once the rules, the folding, the renames and the Lua name
 * collisions have spoken: one home per file, one file per home, and no Lua name
 * two roots would answer.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { at, openPlan } = worlds;

/** The map of a tree whose rules send each file where `moves` says. */
function planned(moves, tables = {}) {
	const plan = openPlan({}, { mapPath: (file) => moves[file], ...tables });
	return Object.fromEntries(plan.moveMap(Object.keys(moves)).map);
}
/** `count` files that hold a folder open. */
const open = (...folders) =>
	Object.fromEntries(
		folders.flatMap((folder) =>
			[1, 2].map((n) => [`${folder}/more_${n}.txt`, `${folder}/more_${n}.txt`])
		)
	);

/** The map of `moves` alone, in a tree where `folders` hold other files. */
function homes(moves, folders, tables) {
	const all = planned({ ...open(...folders), ...moves }, tables);
	return Object.fromEntries(Object.keys(moves).map((file) => [file, all[file]]));
}

test('the map reads the files of the index when none is given', () => {
	const files = { [at('linux/main.lua')]: '', '{tools}/x.cjs': '' };
	const plan = openPlan(files, { mapPath: (file) => file.replace('main', 'entry') });
	const { files: listed, map } = plan.moveMap();
	assert.ok(listed.includes('linux/main.lua'));
	assert.ok(!listed.some((file) => file.includes('x.cjs')));
	assert.equal(map.get('linux/main.lua'), 'linux/entry.lua');
});

test('a folder of one test file today is left to its suite', () => {
	const file = 'linux/tests/unit/aa/bb/test_x.lua';
	const folders = ['linux/tests', 'linux/tests/unit', 'linux/tests/unit/aa'];
	assert.deepEqual(homes({ [file]: file }, folders), { [file]: file });
	const was = 'linux/tests/unit/aa/test_x.lua';
	assert.deepEqual(homes({ [was]: file }, folders), { [was]: was }, 'the new folder folds');
});

test('a file drops the prefix its feature folder already says', () => {
	assert.deepEqual(
		homes({ 'linux/o/metrics_xx.lua': 'linux/metrics/metrics_xx.lua', 'linux/o/gone.lua': null }, [
			'linux',
			'linux/metrics'
		]),
		{ 'linux/o/metrics_xx.lua': 'linux/metrics/xx.lua', 'linux/o/gone.lua': null }
	);
});

test('a prefix stays when the short name is another file of the folder', () => {
	const two = {
		'linux/o/metrics_xx.lua': 'linux/metrics/metrics_xx.lua',
		'linux/o/metric_xx.lua': 'linux/metrics/metric_xx.lua'
	};
	assert.deepEqual(homes(two, ['linux', 'linux/metrics']), two, 'two files want one name');
	const taken = {
		'linux/o/metrics_xx.lua': 'linux/metrics/metrics_xx.lua',
		'linux/o/xx.lua': 'linux/metrics/xx.lua'
	};
	assert.deepEqual(homes(taken, ['linux', 'linux/metrics']), taken, 'a file has it already');
});

test('a module whose name the code builds while it runs keeps its file name', () => {
	const file = 'linux/oo/metrics_xx.lua';
	const moves = { [file]: 'linux/metrics/metrics_xx.lua' };
	const kept = (pin) =>
		homes(moves, ['linux', 'linux/metrics'], { pinnedModules: () => new Set([pin]) });
	assert.deepEqual(kept('linux|oo.metrics_xx'), moves, 'pinned by its name');
	assert.deepEqual(kept('linux|stem:metrics_xx'), moves, 'pinned by its file');
	for (const other of ['macos|oo.metrics_xx', 'macos|stem:metrics_xx', 'linux|stem:metrics_xx.lua'])
		assert.deepEqual(kept(other), { [file]: 'linux/metrics/xx.lua' }, other);
	const script = 'windows/oo/metrics_xx.ahk';
	const pins = { pinnedModules: () => new Set(['windows|stem:metrics_xx.ahk', 'windows|null']) };
	assert.deepEqual(
		homes({ [script]: 'windows/metrics/metrics_xx.ahk' }, ['windows', 'windows/metrics'], pins),
		{ [script]: 'windows/metrics/xx.ahk' },
		'only a Lua module has a name to build'
	);
});

test('a shared module gives way to the driver module of the same name', () => {
	const folders = ['linux', '_shared', 'linux/zz', '_shared/zz', 'linux/zz/kk', '_shared/zz/kk'];
	const stays = (...files) => Object.fromEntries(files.map((file) => [file, file]));
	assert.deepEqual(
		homes(
			{
				...stays('linux/zz/ww.lua', '_shared/zz/ww.lua', '_shared/zz/vv.lua'),
				'_shared/lua/g.lua': null
			},
			folders
		),
		{
			'linux/zz/ww.lua': 'linux/zz/ww.lua',
			'_shared/zz/ww.lua': '_shared/zz/ww_core.lua',
			'_shared/zz/vv.lua': '_shared/zz/vv.lua',
			'_shared/lua/g.lua': null
		}
	);
	assert.deepEqual(homes(stays('linux/zz/kk/init.lua', '_shared/zz/kk/init.lua'), folders), {
		'linux/zz/kk/init.lua': 'linux/zz/kk/init.lua',
		'_shared/zz/kk/init.lua': '_shared/zz/kk/core.lua'
	});
});

test('a collision the suffix does not end is refused, by name', () => {
	const files = [
		'linux/zz/ww.lua',
		'_shared/zz/ww.lua',
		'linux/zz/ww_core.lua',
		'linux/zz/uu.lua',
		'_shared/zz/uu.lua',
		'linux/zz/uu_core.lua'
	];
	assert.throws(() => planned(Object.fromEntries(files.map((file) => [file, file]))), {
		message: 'unresolved Lua module collisions: zz.uu_core, zz.ww_core'
	});
});

test('one collision or one file left behind is enough to refuse', () => {
	const same = (...files) => Object.fromEntries(files.map((file) => [file, file]));
	assert.throws(
		() => planned(same('linux/zz/ww.lua', '_shared/zz/ww.lua', 'linux/zz/ww_core.lua')),
		{
			message: 'unresolved Lua module collisions: zz.ww_core'
		}
	);
	assert.throws(() => planned(same('_shared/lua/vendor/x.txt', '_shared/y.txt')), {
		message: /^1 file/
	});
});

test('no file may stay under the old shared Lua root', () => {
	const moves = { ...open('_shared', '_shared/lua', '_shared/lua/zz') };
	assert.throws(() => planned(moves), {
		message:
			'4 file(s) stay under _shared/lua/, e.g. _shared/lua/more_1.txt: give them a home in rules.cjs'
	});
});

test('two files never share a home', () => {
	const retired = { 'linux/d.lua': null, 'linux/e.lua': null };
	assert.deepEqual(planned(retired), retired);
	const moves = { 'linux/a.lua': 'linux/c.lua', 'linux/b.lua': 'linux/c.lua' };
	assert.throws(() => planned(moves), {
		message: 'two files map to linux/c.lua: linux/a.lua and linux/b.lua'
	});
});

test('the name a Lua file answers to depends on its root', () => {
	const { luaModuleName } = openPlan({});
	for (const [file, today, target = today] of [
		['linux/core/fs.lua', 'core.fs'],
		['linux/core/fs/init.lua', 'core.fs'],
		['linux/init_all.lua', 'init_all'],
		['linux/x.lua.txt', null],
		['', null],
		[null, null],
		['_shared/lua/text/x.lua', 'text.x'],
		['_shared/lua/tests/x.lua', 'tests.x'],
		['_shared/text/x.lua', null, 'text.x'],
		['_shared/tests/lua/x.lua', null, 'tests.lua.x'],
		['_shared/tests/other/x.lua', null, null],
		['_shared/text/tests/x.lua', null, 'text.tests.x'],
		['_shared/text/tests/lua/x.lua', null, 'text.tests.lua.x']
	])
		assert.deepEqual([luaModuleName(file), luaModuleName(file, true)], [today, target], file);
});

test('a collision is a name a driver and the shared root both answer', () => {
	const { luaCollisions } = openPlan({});
	const files = [
		'macos/zz/x.lua',
		'linux/zz/x.lua',
		'windows/zz/x.lua',
		'linux/zz/alone.lua',
		'linux/zz/x.txt',
		'_shared/zz/x.lua',
		'_shared/zz/x.json',
		'_shared/tests/lua/y.lua',
		'linux/tests/lua/y.lua',
		'_shared/lua/zz/old.lua',
		'linux/zz/old.lua',
		'_shared/lua/test/t.lua',
		'linux/test/t.lua',
		'_shared/test/init.lua',
		'linux/test.lua',
		'macos/tests/init.lua',
		'_shared/lua/tests.lua'
	];
	assert.deepEqual(luaCollisions(files), [
		{ driver: 'linux', name: 'zz.old', file: 'linux/zz/old.lua' },
		{ driver: 'linux', name: 'zz.x', file: 'linux/zz/x.lua' },
		{ driver: 'macos', name: 'zz.x', file: 'macos/zz/x.lua' }
	]);
	assert.deepEqual(luaCollisions(files, false), [
		{ driver: 'linux', name: 'zz.old', file: 'linux/zz/old.lua' }
	]);
});
