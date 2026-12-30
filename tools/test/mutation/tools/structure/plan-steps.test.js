// tools/test/mutation/tools/structure/plan-steps.test.js

/**
 * ==============================================================================
 * MODULE: The Ordered Steps
 * DESCRIPTION:
 * Which step moves a file, in what order the steps run, which number each keeps
 * once some are done, and which step owes a reference its new spelling.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import paths from '../../../../lib/paths.cjs';
import worlds from '../lib/structure-plan-world.cjs';

const { TREES_REL } = paths;
const { at, openPlan } = worlds;
const MOVE_MAP = '{docs}/design/structure-plan/move-map.tsv';
const FRESH = { byOld: new Map(), stepped: false };

const asMap = (moves) => new Map(Object.entries(moves));

test('a file belongs to the step of the module it lands in', () => {
	const { stepKeyOf } = openPlan({});
	for (const [old, target, key] of [
		['_shared/zz/x.lua', 'linux/metrics/x.lua', '_shared'],
		['linux/zz/x.lua', 'linux/metrics/engine/x.lua', 'metrics'],
		['linux/zz/x.lua', null, 'zz'],
		['linux/zz/x.lua', 'linux/entry.lua', 'entry'],
		['linux/zz/x.lua', 'linux/core/text/engine/x.lua', 'core/text'],
		['linux/zz/x.lua', 'linux/platform/pack.app/x.lua', 'platform/pack'],
		['linux/zz/x.lua', 'linux/core/text.lua', 'core'],
		['linux/zz/x.lua', 'linux/ui/text/x.lua', 'ui'],
		['linux/zz/x.lua', 'linux/tests/unit/metrics/test_x.lua', 'metrics'],
		['linux/zz/x.lua', 'linux/tests/unit/core/fs/test_x.lua', 'core/fs'],
		['linux/zz/x.lua', 'linux/tests/fixtures/x.json', 'tests/fixtures'],
		['linux/zz/x.lua', 'linux/tests/support/x.lua', 'tests/support'],
		['linux/zz/x.lua', 'linux/tests/hardware/x.lua', 'tests/hardware'],
		['linux/zz/x.lua', 'linux/zz/tests/fixtures/x.json', 'zz'],
		['linux/zz/x.lua', '_shared/tests/lua/x.lua', 'tests/shared_lua'],
		['linux/zz/x.lua', 'linux/_shared/tests/lua/x.lua', '_shared'],
		['linux/zz/x.lua', 'linux/tests/unit', 'root']
	])
		assert.equal(stepKeyOf(old, target), key, `${old} -> ${target}`);
});

test('the plumbing moves first, the tests last, and one layer goes by name', () => {
	const { steps } = openPlan({});
	const order = [
		'tests/fixtures',
		'zz',
		'aa',
		'tray',
		'menu',
		'settings',
		'platform/yy',
		'core/bb',
		'core/aa'
	];
	const map = asMap({
		...Object.fromEntries(order.map((key, i) => [`linux/old/${i}.lua`, `linux/${key}/x/${i}.lua`])),
		'_shared/zz/x.lua': '_shared/yy/x.lua',
		'linux/stays.lua': 'linux/stays.lua'
	});
	assert.deepEqual(
		steps(map, FRESH).map(({ id, key }) => `${id} ${key}`),
		[
			'S01 _shared',
			'S02 core/aa',
			'S03 core/bb',
			'S04 platform/yy',
			'S05 settings',
			'S06 menu',
			'S07 tray',
			'S08 aa',
			'S09 zz',
			'S10 tests/fixtures'
		]
	);
});

test('the moves of a step are listed by their old path', () => {
	const { steps } = openPlan({});
	const moves = [
		['linux/m.lua', 'linux/aa/3.lua'],
		['linux/n.lua', 'linux/aa/2.lua'],
		['linux/o.lua', 'linux/aa/1.lua']
	];
	const [m, n, o] = moves;
	for (const map of [
		[n, o, m],
		[o, n, m]
	])
		assert.deepEqual(steps(new Map(map), FRESH), [{ id: 'S01', key: 'aa', moves }]);
});

test('a retired README leaves with the last file of its folder', () => {
	const { retiredReadmeStep } = openPlan({});
	const map = asMap({
		'linux/zz/README.md': null,
		'linux/zz/a.lua': 'linux/tests/fixtures/a.lua',
		'linux/zz/b.lua': 'linux/core/fs/b.lua',
		'linux/zz/c.lua': 'linux/zz/c.lua',
		'linux/zz/gone.lua': null,
		'linux/yy/README.md': null,
		'linux/yy/stays.lua': 'linux/yy/stays.lua',
		'linux/zzz.lua': 'linux/tests/support/z.lua'
	});
	const step = (old, target = map.get(old)) => retiredReadmeStep(map, old, target);
	assert.equal(step('linux/zz/README.md'), 'tests/fixtures');
	assert.equal(step('linux/zz/README.md', 'linux/README.md'), null, 'it moves like any file');
	assert.equal(step('linux/zz/gone.lua'), null, 'only a README waits');
	assert.equal(step('linux/yy/README.md'), null, 'nothing leaves its folder');
});

test('the README is retired in that step, or in its own when nothing leaves', () => {
	const { steps } = openPlan({});
	const keys = (moves) =>
		steps(asMap(moves), FRESH).map(({ key, moves: own }) => [key, own.length]);
	assert.deepEqual(keys({ 'linux/zz/README.md': null, 'linux/zz/a.lua': 'linux/menu/a.lua' }), [
		['menu', 2]
	]);
	assert.deepEqual(keys({ 'linux/zz/README.md': null }), [['zz', 1]]);
});

/** The numbers of the steps of `moves`, the committed map giving `numbers`. */
function numbered(moves, numbers) {
	const byOld = asMap(
		Object.fromEntries(Object.entries(numbers).map(([old, id]) => [at(old), id]))
	);
	return openPlan({})
		.steps(asMap(moves), { byOld, stepped: true })
		.map(({ id }) => id);
}

test('a step keeps its committed number once others are done', () => {
	const moves = { 'linux/a.lua': 'linux/zz/a.lua', 'linux/new.lua': 'linux/zz/new.lua' };
	assert.deepEqual(numbered(moves, { 'linux/a.lua': 'S07' }), ['S07'], 'the new file joins it');
	const refused = { message: 'step zz: the committed move map does not number it' };
	assert.throws(() => numbered(moves, {}), refused);
	assert.throws(() => numbered(moves, { 'linux/a.lua': 'S07', 'linux/new.lua': 'S08' }), refused);
});

test('a retired README does not number the step it rides with, unless it is alone', () => {
	const moves = { 'linux/zz/README.md': null, 'linux/zz/a.lua': 'linux/menu/a.lua' };
	const numbers = { 'linux/zz/README.md': 'S02', 'linux/zz/a.lua': 'S09' };
	assert.deepEqual(numbered(moves, numbers), ['S09']);
	assert.deepEqual(numbered({ 'linux/zz/README.md': null }, numbers), ['S02']);
	assert.throws(
		() => numbered({ ...moves, 'linux/zz/b.lua': null, 'linux/b.lua': 'linux/zz/b.lua' }, numbers),
		/step zz/,
		'another retired file has a number of its own'
	);
	const moved = {
		'linux/zz/README.md': 'linux/menu/README.md',
		'linux/zz/a.lua': 'linux/menu/a.lua'
	};
	assert.throws(() => numbered(moved, numbers), /step menu/, 'so has a README that moves');
});

test('the committed map gives each old path its step, and says whether one is done', () => {
	const { committedSteps } = openPlan({});
	const tsv = 'old\tnew\tstep\na\tb\tS01\n\nc\t\tS02\nd\te\tS03';
	const read = (...present) => committedSteps(tsv, (file) => present.includes(file));
	assert.deepEqual(
		[...read('a', 'c', 'd').byOld],
		[
			['a', 'S01'],
			['c', 'S02'],
			['d', 'S03']
		]
	);
	for (const [present, stepped] of [
		[['a', 'c', 'd'], false],
		[['b', 'c', 'd'], true],
		[['b', 'd'], true],
		[['a', 'e'], true],
		[['a', 'b', 'd', 'e'], false],
		[[], false],
		[['', 'a', 'd'], false]
	])
		assert.equal(read(...present).stepped, stepped, present.join());
});

test('the committed map of the repository is read against its index', () => {
	const row = (step) => `old\tnew\tstep\n${at('linux/a.lua')}\t${at('linux/b.lua')}\t${step}\n`;
	const here = (file) => openPlan({ [MOVE_MAP]: row('S05'), [at(file)]: '' }).committedSteps();
	assert.deepEqual([...here('linux/a.lua').byOld], [[at('linux/a.lua'), 'S05']]);
	assert.deepEqual([here('linux/a.lua').stepped, here('linux/b.lua').stepped], [false, true]);
	const plan = openPlan({ [MOVE_MAP]: row('S05'), [at('linux/b.lua')]: '' });
	assert.equal(plan.steps(asMap({ 'linux/a.lua': 'linux/zz/b.lua' }))[0].id, 'S05');
});

test('a reference waits for the last step that empties the folder it names', () => {
	const { attributeSteps } = openPlan({});
	const plan = [
		{ id: 'S01', moves: [['linux/zz/deep/a.lua'], ['linux/zz/d.lua']] },
		{ id: 'S02', moves: [['linux/zz/b.lua'], ['linux/yy/c.lua']] },
		{ id: 'S03', moves: [['macos/ww/c.lua']] }
	];
	const step = (resolution) => attributeSteps(plan, [{ resolution }])[0].step;
	for (const [old, id] of [
		['linux/zz/deep/a.lua', 'S01'],
		['linux/zz/deep', 'S01'],
		['linux/zz', 'S02'],
		['linux/yy', 'S02'],
		['linux/zz/b.lua', 'S02'],
		['linux', 'S02'],
		['macos/ww', 'S03'],
		['linux/other', 'unknown']
	])
		assert.equal(step({ oldRepo: at(old) }), id, old);
	assert.equal(step({ oldRepo: TREES_REL }), 'unknown', 'the folder of the trees');
	assert.equal(step(null), 'unknown');
	assert.equal(step({ oldRepo: null }), 'unknown');
	const later = [
		{ id: 'S01', moves: [['linux/zz/b.lua']] },
		{ id: 'S02', moves: [['linux/zz/a.lua']] }
	];
	assert.equal(attributeSteps(later, [{ resolution: { oldRepo: at('linux/zz') } }])[0].step, 'S02');
});

test('a runtime edit knows whether its module moves now, moved before or moves later', () => {
	const { runtimeEditState } = openPlan({});
	const moving = new Map([['linux|a.x', ['linux/a/x.lua', 'linux/b/x.lua', 'b.x']]]);
	const state = (present, old, fresh) =>
		runtimeEditState(moving, new Set(present), 'linux', old, fresh);
	assert.equal(state([], 'a.x', 'b.x'), 'moving');
	assert.equal(state(['linux|c.x'], 'a.x', 'c.x'), 'wrong');
	assert.equal(state(['linux|d.y', 'linux|c.y'], 'c.y', 'd.y'), 'moved');
	assert.equal(state(['linux|c.y'], 'c.y', 'd.y'), 'pending');
	assert.equal(state(['macos|c.y', 'macos|d.y'], 'c.y', 'd.y'), 'wrong');
});
