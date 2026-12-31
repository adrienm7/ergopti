// tools/mutation/verdicts.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Verdicts
 * DESCRIPTION:
 * Decides which verdicts of an earlier run still hold, so that a run after a new
 * test only replays the mutants that test can change.
 * ==============================================================================
 */

'use strict';

const { DEAD, KeptKills } = require('./kept-kills.cjs');

// A mutant of a file this host never compiles: only a run on that system judges it.
const OTHER_SYSTEM = 'not judged on this system';

/**
 * Whether an earlier verdict still holds for the tests selected now. A killed
 * mutant needs the tests that killed it, unchanged. A survivor needs more: a test
 * it never met may kill it, so every test selected now must have judged it.
 * @param {{state: string, tests: [string, string][]}|undefined} known The verdict, with each test's state.
 * @param {string[]} tests The test files selected now.
 * @param {(file: string) => string} hashOf The state of a test file now.
 * @param {(file: string) => string|undefined} [killStateOf] The narrower state a failure of
 *   its tests depends on, for a lane that tells it.
 */
function holds(known, tests, hashOf, killStateOf = () => undefined) {
	const dead = DEAD.includes(known?.state);
	const same = ([file, hash]) => hashOf(file) === hash || (dead && killStateOf(file) === hash);
	if (!known || !known.tests.every(same)) return false;
	const judges = new Set(known.tests.map(([file]) => file));
	return known.state !== 'survived' || tests.every((file) => judges.has(file));
}

/**
 * Whether a kept kill was never confirmed: it names no test, and its judges are not
 * the one file in its narrow state that the batches, which replay a kill, keep.
 */
function unconfirmed({ state, tests, killer }, killStateOf) {
	if (!DEAD.includes(state) || killer) return false;
	return tests.length !== 1 || killStateOf(tests[0][0]) !== tests[0][1];
}

/**
 * Whether a kept kill no second run confirmed is in doubt: a time limit gave it, or a
 * test named as one that also fails on unchanged code.
 * @param {Set<string>} unsteady Those tests, by file or by check name.
 */
function doubtful({ state, tests, confirmed }, unsteady) {
	if (!DEAD.includes(state) || confirmed) return false;
	// A Go test is named by its file, then its own name.
	return state === 'timeout' || tests.some(([test]) => unsteady.has(test.split('#')[0]));
}

/** What names the verdict of a mutant in the cache of its configuration. */
const identify = (name, { file, hash, start, end, replacement }) =>
	`${name}:${file}:${hash}:${start}:${end}:${replacement}`;

/** Whether a lane keeps no kill a second run did not confirm. */
const confirms = (lane) => Boolean(lane.confirmations || lane.proveKill);

/** Whether a kept kill was believed before its lane confirmed each: a lane that proves them always replayed a time limit. */
const isAlleged = (lane, { state, confirmed }) =>
	confirms(lane) && !confirmed && (lane.confirmations ? DEAD : ['killed']).includes(state);

/**
 * Whether a kept survivor may never have met some of the tests it names: a lane that runs
 * several at once left out, until it marked its survivors, those behind one red by itself.
 */
const isUnsure = (lane, { state, confirmed }) =>
	Boolean(lane.inRuns) && state === 'survived' && !confirmed;

/** Whether a verdict is kept with a mark: a kill that was confirmed, a survivor that met every test. */
const isMarked = (lane, state) =>
	confirms(lane) && (DEAD.includes(state) || (state === 'survived' && Boolean(lane.inRuns)));

/**
 * Reuses the verdicts still valid and returns the mutants left to run.
 * @param {boolean} [rejudgeUnnamed] Whether a kept kill never confirmed is run
 *   again, in a lane whose kills name their test.
 * @param {Set<string>} [unsteady] The tests whose kept kills are run again, with those of
 *   a time limit, in a lane that confirms its kills.
 * @param {KeptKills} [kept] Counts the kills an earlier run kept, and those that hold.
 * @param {boolean} [rejudgeSurvivors] Whether the kept survivors that are unsure are run again.
 */
function pending(
	name,
	lane,
	mutants,
	cache,
	rejudgeUnnamed = false,
	unsteady = null,
	kept = new KeptKills(),
	rejudgeSurvivors = false
) {
	const todo = [];
	const unnamed = rejudgeUnnamed && lane.namesKillers;
	const unproven = unsteady && lane.confirmations;
	/** Whether the run was asked to judge a kept verdict again. */
	const asked = (known, killStateOf) =>
		(unnamed && unconfirmed(known, killStateOf)) ||
		(unproven && doubtful(known, unsteady)) ||
		(rejudgeSurvivors && isUnsure(lane, known));
	for (const mutant of mutants) {
		const settled = mutant.settled || DEAD.includes(mutant.state);
		if (!mutant.lanes.includes(name) || settled) continue;
		const tests = lane.select(mutant.paths, mutant);
		const id = identify(name, mutant);
		const known = cache.get(id);
		const killStateOf = lane.killStateOf ? (file) => lane.killStateOf(file) : () => undefined;
		const again = known && asked(known, killStateOf);
		const lasts = holds(known, tests, (file) => lane.hashOf(file), killStateOf);
		kept.count(known, lasts);
		if (!again && lasts)
			Object.assign(mutant, {
				state: known.state,
				tests,
				kept: true,
				killer: known.killer,
				alleged: isAlleged(lane, known),
				unsure: isUnsure(lane, known)
			});
		else if (tests.length > 0) todo.push({ mutant, tests, id });
		else mutant.state = mutant.state || 'uncovered';
	}
	return todo;
}

/**
 * Lists the files whose mutants met the time budget of a run: each needs a near,
 * quick test that kills them.
 * @param {{file: string, capped: boolean, left: number}[]} mutants Those not judged.
 * @returns {string[]} The lines, none without such a mutant.
 */
function cappedByFile(mutants) {
	const files = new Map();
	for (const { file, left } of mutants.filter(({ capped }) => capped))
		files.set(file, [...(files.get(file) || []), left]);
	const rows = [...files].sort(([, left], [, right]) => right.length - left.length);
	if (rows.length === 0) return [];
	return [
		'Not judged within the time budget of a mutant, by file:',
		...rows.map(
			([file, left]) =>
				`  ${left.length} mutant(s), up to ${Math.max(...left)} tests not run: ${file}`
		)
	];
}

/** Counts the kept survivors that may never have met every test they name. */
function sayUnsure(name, mutants) {
	const { length } = mutants.filter(({ lanes, unsure }) => unsure && lanes.includes(name));
	if (length > 0)
		console.log(
			`  ${name}: ${length} kept survivor(s), listed equivalents included, may not have met every ` +
				'test: --rejudge-survivors judges them again'
		);
}

module.exports = {
	cappedByFile,
	confirms,
	DEAD,
	holds,
	identify,
	isMarked,
	OTHER_SYSTEM,
	pending,
	sayUnsure
};
