// packages/analysis/analyzer/tests/common/unit/lib/analysis_compile_layouts.cjs

/**
 * ==============================================================================
 * MODULE: Hand-made Layouts For The Compile Tests
 * DESCRIPTION:
 * What the tests of the layout analysis's compile share: layouts of a few
 * keys written with the levels they use only, compiled ways read as short
 * texts or plain data, one score session trial held to a whole compile, and a
 * small seeded generator.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

// The levels of a layout that declares none.
const DEFAULT_WIDTH = 4;
// Two totals of the same layout may differ by the rounding of their sums.
const ROUNDING = 1e-9;

/**
 * A cell or a rule's result: the dead key of a state.
 * @param {string} state - The state it enters.
 * @returns {{dead: string}}
 */
const dead = (state) => ({ dead: state });

/**
 * A layout input of a few keys.
 * @param {object} rows - Code → cells; the levels left out are empty.
 * @param {object} [table] - Its dead-key rules.
 * @param {object} [more] - Other fields (levels, modifiers, context, magic).
 * @returns {object}
 */
function layoutOf(rows, table = {}, more = {}) {
	const width = more.levels ? more.levels.length : DEFAULT_WIDTH;
	const full = Object.fromEntries(
		Object.entries(rows).map(([code, row]) => [
			code,
			Array.from({ length: width }, (_, i) => (row[i] === undefined ? null : row[i]))
		])
	);
	return { id: 'test', rows: full, dead: table, ...more };
}

/**
 * The ways of a character or a text, best first, each as « keys layers ».
 * @param {object} compiled - compileWays()'s result, or a trial's.
 * @param {string} target - Character or text.
 * @returns {string[]}
 */
const waysOf = (compiled, target) =>
	(compiled.ways.get(target) || compiled.texts.get(target) || []).map(
		(way) => `${way.keys.join('+')} ${way.layers.join('+')}`
	);

/**
 * A way as a page reads it: without the engine's symbol-keyed notes.
 * @param {object} way
 * @returns {object}
 */
const plainWay = (way) => Object.fromEntries(Object.entries(way));

/**
 * What a compile says of a layout, as plain data.
 * @param {object} compiled - compileWays()'s result, or a trial's.
 * @returns {{ways: Map, texts: Map, best: Map, distinct: number}}
 */
function readable(compiled) {
	const lists = (map) => new Map([...map].map(([name, list]) => [name, list.map(plainWay)]));
	return {
		ways: lists(compiled.ways),
		texts: lists(compiled.texts),
		best: new Map([...compiled.best].map(([char, way]) => [char, plainWay(way)])),
		distinct: compiled.distinct
	};
}

/**
 * Whether two totals are one up to the rounding of their sums.
 * @param {number} a
 * @param {number} b
 * @returns {boolean}
 */
const sameTotal = (a, b) => Math.abs(a - b) <= ROUNDING * Math.abs(b);

/**
 * One score session trial from a layout to another, held to a whole compile
 * and a whole analysis of the second.
 * @param {object} engine - The engine under test.
 * @param {object} corpus - N-gram counts.
 * @param {{keyboard?: string}} [options] - The session's.
 * @returns {function(object, object, string=): object} tried(from, to, how):
 *   the trial's compiled ways; `how` is the way it must compile.
 */
function trialRunner(engine, corpus, options = {}) {
	const board = engine.keyboard(options.keyboard || 'iso');
	return (from, to, how = 'incremental') => {
		const trial = engine.scoreSession(from, corpus, options).trial(to);
		assert.equal(trial.compile, how);
		const whole = engine.compileWays(engine.layoutFromRows(to), board, null);
		assert.deepEqual(readable(trial.compiled), readable(whole));
		const { total } = engine.analyse(to, corpus, options).score;
		assert.ok(sameTotal(trial.total, total), `${trial.total} is not ${total}`);
		return trial.compiled;
	};
}

/**
 * A small seeded generator (a 32-bit linear congruential one, read from its
 * high bits), so a failure names its seed.
 * @param {number} seed - 32-bit seed.
 * @returns {function(number): number} below(n): an integer in [0, n).
 */
function seeded(seed) {
	let state = Math.imul(seed, 0x9e3779b1) >>> 0;
	return (n) => {
		state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
		return Math.floor((state / 2 ** 32) * n);
	};
}

/**
 * A chain of dead states: A enters the first, each S the next, D types « x ».
 * @param {number} links - Its states.
 * @param {boolean} reversed - Whether the tables are listed against the chain.
 * @returns {{rows: object, table: object}} The keys and the dead tables.
 */
function deadChain(links, reversed) {
	const tables = [];
	for (let i = 1; i < links; i++) tables.push([`s${i}`, { s: dead(`s${i + 1}`) }]);
	tables.push([`s${links}`, { d: 'x' }]);
	if (reversed) tables.reverse();
	return {
		rows: { KeyA: [dead('s1')], KeyS: ['s'], KeyD: ['d'] },
		table: Object.fromEntries(tables)
	};
}

module.exports = {
	dead,
	deadChain,
	layoutOf,
	waysOf,
	plainWay,
	readable,
	sameTotal,
	trialRunner,
	seeded
};
