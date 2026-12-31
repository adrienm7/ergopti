// tools/test/test-hotstring-trigger-conflicts.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Trigger Conflicts
 * DESCRIPTION:
 * Pins common/ui/hotstring_trigger_conflicts.js, which tells the personal hotstring
 * editor whether a trigger is free or taken and which entries share its letters,
 * lists the entries of a library that can never fire and proposes free triggers.
 * A ",d" expanding at once appears first in ",date", which then replaces it on
 * every OS (maintainer decision 2026-12-24): neither is lost.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const vm = require('node:vm');

const { shared } = require('../lib/paths.cjs');

const UI = shared('ui');
// The page scripts, run as the page runs them: classic scripts in one global.
const context = vm.createContext({});
const load = (file) => vm.runInContext(fs.readFileSync(path.join(UI, file), 'utf8'), context);
load('hotstring_trigger_conflicts.js');
load('_generated/terminators.js');
vm.runInContext(
	'this.C = HOTSTRING_TRIGGER_CONFLICTS; this.chars = DEFAULT_TERMINATOR_CHARS;',
	context
);
const C = context.C;
const OPTIONS = { terminators: Array.from(context.chars) };
assert.ok(OPTIONS.terminators.includes(' '), 'space ends a word by default');
assert.ok(!OPTIONS.terminators.includes('★'), 'the magic key is the page’s own');

const entry = (trigger, flags = {}) => Object.assign({ trigger }, flags);
const auto = { auto_expand: true };
// The module's arrays and objects come from the page realm: compare members.
const sameList = (actual, expected) => {
	assert.equal(actual.length, expected.length);
	expected.forEach((item, i) => assert.equal(actual[i], item));
};

const isOver = (candidate, other) =>
	sameList(C.analyse(candidate, [other], OPTIONS).shorter, [other]);
const isApart = (candidate, other) => {
	const { shorter, longer, taken } = C.analyse(candidate, [other], OPTIONS);
	assert.equal(shorter.length + longer.length + taken.length, 0);
};

// The original case: ",d" expanding at once appears first in ",date".
{
	const short = entry(',d', auto);
	const verdict = C.analyse(entry(',date'), [short], OPTIONS);
	assert.equal(verdict.verdict, C.VERDICT.free, 'it still fires');
	sameList(verdict.shorter, [short]);
	// And the other way: typing ",d" tells the user that ",date" replaces it.
	const long = entry(',date');
	sameList(C.analyse(entry(',d', auto), [long], OPTIONS).longer, [long]);
}

// A ",d" waiting for an end character never appears in ",date".
isApart(entry(',date'), entry(',d'));

// It does when the longer trigger contains that end character after it.
isOver(entry('ab.cd'), entry('ab'));

// An « at once » suffix appears in a trigger that waits for an end character,
// but not an « at once » one, which fires on the same key.
isOver(entry('btw'), entry('tw', auto));
isApart(entry('btw', auto), entry('tw', auto));

// A word entry fires only at a word start: "tw" (word) does not cut "btw".
isApart(entry('btwx'), entry('tw', { auto_expand: true, is_word: true }));
// After a sign that opens a word it may; « @ » opens none, as in the engines.
isOver(entry(',twx'), entry('tw', { auto_expand: true, is_word: true }));
isApart(entry('@twx'), entry('tw', { auto_expand: true, is_word: true }));

// Taken: same trigger, case folded unless both entries keep the case.
assert.equal(C.analyse(entry('Adr'), [entry('adr')], OPTIONS).verdict, C.VERDICT.taken);
assert.equal(
	C.analyse(
		entry('Adr', { is_case_sensitive_strict: true }),
		[entry('adr', { is_case_sensitive_strict: true })],
		OPTIONS
	).verdict,
	C.VERDICT.free
);
// A case-sensitive « at once » entry only fires on its exact case.
isApart(entry('ABC'), entry('ab', { auto_expand: true, is_case_sensitive_strict: true }));

// Code points: « é★ » is two characters, not three units.
isOver(entry('é★x'), entry('é★', auto));

// The candidate itself and entries without a trigger are ignored.
{
	const self = entry('abc');
	assert.equal(C.analyse(self, [self, entry(''), null], OPTIONS).verdict, C.VERDICT.free);
}

// Losses: the second duplicate, never the winner nor the two that share letters.
{
	const first = entry('adr');
	const second = entry('adr');
	const capital = entry('Adr');
	const short = entry(',d', auto);
	const long = entry(',date');
	const fine = entry('xyz');
	const lost = C.losses([first, second, capital, short, long, fine]);
	assert.equal(lost.size, 2);
	assert.equal(lost.get(second).by, first);
	assert.equal(lost.get(capital).by, first);
	// Two entries that both keep their case are two triggers.
	const strict = { is_case_sensitive_strict: true };
	assert.equal(C.losses([entry('adr', strict), entry('Adr', strict)]).size, 0);
}

// Suggestions: short, from the replacement, free ones first, magic key kept.
{
	const taken = entry('mc★');
	const list = C.suggest(
		'Merci cordialement',
		{},
		[taken],
		Object.assign({ suffix: '★' }, OPTIONS)
	);
	assert.ok(list.length > 0 && list.length <= 5);
	assert.ok(list.every((s) => s.trigger.endsWith('★')));
	assert.equal(list[0].verdict, C.VERDICT.free);
	assert.ok(!list.some((s) => s.trigger === 'mc★' && s.verdict === C.VERDICT.free));
	// With every short spelling taken, the taken ones still come back, rated.
	const all = C.suggest('ab', {}, [entry('ab')], OPTIONS);
	assert.equal(all.length, 1);
	assert.equal(all[0].verdict, C.VERDICT.taken);
	const accents = C.suggest('Évidemment', {}, [], OPTIONS).map((s) => s.trigger);
	assert.ok(accents.includes('ev'), 'accents are dropped: ' + accents.join(','));
	assert.equal(C.suggest('   ', {}, [], OPTIONS).length, 0);
}

// The answers the Android and iOS keyboards give, on the same cases and limits.
{
	const cases = JSON.parse(
		fs.readFileSync(shared('tests', 'corpus', 'hotstrings', 'trigger_advice.cases.json'), 'utf8')
	);
	const names = ['is_word', 'auto_expand', 'is_case_sensitive', 'is_case_sensitive_strict'];
	const at = ({ trigger, flags }) =>
		entry(trigger, Object.fromEntries(names.map((name, i) => [name, (flags & (1 << i)) !== 0])));
	const plain = (value) => JSON.parse(JSON.stringify(value));
	const options = { terminators: Array.from(cases.ends) };
	assert.deepEqual(plain(C.LIMITS), cases.limits);
	assert.ok(cases.analyses.length > 25 && cases.proposals.length > 10);
	for (const { id, candidate, others, ...expected } of cases.analyses) {
		const all = others.map(at);
		const said = C.analyse(at(candidate), all, options);
		for (const list of ['taken', 'shorter', 'longer'])
			assert.deepEqual(
				Array.from(said[list], (other) => all.indexOf(other)),
				expected[list] ?? [],
				`${id}: ${list}`
			);
	}
	for (const { id, output, suffix, flags, others, triggers } of cases.proposals) {
		const said = C.suggest(output, at({ flags }), others.map(at), { ...options, suffix });
		assert.deepEqual(
			plain(said).map(({ trigger, verdict }) => ({ trigger, free: verdict === C.VERDICT.free })),
			triggers,
			id
		);
	}
}

// The end characters are required: nothing is guessed.
assert.throws(() => C.analyse(entry('a'), [], {}), /terminators/);

console.log('hotstring conflicts: ok');
