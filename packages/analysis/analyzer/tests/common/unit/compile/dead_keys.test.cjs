// packages/analysis/analyzer/tests/common/unit/compile/dead_keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Dead Keys
 * DESCRIPTION:
 * compileWays() on hand-made layouts whose dead keys compose characters and
 * texts, alone or chained: what a composed way holds, which of several is kept
 * and how deep chains go.
 *
 * WHAT IS CHECKED:
 * 1. One dead key: the joined way, field by field, a text output's width, the
 *    dead key closed by a thumb key, dead keys typed by another dead key.
 * 2. Choice: the documented order between composed ways, on equal keys too.
 * 3. Chains: rules listed in the order they are typed or against it, up to
 *    four links against it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { dead, deadChain, layoutOf } = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('compile: dead_keys');
// Without substitutes, a compile holds the layout's own characters alone.
const { engine } = loadAnalysis({
	change(data) {
		data.model.substitutions = {};
	}
});
const ISO = engine.keyboard('iso');
const [A, S, D, F, SPACE, ALTGR] = ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'Space', 'AltRight'].map(
	(code) => ISO.index.get(code)
);
// The passes made over the rules: the links followed of a chain listed against its order.
const DEEPEST_CHAIN = 4;

/**
 * Compiles rows and dead tables.
 * @param {object} rows - Code → cells; the levels left out are empty.
 * @param {object} table - State → typed → output.
 * @param {object} [board] - From keyboard(); ISO when absent.
 * @returns {object} compileWays()'s result.
 */
const compile = (rows, table, board = ISO) =>
	engine.compileWays(engine.layoutFromRows(layoutOf(rows, table)), board, null);

// ===============================
// ======= 1/ One dead key =======
// ===============================

check('a composed character joins the dead key then the typed key', () => {
	const compiled = compile(
		{ KeyA: [null, dead('acute')], KeyS: [null, null, null, 'e'] },
		{ acute: { e: 'é' } }
	);
	assert.deepEqual(compiled.ways.get('é'), [
		{
			keys: [A, S],
			layers: [1, 3],
			// Shift on both keys, AltGr on the second alone.
			shift: 2,
			altgr: 1,
			held: [ALTGR],
			dead: true,
			cost: 1.5 + 2,
			level: 'acute/shift_altgr',
			state: 'acute'
		}
	]);
	assert.deepEqual([...compiled.ways.keys()].sort(), ['e', 'é']);
	assert.equal(compiled.distinct, 2);
	assert.equal(compiled.texts.size, 0);
});

check('the held keys of both presses are listed in order', () => {
	const compiled = compile(
		{ KeyA: [null, null, dead('acute')], KeyS: ['e'], KeyD: [null, null, 'i'] },
		{ acute: { e: 'é', i: 'í' } }
	);
	assert.deepEqual(compiled.best.get('é').held, [ALTGR]);
	assert.deepEqual(compiled.best.get('í').held, [ALTGR, ALTGR]);
	assert.equal(compiled.best.get('í').altgr, 2);
	assert.equal(compiled.best.get('í').cost, 3);
});

check('a composed text has the width of its characters, a composed character none', () => {
	const compiled = compile(
		{ KeyA: [dead('one')], KeyS: ['u'], KeyD: ['s'] },
		{ one: { u: 'où', s: '😀', a: 'never' } }
	);
	assert.deepEqual(
		compiled.texts,
		new Map([
			[
				'où',
				[
					{
						keys: [A, S],
						layers: [0, 0],
						shift: 0,
						altgr: 0,
						held: [],
						dead: true,
						cost: 2,
						level: 'one/base',
						state: 'one',
						width: 2
					}
				]
			]
		])
	);
	// 😀 is one character of two UTF-16 units.
	assert.deepEqual(compiled.ways.get('😀')[0].keys, [A, D]);
	assert.equal('width' in compiled.ways.get('😀')[0], false);
	// u, s, 😀, then o and ù from the text.
	assert.equal(compiled.distinct, 5);
});

check('an empty output, an untyped key and a state without a key give nothing', () => {
	const compiled = compile(
		{ KeyA: [dead('one')], KeyS: ['u'] },
		{ one: { u: '', z: 'ž' }, none: { u: 'ü' }, two: { u: 'û' } }
	);
	assert.deepEqual([...compiled.ways.keys()], ['u']);
	assert.equal(compiled.texts.size, 0);
	assert.equal(compiled.distinct, 1);
});

check('only a sequence closed by a thumb key is marked as the sign of its dead key', () => {
	const rows = {
		KeyA: [dead('hat')],
		KeyS: ['e'],
		KeyF: [dead('ring')],
		Space: [' ', dead('under')]
	};
	const compiled = compile(rows, {
		hat: { ' ': '^', e: 'ê' },
		under: { e: 'ẹ' }
	});
	assert.equal(compiled.best.get('^').terminated, true);
	assert.deepEqual(compiled.best.get('^').keys, [A, SPACE]);
	assert.equal('terminated' in compiled.best.get('ê'), false);
	// The space bar opens it, a finger closes it.
	assert.deepEqual(compiled.best.get('ẹ').keys, [SPACE, S]);
	assert.equal('terminated' in compiled.best.get('ẹ'), false);
	assert.equal('terminated' in compiled.best.get(' '), false);

	// The right thumb closes it too, on a board that has a key under it.
	const corne = engine.keyboard('corne');
	const right = compile({ KeyA: [dead('hat')], Convert: ['n'] }, { hat: { n: '^' } }, corne);
	assert.deepEqual(right.best.get('^').keys, [corne.index.get('KeyA'), corne.index.get('Convert')]);
	assert.equal(right.best.get('^').terminated, true);
});

check('a dead key typed by another dead key gives a character, a state or a text', () => {
	const compiled = compile(
		{ KeyA: [dead('one')], KeyS: [dead('two')], KeyD: ['e'] },
		{
			one: { 'dead:two': '¨', 'dead:one': dead('three'), e: '1' },
			two: { 'dead:one': 'ab', e: '2' },
			three: { e: '3' }
		}
	);
	const keys = (char) => compiled.ways.get(char).map((way) => way.keys);
	assert.deepEqual(keys('¨'), [[A, S]]);
	assert.equal(compiled.best.get('¨').level, 'one/base');
	assert.deepEqual(compiled.texts.get('ab')[0].keys, [S, A]);
	assert.deepEqual(keys('1'), [[A, D]]);
	assert.deepEqual(keys('2'), [[S, D]]);
	// one twice enters three.
	assert.deepEqual(keys('3'), [[A, A, D]]);
	assert.deepEqual(compiled.best.get('3'), {
		keys: [A, A, D],
		layers: [0, 0, 0],
		shift: 0,
		altgr: 0,
		held: [],
		dead: true,
		cost: 3,
		level: 'three/base',
		state: 'three'
	});
	assert.deepEqual([...compiled.ways.keys()].sort(), ['e', '1', '2', '3', '¨'].sort());
});

// =========================
// ======= 2/ Choice =======
// =========================

check('of ways of equal cost and AltGr presses, the one with fewer keys comes first', () => {
	// x: Shift+a then Shift+s (2 keys, 2 Shift: 3), or d, d, f (3 keys: 3).
	const rows = {
		KeyA: [null, dead('up')],
		KeyS: [null, 'e'],
		KeyD: [dead('low')],
		KeyF: ['f']
	};
	const up = ['up', { e: 'x' }];
	const low = ['low', { 'dead:low': dead('lower') }];
	const lower = ['lower', { f: 'x' }];
	for (const states of [
		[up, low, lower],
		[low, lower, up]
	])
		assert.deepEqual(
			compile(rows, Object.fromEntries(states))
				.ways.get('x')
				.map((way) => [way.keys, way.cost]),
			[
				[[A, S], 3],
				[[D, D, F], 3]
			]
		);
});

check(
	'of ways of equal cost and length, the lower first key wins, then the lower second one',
	() => {
		const rows = {
			KeyA: [dead('a')],
			KeyS: ['s'],
			KeyD: ['d'],
			KeyF: [dead('f')]
		};
		const wanted = [
			[A, S],
			[A, D],
			[F, S],
			[F, D]
		];
		const tables = [
			{ a: { s: 'x', d: 'x' }, f: { s: 'x', d: 'x' } },
			{ f: { d: 'x', s: 'x' }, a: { d: 'x', s: 'x' } }
		];
		for (const table of tables)
			assert.deepEqual(
				compile(rows, table)
					.ways.get('x')
					.map((way) => way.keys),
				wanted
			);
	}
);

check('on the same keys the cheaper sequence replaces a dearer one offered before it', () => {
	// Both states are on A: « high » with Shift, « flat » without.
	const rows = { KeyA: [dead('flat'), dead('high')], KeyS: ['e'] };
	const high = ['high', { e: 'x' }];
	const flat = ['flat', { e: 'x' }];
	for (const states of [
		[high, flat],
		[flat, high]
	]) {
		const list = compile(rows, Object.fromEntries(states)).ways.get('x');
		assert.deepEqual(
			list.map((way) => [way.keys, way.level, way.cost]),
			[[[A, S], 'flat/base', 2]]
		);
	}
});

check('on the same keys at the same cost the rule listed first keeps its way', () => {
	// Shift on the dead key, or on the typed key: 2.5 either way.
	const rows = { KeyA: [dead('flat'), dead('high')], KeyS: ['e', 'E'] };
	const high = ['high', { e: 'x' }];
	const flat = ['flat', { E: 'x' }];
	const wayOf = (states) => compile(rows, Object.fromEntries(states)).ways.get('x');
	assert.deepEqual(
		wayOf([high, flat]).map((way) => [way.keys, way.layers, way.level]),
		[[[A, S], [1, 0], 'high/base']]
	);
	assert.deepEqual(
		wayOf([flat, high]).map((way) => [way.keys, way.layers, way.level]),
		[[[A, S], [0, 1], 'flat/shift']]
	);
});

check('a direct key stays before the composed ways, which fill the four kept', () => {
	const compiled = compile(
		{
			KeyA: [dead('one')],
			KeyS: ['s'],
			KeyD: ['d'],
			KeyF: ['f'],
			KeyG: ['g'],
			KeyQ: [null, null, null, 'x']
		},
		{ one: { g: 'x', f: 'x', d: 'x', s: 'x' } }
	);
	// AltGr+Shift+q costs 2 as « a then s » does, but holds AltGr: it is dropped fifth.
	assert.deepEqual(
		compiled.ways.get('x').map((way) => way.keys),
		[
			[A, S],
			[A, D],
			[A, F],
			[A, ISO.index.get('KeyG')]
		]
	);
});

// =========================
// ======= 3/ Chains =======
// =========================

/** The compiled ways of a chain of dead states. */
function chain(links, reversed) {
	const { rows, table } = deadChain(links, reversed);
	return compile(rows, table);
}

check('a chain listed in the order it is typed is followed at once', () => {
	const deep = DEEPEST_CHAIN + 3;
	const way = chain(deep, false).best.get('x');
	assert.deepEqual(way.keys, [A, ...new Array(deep - 1).fill(S), D]);
	assert.equal(way.cost, deep + 1);
	assert.equal(way.level, `s${deep}/base`);
});

check('a chain listed against it is followed one link per pass, four in all', () => {
	const way = chain(DEEPEST_CHAIN, true).best.get('x');
	assert.deepEqual(way.keys, [A, S, S, S, D]);
	assert.equal(chain(DEEPEST_CHAIN + 1, true).ways.has('x'), false);
});

check('a state entered a better way later on is followed again', () => {
	// « deep » is first entered by a then s; the rules of « two », listed after
	// its reader, add f then s, and another way of typing « s » (f then d).
	const compiled = compile(
		{ KeyA: [dead('one')], KeyF: [dead('two')], KeyS: ['s'], KeyD: ['d'] },
		{
			one: { s: dead('deep') },
			deep: { d: 'x' },
			two: { s: dead('deep'), d: 's' }
		}
	);
	assert.deepEqual(
		compiled.ways.get('x').map((way) => way.keys),
		[
			[A, S, D],
			[F, S, D],
			[A, F, D, D],
			[F, F, D, D]
		]
	);
});

check('a dead table shared by two layouts gives each its own ways', () => {
	const table = { one: { e: 'é' } };
	const first = compile({ KeyA: [dead('one')], KeyS: ['e'] }, table);
	const second = compile({ KeyD: [dead('one')], KeyF: ['e'] }, table);
	assert.deepEqual(first.best.get('é').keys, [A, S]);
	assert.deepEqual(second.best.get('é').keys, [D, F]);
});

check('a dead key with more texts than are kept split types each of them whole', () => {
	// The engine keeps 8192 short texts split. Each rule after « e » gives a text of its
	// own, on a character no key types.
	const table = { many: { e: 'œu' } };
	for (let i = 0; i < 8200; i++) {
		const char = String.fromCodePoint(0x4e00 + i);
		table.many[char] = `e${char}`;
	}
	const compiled = compile({ KeyA: [dead('many')], KeyS: ['e'] }, table);
	assert.deepEqual([...compiled.texts.keys()], ['œu']);
	assert.deepEqual(
		[compiled.texts.get('œu')[0].keys, compiled.texts.get('œu')[0].width],
		[[A, S], 2]
	);
	// « e », and the two characters its text alone types.
	assert.equal(compiled.distinct, 3);
});
