// tools/mutation/kept-kills.cjs

/**
 * ==============================================================================
 * MODULE: Which Kept Kills Still Hold
 * DESCRIPTION:
 * Counts the kills an earlier run kept that hold today, and names the statements
 * whose change ended the others.
 *
 * FEATURES & RATIONALE:
 * 1. One statement every test needs can end all the kills of a module at once. The
 *    run then judges every mutant again, for days, and nothing says that a single
 *    line was the cause. It is named before anything is judged.
 * 2. A state is a digest, which tells that something changed and not what. The
 *    statements behind the state of each kill are therefore noted beside it: those
 *    every kill needs in one list, those of its test file in another, each once.
 * ==============================================================================
 */

'use strict';

const { digest } = require('./digest.cjs');

const DEAD = ['killed', 'timeout'];
const NAMED = 5;
const statementsKey = (list) => `statements:${digest(JSON.stringify(list))}`;
const stateKey = (state) => `state:${state}`;

/**
 * Notes, once each, the statements behind the states of the test files that kill.
 * @param {{get: Function, set: Function}} cache Where they are kept.
 * @param {{state: Function, shared: Function, own: Function}} states What a kill depends on (ahk-kill-state.cjs).
 * @returns {(file: string) => void} Notes the state of a file.
 */
function stateNotes(cache, states) {
	const keep = (list) => {
		const key = statementsKey(list);
		if (!cache.get(key)) cache.set(key, list);
		return key;
	};
	return (file) => {
		const key = stateKey(states.state(file));
		if (!cache.get(key)) cache.set(key, [keep(states.shared()), keep(states.own(file))]);
	};
}

/** The names of the statements that are not the same in two lists, each with what happened to it. */
function changesBetween(before, after) {
	const only = (list, others) => {
		const known = new Set(others.map(String));
		return new Set(list.filter((one) => !known.has(String(one))).map(([label]) => label));
	};
	const [gone, come] = [only(before, after), only(after, before)];
	return [...new Set([...gone, ...come])].map(
		(label) => `${label} ${!gone.has(label) ? 'came' : come.has(label) ? 'changed' : 'left'}`
	);
}

/** The kept kills one lane meets in a run. */
class KeptKills {
	constructor() {
		this.total = 0;
		this.held = 0;
		this.lost = new Map();
	}

	/**
	 * Counts a verdict an earlier run kept.
	 * @param {{state: string, tests: [string, string][]}|undefined} known The verdict.
	 * @param {boolean} holds Whether it holds today.
	 */
	count(known, holds) {
		if (!DEAD.includes(known?.state)) return;
		this.total += 1;
		if (holds) this.held += 1;
		else for (const pair of known.tests) this.lost.set(pair, (this.lost.get(pair) || 0) + 1);
	}

	/** Whether an earlier run kept some and none holds. */
	get allLost() {
		return this.total > 0 && this.held === 0;
	}

	/**
	 * What to say of them: nothing when all hold.
	 * @param {string} name The lane.
	 * @param {{get: Function}} cache Where the statements were noted.
	 * @param {(file: string) => [string, string][]|undefined} statementsOf Those a kill by a
	 *   test file needs now, nothing for one that is gone.
	 * @returns {string[]} The lines.
	 */
	lines(name, cache, statementsOf) {
		if (this.held === this.total) return [];
		const counts = new Map();
		const add = (what, kills) => counts.set(what, (counts.get(what) || 0) + kills);
		for (const [[file, state], kills] of this.lost) {
			const after = statementsOf(file);
			const noted = cache.get(stateKey(state));
			if (!after) add(`${file} left`, kills);
			else if (noted)
				for (const change of changesBetween(
					noted.flatMap((key) => cache.get(key) || []),
					after
				))
					add(change, kills);
			else add('unknown: an earlier tool kept it, or a run of that mutant alone', kills);
		}
		const rows = [...counts].sort(([, left], [, right]) => right - left);
		const more = rows.length > NAMED ? [`    and ${rows.length - NAMED} other change(s)`] : [];
		return [
			`  ${name}: ${this.held} of ${this.total} kept kill(s) hold; what ended the others, with how many each:`,
			...rows.slice(0, NAMED).map(([what, kills]) => `    ${kills}: ${what}`),
			...more
		];
	}
}

/**
 * Says which kept kills no longer hold and why, and notes what the others depend on.
 * Asked to prove them, a run that finds none would judge every mutant again: it stops.
 */
function sayKept(name, lane, mutants, kept, { cache, prove }) {
	const lines = kept.lines(name, cache, (file) => lane.statementsOf(file));
	lines.forEach((line) => console.log(line));
	if (prove && kept.allLost)
		throw new Error(
			`${name}: none of the ${kept.total} kept kill(s) holds, so --prove-kept has nothing to prove. ` +
				'Undo what ended them (above), or run without it to judge every mutant again.'
		);
	const holding = mutants.filter(({ kept, state }) => kept && DEAD.includes(state));
	for (const file of new Set(holding.flatMap(({ tests, killer }) => killer?.file ?? tests)))
		lane.noteKiller(file);
}

module.exports = { DEAD, KeptKills, sayKept, stateNotes };
