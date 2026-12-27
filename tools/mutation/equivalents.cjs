// tools/mutation/equivalents.cjs

/**
 * ==============================================================================
 * MODULE: Listed Equivalent Mutants
 * DESCRIPTION:
 * Matches the mutants of a run with the entries of its configuration that name
 * them equivalent.
 *
 * FEATURES & RATIONALE:
 * 1. An equivalent mutant is the dearest one: no test kills it, so it meets every
 *    test that enters its code. A run therefore leaves out the ones it can name
 *    without a doubt, says how many, and is not the module's final run.
 * 2. Several mutants can look alike: the same change on the same line, or on two
 *    lines of one text. An entry without « occurrence » names them all, so they
 *    all run, in a measure as in a check of the list.
 * 3. Such a broad entry says that none of them can be killed, and is held to it:
 *    - accepted when every one of them survives;
 *    - refused as soon as a test kills one, and then covers none of them: the
 *      survivors stay survivors until each is named by « occurrence ». A kill is
 *      a fact in any run, partial ones included;
 *    - unproven when none is killed but one was not judged (--sample, --shard,
 *      --budget, --mutant-budget, another host). Its survivors are neither
 *      equivalent nor survivors: they are left out, so the run cannot pass.
 *    A verdict kept from an earlier run counts as judged, and a mutant that does
 *    not load counts neither way.
 * 4. A run that checks the list judges them all: an entry whose mutant a test now
 *    kills is stale.
 * The rules are the same in every language: they read only the states the lanes
 * give.
 * ==============================================================================
 */

'use strict';

const { DEAD } = require('./verdicts.cjs');

const NOT_RERUN = 'equivalent, not re-run';
const UNPROVEN = 'equivalent, unproven';
const SURVIVES = ['survived', 'uncovered'];
/** For each mutant, those that look like it, the ones a run leaves out included. */
const alikeOf = new WeakMap();

/** What an entry and a mutant are compared by, without the place among those alike. */
const lookOf = ({ file, source, original, replacement }) =>
	[file, source, original, replacement].join('\0');

/**
 * Numbers the mutants that look alike, and says which entries name each one.
 * @param {object[]} mutants Every mutant of the files chosen, in the order of their text.
 * @param {object[]} equivalents The entries; « occurrence » counts from 1.
 * @returns {{entry: object, mutants: object[]}[]} The broad entries: those naming several.
 */
function nameEquivalents(mutants, equivalents) {
	const alike = new Map();
	for (const mutant of mutants) {
		const look = lookOf({ ...mutant, source: mutant.text });
		if (!alike.has(look)) alike.set(look, []);
		alike.get(look).push(mutant);
	}
	for (const list of alike.values())
		list.forEach((mutant, index) => {
			mutant.entries = [];
			alikeOf.set(mutant, list);
			if (list.length > 1) mutant.occurrence = index + 1;
		});
	const broad = [];
	for (const entry of equivalents) {
		const list = alike.get(lookOf(entry)) || [];
		if (entry.occurrence === undefined && list.length > 1) broad.push({ entry, mutants: list });
		const named = entry.occurrence === undefined ? list : list.slice(entry.occurrence - 1)[0];
		for (const mutant of [named || []].flat()) {
			mutant.entries.push(entry);
			mutant.sure = [named].flat().length === 1;
		}
	}
	return broad;
}

/**
 * Says whether the mutants a broad entry names bear it out. Read it before
 * acceptEquivalents(), which renames the states of the survivors.
 * @param {{entry: object, mutants: object[]}} named A broad entry of nameEquivalents().
 * @returns {{entry: object, verdict: 'accepted'|'refused'|'unproven', killed: object[],
 *   survived: object[], unjudged: object[]}}
 */
function judgeBroadEntry({ entry, mutants }) {
	const killed = mutants.filter(({ state }) => DEAD.includes(state));
	const survived = mutants.filter(({ state }) => SURVIVES.includes(state));
	const unjudged = mutants.filter(
		(mutant) => mutant.state !== 'invalid' && !killed.includes(mutant) && !survived.includes(mutant)
	);
	const verdict = killed.length ? 'refused' : unjudged.length ? 'unproven' : 'accepted';
	return { entry, verdict, killed, survived, unjudged };
}

/** Settles the mutants one entry names without a doubt, so that no lane runs them. */
function leaveOutEquivalents(mutants) {
	for (const mutant of mutants)
		if (mutant.entries.length === 1 && mutant.sure)
			Object.assign(mutant, { state: NOT_RERUN, settled: true });
}

/**
 * Takes the listed equivalents out of the survivors. One the time budget of a mutant
 * cut short stays « not judged », and its entry is not stale for all that.
 * @param {object[]} mutants The judged mutants, as nameEquivalents() named them.
 * @param {object[]} equivalents The entries.
 * @param {string[]} open The states of a mutant no test killed.
 * @returns {object[]} The entries that name none of them: they are stale. A refused
 *   broad entry is not among them: judgeBroadEntry() says what to do with it.
 */
function acceptEquivalents(mutants, equivalents, open) {
	// Every verdict is read before any survivor is renamed.
	const verdicts = new Map();
	for (const mutant of mutants)
		for (const entry of mutant.entries) {
			const alike = alikeOf.get(mutant);
			if (entry.occurrence === undefined && alike.length > 1 && !verdicts.has(entry))
				verdicts.set(entry, judgeBroadEntry({ entry, mutants: alike }).verdict);
		}
	const used = new Set();
	for (const mutant of mutants) {
		if (mutant.state !== NOT_RERUN && !open.includes(mutant.state)) continue;
		if (mutant.entries.length === 0) continue;
		mutant.entries.forEach((entry) => used.add(entry));
		// Out of time, it never met the tests that could prove its entry wrong.
		if (mutant.state === NOT_RERUN || mutant.capped) continue;
		const says = mutant.entries.map((entry) => verdicts.get(entry) || 'accepted');
		if (says.includes('accepted')) mutant.state = 'equivalent';
		else if (says.includes('unproven') && SURVIVES.includes(mutant.state)) mutant.state = UNPROVEN;
	}
	return equivalents.filter((entry) => !used.has(entry) && verdicts.get(entry) !== 'refused');
}

module.exports = {
	acceptEquivalents,
	judgeBroadEntry,
	leaveOutEquivalents,
	nameEquivalents,
	NOT_RERUN,
	UNPROVEN
};
