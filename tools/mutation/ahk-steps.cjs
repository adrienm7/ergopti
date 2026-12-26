// tools/mutation/ahk-steps.cjs

/**
 * ==============================================================================
 * MODULE: Steps Of A Judging Process
 * DESCRIPTION:
 * Reads what a process that judges many woven mutants wrote before it ended
 * (ahk-judge.cjs), and tells which of them another process can still judge.
 *
 * FEATURES & RATIONALE:
 * 1. The steps are read while the script writes them: the last line may be cut.
 * 2. A line AutoHotkey refused is only searched for in a script that never started.
 *    The tests run child scripts, whose own warnings look the same in the output.
 * ==============================================================================
 */

'use strict';

const QUOTED_OUTPUT = 300;

/** Reads the lines a judging runner wrote. */
function readSteps(steps) {
	const states = new Map();
	const capped = new Map();
	const unusable = new Map();
	const killers = new Map();
	let stopped = null;
	let trying = null;
	let running = null;
	let suspect = null;
	const tried = new Map();
	let places = null;
	const ready = /^ready$/m.test(steps);
	const absent = steps.startsWith('absent');
	// The script may still be writing the last line.
	for (const line of steps.split('\n').slice(0, -1).filter(Boolean)) {
		const [number, state, kind, why] = line.split('\t');
		if (!state) continue;
		[trying, running] = [null, null];
		if (number === 'trying') trying = Number(state) - 1;
		else if (number === 'tried') tried.set(Number(state) - 1, kind);
		else if (number === 'suspect') [suspect, stopped] = [Number(state) - 1, null];
		else if (number === 'unusable')
			unusable.set(Number(state) - 1, { kind, why, early: states.size === 0 });
		else if (number === 'slots') places = state === 'unknown' ? null : state.split(',').map(Number);
		else if (state === 'started') stopped = Number(number);
		else if (state === 'running') running = Number(kind) - 1;
		else if (['killed', 'survived', 'capped'].includes(state)) {
			if (state === 'capped')
				capped.set(Number(number), { left: Number(kind), tried: Number(why) });
			if (state === 'killed') killers.set(Number(number), { index: Number(kind) - 1, by: why });
			states.set(Number(number), state);
			stopped = null;
		}
	}
	const ended = { stopped, trying, running, suspect };
	return { states, capped, killers, ...ended, ready, absent, unusable, tried, places };
}

/** The line AutoHotkey refused to load the script for, or null. */
function refusedLine(output) {
	const refusal = /\((\d+)\) : ==> /.exec(output);
	return refusal ? Number(refusal[1]) : null;
}

/**
 * The line AutoHotkey refused to load a woven script for, or null. Once it started, such a
 * line in its output is one a child script of a test printed about itself.
 */
const refusalOf = ({ ready }, output) => (ready ? null : refusedLine(output));

/** Whether a script did not load for a line that only notes a place. */
const refusesNote = ({ owners }, { refusedLine: line }) =>
	line !== null && owners[line - 1]?.length === 0;

/** The two halves of a list, or nothing of a single mutant: it is judged alone. */
function halves(list) {
	const middle = Math.ceil(list.length / 2);
	return list.length > 1 ? [list.slice(0, middle), list.slice(middle)] : [];
}

/**
 * The woven mutants another process can still judge after one ended, as the
 * lists to run. One mutant the script does not load with never condemns the
 * others: its line names a few, and halves of those find it. A test that never
 * ends condemns none of them. A source this process never loads leaves all its
 * mutants to processes of their own.
 */
function openMutants(
	{ woven, owners },
	{ states, stopped, trying = null, suspect = null, absent, refusedLine: line, output }
) {
	if (absent) return [];
	if (trying !== null || suspect !== null) return [woven.filter((index) => !states.has(index + 1))];
	if (line !== null) {
		const guilty = new Set(owners[line - 1] || woven);
		return [woven.filter((index) => !guilty.has(index)), ...halves([...guilty])];
	}
	if (woven.length > 0 && states.size === 0 && stopped === null) {
		const said = output.trim().slice(-QUOTED_OUTPUT);
		console.log(`  windows: a batch of ${woven.length} mutants judged none: ${said}`);
		return halves(woven);
	}
	return [woven.filter((index) => !states.has(index + 1) && index + 1 !== stopped)];
}

module.exports = { openMutants, readSteps, refusalOf, refusedLine, refusesNote };
