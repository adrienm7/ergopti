// tools/test/test-mutation-template-parts-conflicts.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Trigger Conflicts Behavior
 * DESCRIPTION:
 * Which of two triggers hotstring_trigger_conflicts.js says appears first or
 * wins while one is typed, which entries of a library are lost, and which short
 * triggers it proposes for a replacement, in which order.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const { loadScript } = require('./lib/mutation-template-parts-load.cjs');

const CONFLICTS = loadScript('hotstring_trigger_conflicts.js', 'HOTSTRING_TRIGGER_CONFLICTS');
const { VERDICT, analyse, losses, suggest } = CONFLICTS;
const options = { terminators: [' ', '.', ','] };
assert.ok(
	Object.isFrozen(CONFLICTS) && Object.isFrozen(CONFLICTS.LIMITS) && Object.isFrozen(VERDICT)
);
assert.deepStrictEqual({ ...VERDICT }, { free: 'free', taken: 'taken' });

const at = (trigger, more = {}) => ({ trigger, ...more });
const auto = (trigger, more = {}) => at(trigger, { auto_expand: true, ...more });
const word = (trigger, more = {}) => auto(trigger, { is_word: true, ...more });

/** The list `other` lands in when `candidate` is typed. */
function relation(candidate, other) {
	const result = analyse(candidate, [other], options);
	const found = ['taken', 'shorter', 'longer'].filter((list) => result[list].length > 0);
	assert.strictEqual(result.verdict, found[0] === 'taken' ? 'taken' : 'free');
	for (const list of found) assert.strictEqual(result[list][0], other);
	assert.ok(found.length <= 1);
	return found[0] || 'none';
}

/** The same trigger, and the case mode that decides it. */
function same() {
	assert.strictEqual(relation(at('abc'), at('abc')), 'taken');
	assert.strictEqual(relation(at('ABC'), at('abc')), 'taken');
	assert.strictEqual(relation(at('Ab', { is_case_sensitive_strict: true }), at('ab')), 'taken');
	const kept = { is_case_sensitive: true };
	assert.strictEqual(relation(at('Ab', kept), at('ab', kept)), 'taken', 'any case fires it');
	assert.strictEqual(relation(at('ΟΔΟΣ'), at('οδοσ')), 'taken', 'as typed, one letter at a time');
	assert.strictEqual(relation(at('Ab'), at('ab', { is_case_sensitive_strict: true })), 'taken');
	assert.strictEqual(
		relation(
			at('Ab', { is_case_sensitive_strict: true }),
			at('ab', { is_case_sensitive_strict: true })
		),
		'none'
	);
	assert.strictEqual(
		relation(
			at('ab', { is_case_sensitive_strict: true }),
			at('ab', { is_case_sensitive_strict: true })
		),
		'taken'
	);
}

/** A shorter trigger that appears first, a longer one that replaces it. */
function firing() {
	assert.strictEqual(relation(auto(',date'), auto(',d')), 'shorter');
	assert.strictEqual(relation(auto(',d'), auto(',date')), 'longer');
	assert.strictEqual(relation(auto('ab'), auto('a')), 'shorter');
	assert.strictEqual(relation(auto('abcd'), auto('c')), 'shorter');
	assert.strictEqual(relation(auto('abc'), auto('bc')), 'none', 'an exact end is not before');
	assert.strictEqual(relation(at('abc'), auto('bc')), 'shorter');
	assert.strictEqual(relation(auto(',date'), auto(',x')), 'none');
	// Without « at once » a trigger only fires when an end character follows it.
	assert.strictEqual(relation(auto('abcd'), at('ab')), 'none');
	assert.strictEqual(relation(auto('ab.cd'), at('ab')), 'shorter');
	assert.strictEqual(relation(auto('a.z'), at('a')), 'shorter');
	assert.strictEqual(relation(at('ab.'), at('ab')), 'shorter');
	assert.strictEqual(relation(auto('ab.'), at('ab')), 'none');
	assert.strictEqual(relation(auto('abxcd'), at('ab')), 'none');
}

/** Word starts, case and characters of several code units. */
function boundaries() {
	assert.strictEqual(relation(auto('abcd'), word('bc')), 'none');
	assert.strictEqual(relation(auto('1bcd'), word('bc')), 'none');
	assert.strictEqual(relation(auto('ébcd'), word('bc')), 'none');
	for (const open of ['@', '_', '★', 'Z', '\u007f'])
		assert.strictEqual(
			relation(auto(open + 'bcd'), word('bc')),
			open === '\u007f' ? 'shorter' : 'none'
		);
	for (const open of [',', '’', '«', '\u202f'])
		assert.strictEqual(relation(auto(open + 'bcd'), word('bc')), 'shorter');
	assert.strictEqual(relation(auto('bcd'), word('bc')), 'shorter');
	assert.strictEqual(relation(auto('abcd'), word('bc', { is_word: false })), 'shorter');
	assert.strictEqual(relation(auto('ABcd'), auto('ab')), 'shorter');
	assert.strictEqual(
		relation(auto('ABcd'), auto('ab', { is_case_sensitive_strict: true })),
		'none'
	);
	assert.strictEqual(
		relation(auto('abcd'), auto('AB', { is_case_sensitive_strict: true })),
		'none'
	);
	assert.strictEqual(
		relation(auto('ABcd'), auto('AB', { is_case_sensitive_strict: true })),
		'shorter'
	);
	assert.strictEqual(relation(auto('★😀x'), auto('★😀')), 'shorter');
	assert.strictEqual(relation(auto('😀x'), word('x')), 'none', 'x only ends the candidate');
	assert.strictEqual(relation(auto('a😀bz'), auto('😀b')), 'shorter');
}

/** Every entry lands in one list, and unusable ones in none. */
function lists() {
	const candidate = auto(',date');
	const others = [
		candidate,
		null,
		{},
		at(''),
		at(5),
		auto(',d'),
		at(',DATE'),
		auto(',dates'),
		auto('zz')
	];
	const result = analyse(candidate, others, options);
	assert.deepStrictEqual(result, {
		verdict: 'taken',
		taken: [others[6]],
		shorter: [others[5]],
		longer: [others[7]]
	});
	const free = { verdict: 'free', taken: [], shorter: [], longer: [] };
	for (const empty of [at(''), {}, null, at(5)])
		assert.deepStrictEqual(analyse(empty, [at('a'), at('')], options), free);
	assert.deepStrictEqual(analyse(candidate, undefined, options), free);
	for (const bad of [undefined, {}, { terminators: [] }, { terminators: ' ' }]) {
		assert.throws(() => analyse(candidate, [], bad), /terminators must list/);
		assert.throws(() => suggest('', {}, [], bad), /terminators must list/);
	}
}

/** The later duplicates of a library are lost to the first. */
function lost() {
	assert.strictEqual(losses(undefined).size, 0);
	const first = at('AB', { is_case_sensitive_strict: true });
	const other = at('ab', { is_case_sensitive_strict: true });
	const later = at('Ab');
	const again = at('ab');
	const entries = [null, {}, first, other, later, again, at('abc'), at('a')];
	const result = losses(entries);
	assert.deepStrictEqual([...result.keys()], [later, again]);
	assert.strictEqual(result.get(later).by, first);
	assert.strictEqual(result.get(again).by, first, 'the first one in the file wins');
	const twin = at('ab', { is_case_sensitive_strict: true });
	assert.strictEqual(losses([first, other, twin]).get(twin).by, other);
}

const triggers = (output, flags = {}, others = [], more = {}) =>
	suggest(output, flags, others, { ...options, ...more });
const names = (...args) => triggers(...args).map((entry) => entry.trigger);

/** The short triggers built from the words of a replacement. */
function spellings() {
	assert.deepStrictEqual(triggers(''), []);
	assert.deepStrictEqual(triggers(undefined), []);
	assert.deepStrictEqual(triggers(' !? '), []);
	assert.deepStrictEqual(names('Hello World'), ['hw', 'hl', 'he', 'hll', 'hel']);
	// The first words only give the initials, and two words give one more.
	assert.deepStrictEqual(names('a b c d e'), ['ab', 'abcd']);
	assert.deepStrictEqual(names('Éléphant'), ['el', 'elp', 'ele', 'elph', 'elep']);
	assert.deepStrictEqual(names('n° 42'), ['n4', 'n42']);
	assert.deepStrictEqual(names('straße'), ['st', 'str', 'stra', 'strae']);
	assert.deepStrictEqual(names('e\u0301t\u0300'), ['et']);
	assert.deepStrictEqual(names('xy,zw'), ['xz', 'xy', 'xyzw']);
}

/** Free triggers come first, the taken ones after, five in all. */
function rating() {
	const busy = ['hw', 'hl', 'he', 'hll', 'hel'].map((trigger) => at(trigger));
	assert.deepStrictEqual(triggers('Hello World', {}, busy), [
		{ trigger: 'hell', verdict: 'free' },
		{ trigger: 'hewo', verdict: 'free' },
		{ trigger: 'hello', verdict: 'free' },
		{ trigger: 'hw', verdict: 'taken' },
		{ trigger: 'hl', verdict: 'taken' }
	]);
	assert.deepStrictEqual(names('abcdefgh', {}, [at('ab'), at('abc')]), [
		'abcd',
		'abcdf',
		'abcde',
		'ab',
		'abc'
	]);
	const starred = triggers('Hello World', {}, [at('hw★')], { suffix: '★' });
	assert.deepStrictEqual(
		starred.map((entry) => entry.trigger),
		['hl★', 'he★', 'hll★', 'hel★', 'hell★']
	);
	const flags = { is_case_sensitive_strict: true };
	const upper = [at('HW', { is_case_sensitive_strict: true })];
	assert.strictEqual(triggers('Hello World', flags, upper)[0].verdict, 'free');
	assert.strictEqual(triggers('Hello World', flags, upper)[0].trigger, 'hw');
	assert.strictEqual(names('Hello World', {}, upper)[0], 'hl');
	assert.deepStrictEqual(flags, { is_case_sensitive_strict: true });
}

same();
firing();
boundaries();
lists();
lost();
spellings();
rating();
console.log('trigger conflicts: firing order, losses and suggested triggers hold');
