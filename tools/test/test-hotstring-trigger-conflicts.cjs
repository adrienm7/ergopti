// tools/test/test-hotstring-trigger-conflicts.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Trigger Conflicts
 * DESCRIPTION:
 * Pins _shared/ui/hotstring_trigger_conflicts.js, which tells the personal hotstring
 * editor whether a trigger is free, taken or shadowed, lists the entries of a
 * library that can never fire and proposes free triggers. Before it, the
 * editor only warned about an exact duplicate when saving: a ",d" expanding at
 * once silently made ",date" unreachable.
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
const sameLoss = (actual, kind, by) => {
	assert.equal(actual.kind, kind);
	assert.equal(actual.by, by);
};

// The original case: ",d" expanding at once shadows ",date".
{
	const short = entry(',d', auto);
	const verdict = C.analyse(entry(',date'), [short], OPTIONS);
	assert.equal(verdict.verdict, C.VERDICT.shadowed);
	sameList(verdict.shadowedBy, [short]);
	// And the other way: typing ",d" tells the user it hides ",date".
	const long = entry(',date');
	sameList(C.analyse(entry(',d', auto), [long], OPTIONS).shadows, [long]);
}

// A ",d" waiting for an end character does not shadow ",date".
assert.equal(C.analyse(entry(',date'), [entry(',d')], OPTIONS).verdict, C.VERDICT.free);

// It does when the longer trigger contains that end character after it.
assert.equal(C.analyse(entry('ab.cd'), [entry('ab')], OPTIONS).verdict, C.VERDICT.shadowed);

// An « at once » suffix shadows a trigger that waits for an end character,
// but not an « at once » one, which fires on the same key.
assert.equal(C.analyse(entry('btw'), [entry('tw', auto)], OPTIONS).verdict, C.VERDICT.shadowed);
assert.equal(C.analyse(entry('btw', auto), [entry('tw', auto)], OPTIONS).verdict, C.VERDICT.free);

// A word entry fires only at a word start: "tw" (word) does not cut "btw".
assert.equal(
	C.analyse(entry('btwx'), [entry('tw', { auto_expand: true, is_word: true })], OPTIONS).verdict,
	C.VERDICT.free
);
// After a non-letter inside the trigger it may.
assert.equal(
	C.analyse(entry('@twx'), [entry('tw', { auto_expand: true, is_word: true })], OPTIONS).verdict,
	C.VERDICT.shadowed
);

// Taken: same trigger, case folded unless both entries keep the case.
assert.equal(C.analyse(entry('Adr'), [entry('adr')], OPTIONS).verdict, C.VERDICT.taken);
assert.equal(
	C.analyse(
		entry('Adr', { is_case_sensitive: true }),
		[entry('adr', { is_case_sensitive: true })],
		OPTIONS
	).verdict,
	C.VERDICT.free
);
// A case-sensitive « at once » entry only fires on its exact case.
assert.equal(
	C.analyse(entry('ABC'), [entry('ab', { auto_expand: true, is_case_sensitive: true })], OPTIONS)
		.verdict,
	C.VERDICT.free
);

// Code points: « é★ » is two characters, not three units.
assert.equal(C.analyse(entry('é★x'), [entry('é★', auto)], OPTIONS).verdict, C.VERDICT.shadowed);

// The candidate itself and entries without a trigger are ignored.
{
	const self = entry('abc');
	assert.equal(C.analyse(self, [self, entry(''), null], OPTIONS).verdict, C.VERDICT.free);
}

// Losses: the second duplicate and the shadowed entry, never the winner.
{
	const first = entry('adr');
	const second = entry('adr');
	const winner = entry(',d', auto);
	const hidden = entry(',date');
	const fine = entry('xyz');
	const lost = C.losses([first, second, winner, hidden, fine], OPTIONS);
	assert.equal(lost.size, 2);
	sameLoss(lost.get(second), C.VERDICT.taken, first);
	sameLoss(lost.get(hidden), C.VERDICT.shadowed, winner);
	assert.ok(!lost.has(first) && !lost.has(winner) && !lost.has(fine));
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

// The end characters are required: nothing is guessed.
assert.throws(() => C.analyse(entry('a'), [], {}), /terminators/);

console.log('hotstring conflicts: ok');
