// packages/analysis/analyzer/tests/common/unit/compile/dead_key_oracle.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Every Sequence
 * DESCRIPTION:
 * compileWays() against a plain recursive enumeration of every key sequence
 * that types a character, on seeded random layouts of a few keys and dead
 * states.
 *
 * WHAT IS CHECKED:
 * 1. For each character and text, the four best sequences of the enumeration
 *    in the documented order: fewer presses and holds, fewer AltGr presses,
 *    fewer keys, lower keys.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { dead, layoutOf, seeded } = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('compile: dead_key_oracle');
// Without substitutes, a compile holds the layout's own characters alone.
const { engine } = loadAnalysis({
	change(data) {
		data.model.substitutions = {};
	}
});
const ISO = engine.keyboard('iso');
// The ways kept per character.
const KEPT_WAYS = 4;

/**
 * Compiles rows and dead tables.
 * @param {object} rows - Code → cells; the levels left out are empty.
 * @param {object} table - State → typed → output.
 * @param {object} [board] - From keyboard(); ISO when absent.
 * @returns {object} compileWays()'s result.
 */
const compile = (rows, table, board = ISO) =>
	engine.compileWays(engine.layoutFromRows(layoutOf(rows, table)), board, null);

const KEYS = ['KeyA', 'KeyS', 'KeyD', 'KeyF'];
const STATES = ['p', 'q', 'r'];
const CHARS = ['a', 'b', 'c', 'x'];

/**
 * A random layout whose rules enter later states and type later characters
 * only, listed in that order, so its sequences are finite and one pass finds
 * them all.
 * @param {function(number): number} below - From seeded().
 * @returns {{rows: object, dead: object}}
 */
function randomLayout(below) {
	const rows = {};
	for (const code of KEYS)
		rows[code] = Array.from({ length: 4 }, () => {
			const pick = below(9);
			if (pick < 3) return CHARS[pick];
			return pick < 6 ? dead(STATES[pick - 3]) : null;
		});
	const tables = {};
	STATES.forEach((state, i) => {
		tables[state] = {};
		for (const typed of ['a', 'b', 'c', 'dead:p', 'dead:q']) {
			// A state typed is listed before the state it is typed in.
			if (typed.startsWith('dead:') && STATES.indexOf(typed.slice(5)) > i) continue;
			const pick = below(5);
			if (pick === 0 && i + 1 < STATES.length) tables[state][typed] = dead(STATES[i + 1]);
			else if (pick === 1) tables[state][typed] = 'x';
			else if (pick === 2) tables[state][typed] = 'xy';
		}
	});
	return layoutOf(rows, tables);
}

/**
 * Every sequence that enters a state or types an output: the cells holding
 * it, then for each rule giving it, every way into the rule's state followed
 * by every way of what is typed there.
 * @param {{rows: object, dead: object}} layout - From randomLayout().
 * @param {string} target - « dead:<state> », a character or a text.
 * @returns {Array<{keys: number[], shift: number, altgr: number}>}
 */
function sequences(layout, target) {
	const name = (output) => (typeof output === 'string' ? output : `dead:${output.dead}`);
	const out = [];
	for (const [code, row] of Object.entries(layout.rows))
		row.forEach((cell, layer) => {
			if (cell !== null && name(cell) === target)
				out.push({ keys: [ISO.index.get(code)], shift: layer % 2, altgr: layer >= 2 ? 1 : 0 });
		});
	for (const [state, table] of Object.entries(layout.dead))
		for (const [typed, output] of Object.entries(table)) {
			if (name(output) !== target) continue;
			for (const a of sequences(layout, `dead:${state}`))
				for (const b of sequences(layout, typed))
					out.push({
						keys: [...a.keys, ...b.keys],
						shift: a.shift + b.shift,
						altgr: a.altgr + b.altgr
					});
		}
	return out;
}

/**
 * The documented choice: one sequence per list of keys, best first, four.
 * @param {Array<{keys: number[], shift: number, altgr: number}>} all - From sequences().
 * @returns {Array<object>}
 */
function bestOf(all) {
	const cost = (way) => way.keys.length + (way.shift + way.altgr) / 2;
	const sorted = all.slice().sort((a, b) => {
		if (cost(a) !== cost(b)) return cost(a) - cost(b);
		if (a.altgr !== b.altgr) return a.altgr - b.altgr;
		if (a.keys.length !== b.keys.length) return a.keys.length - b.keys.length;
		const at = a.keys.findIndex((k, i) => k !== b.keys[i]);
		return at < 0 ? 0 : a.keys[at] - b.keys[at];
	});
	const seen = new Set();
	return sorted
		.filter((way) => !seen.has(way.keys.join()) && seen.add(way.keys.join()))
		.slice(0, KEPT_WAYS);
}

check('seeded layouts: the four best of every sequence a plain enumeration finds', () => {
	const RUNS = 60;
	let composed = 0;
	for (let seed = 1; seed <= RUNS; seed++) {
		const layout = randomLayout(seeded(seed));
		const compiled = compile(layout.rows, layout.dead);
		for (const target of [...CHARS, 'xy']) {
			const wanted = bestOf(sequences(layout, target));
			const got = (compiled.ways.get(target) || compiled.texts.get(target) || []).map((way) => ({
				keys: way.keys,
				shift: way.shift,
				altgr: way.altgr
			}));
			assert.deepEqual(got, wanted, `seed ${seed}: ${target}`);
			composed += wanted.filter((way) => way.keys.length > 1).length;
		}
	}
	// The comparison is about composed ways: most layouts must have some.
	assert.ok(composed > RUNS, `${composed} composed ways compared`);
});
