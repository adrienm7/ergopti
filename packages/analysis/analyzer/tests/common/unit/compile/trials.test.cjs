// packages/analysis/analyzer/tests/common/unit/compile/trials.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Seeded Trials
 * DESCRIPTION:
 * Seeded walks of score session trials over tiny layouts: few keys, dead
 * states and characters, so that ties, chains, loops and characters with more
 * ways than are kept are the rule. Each trial's ways, list for list, and its
 * score must be those of a fresh compile and analysis of the same layout.
 *
 * WHAT IS CHECKED:
 * 1. Every trial of every walk, committed or not, gives the whole compile's
 *    ways, texts, best ways and distinct characters; the last trial of each
 *    walk gives a whole analysis's score.
 * 2. The walks reach what they are for: partial compiles, trials that change
 *    nothing, composed characters and characters with all the ways kept.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { readable, sameTotal, seeded } = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('compile: trials');
const { engine } = loadAnalysis({
	change(data) {
		data.model.substitutions = { '—': '-', '─': '—', '…': '--' };
	}
});
const ISO = engine.keyboard('iso');
const CORPUS = engine.ngramsFromText('aeé-ea éa—ê …e');
const WALKS = 24;
const TRIALS = 12;

const CODES = ['KeyA', 'KeyS', 'KeyD', 'Space'];
const STATES = ['p', 'q', 'r'];
const CHARS = ['a', 'e', 'é', 'ê', '-', '—'];
const TYPED = [...CHARS, ...STATES.map((state) => `dead:${state}`)];

/** A random cell: a character, a dead key, a text or nothing. */
function randomCell(below) {
	const pick = below(12);
	if (pick < 5) return CHARS[below(CHARS.length)];
	if (pick < 9) return { dead: STATES[below(STATES.length)] };
	return pick === 9 ? 'ae' : null;
}

/** A random rule's result: a character, a state or a text. */
function randomResult(below) {
	const pick = below(8);
	if (pick < 5) return CHARS[below(CHARS.length)];
	return pick < 7 ? { dead: STATES[below(STATES.length)] } : 'ae';
}

/** A random layout of the four keys and three states. */
function randomLayout(below) {
	const rows = {};
	for (const code of CODES) rows[code] = Array.from({ length: 4 }, () => randomCell(below));
	const dead = {};
	for (const state of STATES) {
		dead[state] = {};
		for (let i = 0; i < 3; i++) dead[state][TYPED[below(TYPED.length)]] = randomResult(below);
	}
	return { id: 'walk', rows, dead };
}

/**
 * The layout a few changes away: two cells swapped, a cell or a rule written
 * again, a key or a rule taken out.
 * @param {object} layout - The current one; not written.
 * @param {function(number): number} below - From seeded().
 * @returns {object}
 */
function changed(layout, below) {
	const next = structuredClone(layout);
	const code = CODES[below(CODES.length)];
	const state = STATES[below(STATES.length)];
	const pick = below(10);
	if (pick < 5) {
		const other = CODES[below(CODES.length)];
		const [i, j] = [below(4), below(4)];
		if (next.rows[code] && next.rows[other]) {
			const cell = next.rows[code][i];
			next.rows[code][i] = next.rows[other][j];
			next.rows[other][j] = cell;
		}
	} else if (pick < 7) {
		if (!next.rows[code]) next.rows[code] = [null, null, null, null];
		next.rows[code][below(4)] = randomCell(below);
	} else if (pick === 7) delete next.rows[code];
	else if (pick === 8 && next.dead[state]) {
		const typed = Object.keys(next.dead[state]);
		if (typed.length) delete next.dead[state][typed[below(typed.length)]];
	} else {
		if (!next.dead[state]) next.dead[state] = {};
		next.dead[state][TYPED[below(TYPED.length)]] = randomResult(below);
	}
	return next;
}

const reached = { none: 0, incremental: 0, whole: 0, full: 0, composed: 0 };

check('every trial compiles and scores as from nothing', () => {
	for (let seed = 1; seed <= WALKS; seed++) {
		const below = seeded(seed);
		let current = randomLayout(below);
		const session = engine.scoreSession(current, CORPUS, {});
		for (let step = 0; step < TRIALS; step++) {
			const layout = changed(current, below);
			const trial = session.trial(layout);
			const label = `walk ${seed}, trial ${step} (${trial.compile})`;
			const whole = engine.compileWays(engine.layoutFromRows(layout), ISO, null);
			assert.deepEqual(readable(trial.compiled), readable(whole), label);
			// An analysis costs more than the trials: the last one of each walk, whose
			// counts were carried over from every layout committed before it.
			if (step === TRIALS - 1) {
				const { total } = engine.analyse(layout, CORPUS, {}).score;
				assert.ok(sameTotal(trial.total, total), label);
			}
			reached[trial.compile] += 1;
			for (const list of whole.ways.values()) {
				if (list.length === 4) reached.full += 1;
				if (list[0].keys.length > 1) reached.composed += 1;
			}
			if (below(2) === 0) {
				trial.commit();
				current = layout;
			}
		}
	}
});

check('the walks reach partial compiles, idle ones and full lists', () => {
	for (const [kind, count] of Object.entries(reached)) assert.ok(count > 0, `${kind}: ${count}`);
});
