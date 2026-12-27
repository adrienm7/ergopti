// tools/test/mutation/tools/mutation-verdicts/equivalents.test.js

/**
 * ==============================================================================
 * MODULE: Listed Equivalent Mutants
 * DESCRIPTION:
 * An entry names one mutant only when file, line text, original and replacement
 * all agree; a stale entry is returned, and one out of time proves nothing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import equivalents from '../../../../mutation/equivalents.cjs';

const { acceptEquivalents, judgeBroadEntry, leaveOutEquivalents, nameEquivalents, NOT_RERUN } =
	equivalents;

const mutant = (more = {}) => ({
	file: 'a.lua',
	text: 'x = f(1, 1)',
	original: '1',
	replacement: '2',
	...more
});
const entry = (more = {}) => ({
	file: 'a.lua',
	source: 'x = f(1, 1)',
	original: '1',
	replacement: '2',
	...more
});
const OPEN = ['survived', 'uncovered', 'not judged'];

test('mutants looking alike are numbered from 1, a mutant alone is not', () => {
	const mutants = [mutant(), mutant(), mutant({ text: 'other' })];
	nameEquivalents(mutants, []);
	assert.deepEqual(
		mutants.map((each) => each.occurrence),
		[1, 2, undefined]
	);
	assert.deepEqual(
		mutants.map((each) => each.entries),
		[[], [], []]
	);
});

test('an entry differing in any of its four fields names nothing', () => {
	for (const changed of [
		{ file: 'b.lua' },
		{ source: 'x = f(1, 2)' },
		{ original: '3' },
		{ replacement: '3' }
	]) {
		const mutants = [mutant()];
		nameEquivalents(mutants, [entry(changed)]);
		assert.deepEqual(mutants[0].entries, [], JSON.stringify(changed));
	}
});

test('the fields are compared apart, not joined into one text', () => {
	const mutants = [mutant({ original: 'ab', replacement: 'c' })];
	nameEquivalents(mutants, [entry({ original: 'a', replacement: 'bc' })]);
	assert.deepEqual(mutants[0].entries, []);
});

test('the line of an entry is the trimmed line of the mutant, not its whole file', () => {
	const mutants = [mutant({ source: 'the whole file', text: 'x = f(1, 1)' })];
	nameEquivalents(mutants, [entry()]);
	assert.equal(mutants[0].entries.length, 1);
});

test('an entry without a place names every mutant alike, none of them for sure', () => {
	const mutants = [mutant(), mutant()];
	const wide = entry();
	nameEquivalents(mutants, [wide]);
	assert.deepEqual(
		mutants.map((each) => each.entries),
		[[wide], [wide]]
	);
	assert.deepEqual(
		mutants.map((each) => each.sure),
		[false, false]
	);
});

test('a place names that one mutant, counted from 1, and none past the end', () => {
	const mutants = [mutant(), mutant(), mutant()];
	const second = entry({ occurrence: 2 });
	const lost = entry({ occurrence: 4 });
	nameEquivalents(mutants, [second, lost]);
	assert.deepEqual(
		mutants.map((each) => each.entries),
		[[], [second], []]
	);
	assert.equal(mutants[1].sure, true);
});

test('only a mutant one entry names for sure is left out of the run', () => {
	const alone = mutant({ text: 'alone' });
	const twins = [mutant(), mutant()];
	const doubled = mutant({ text: 'doubled' });
	const free = mutant({ text: 'free' });
	nameEquivalents(
		[alone, ...twins, doubled, free],
		[
			entry({ source: 'alone' }),
			entry(),
			entry({ source: 'doubled' }),
			entry({ source: 'doubled' })
		]
	);
	leaveOutEquivalents([alone, ...twins, doubled, free]);
	assert.equal(alone.state, NOT_RERUN);
	assert.equal(alone.settled, true);
	for (const other of [...twins, doubled, free]) {
		assert.equal(other.state, undefined, other.text);
		assert.equal(other.settled, undefined, other.text);
	}
});

test('a survivor its entry names becomes equivalent, and the entry is used', () => {
	for (const state of OPEN) {
		const subject = mutant({ state });
		const named = entry();
		nameEquivalents([subject], [named]);
		assert.deepEqual(acceptEquivalents([subject], [named], OPEN), [], state);
		assert.equal(subject.state, 'equivalent', state);
	}
});

test('a mutant left out keeps its state and uses its entry', () => {
	const subject = mutant();
	const named = entry();
	nameEquivalents([subject], [named]);
	leaveOutEquivalents([subject]);
	assert.deepEqual(acceptEquivalents([subject], [named], OPEN), []);
	assert.equal(subject.state, NOT_RERUN);
});

test('an entry whose mutant a test kills, or that names none, is stale', () => {
	const dead = mutant({ state: 'killed' });
	const invalid = mutant({ text: 'other', state: 'invalid' });
	const entries = [entry(), entry({ source: 'other' }), entry({ source: 'nowhere' })];
	nameEquivalents([dead, invalid], entries);
	assert.deepEqual(acceptEquivalents([dead, invalid], entries, OPEN), entries);
	assert.equal(dead.state, 'killed');
	assert.equal(invalid.state, 'invalid');
});

test('a survivor no entry names stays a survivor', () => {
	const subject = mutant({ state: 'survived' });
	nameEquivalents([subject], []);
	assert.deepEqual(acceptEquivalents([subject], [], OPEN), []);
	assert.equal(subject.state, 'survived');
});

test('a mutant the time budget cut short stays not judged, its entry is not stale', () => {
	const subject = mutant({ state: 'not judged', capped: true });
	const named = entry();
	nameEquivalents([subject], [named]);
	assert.deepEqual(acceptEquivalents([subject], [named], OPEN), []);
	assert.equal(subject.state, 'not judged');
});

test('a broad entry whose look-alikes survive or do not compile is accepted', () => {
	// A mutant that does not compile is no test's verdict: it must not hold the
	// entry back as « not judged », and the verdict is the word the report reads.
	const mutants = [mutant({ state: 'survived' }), mutant({ state: 'invalid' })];
	const judged = judgeBroadEntry({ entry: entry(), mutants });
	assert.equal(judged.verdict, 'accepted');
	assert.deepEqual(judged.unjudged, []);
	assert.deepEqual(judged.survived, [mutants[0]]);
});

test('the state of a mutant left out says so in the counts of a run', () => {
	assert.equal(NOT_RERUN, 'equivalent, not re-run');
});
