// tools/test/test-mutation-shortcut-sequences-core.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Core, Refusals And Clashes
 * DESCRIPTION:
 * Asks the page's trigger grammar and conflict check for each refusal by name,
 * and the check for which scopes of two bindings can meet.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { CORE_FILES, sandboxOf, plain } = require('./support/shortcut-sequences-page.cjs');

const Core = sandboxOf(CORE_FILES).ShortcutSequences;

const refusalOf = (value) => plain(value).refusal;

test('the core refuses to load without its generated data', () => {
	assert.throws(
		() => sandboxOf([CORE_FILES[1]]),
		/shortcut sequences: load the generated sequence data first/
	);
});

test('a slot id names what is wrong with it', () => {
	const cases = [
		['', 'not a string'],
		[5, 'not a string'],
		[null, 'not a string'],
		['primary__k', 'empty token'],
		['_primary_k', 'empty token'],
		['primary_k_', 'empty token'],
		['hyper_k', 'unknown role hyper'],
		['shift_primary_k', 'role out of order or repeated: primary'],
		['primary_primary_k', 'role out of order or repeated: primary'],
		['primary_shift', 'no key after the roles'],
		['mutated', 'no modifier: a bare key is never a shortcut slot']
	];
	for (const [slot, refusal] of cases)
		assert.equal(refusalOf(Core.parseSlot(slot)), refusal, String(slot));
	assert.deepEqual(plain(Core.parseSlot('primary_shift_k')), {
		roles: ['primary', 'shift'],
		key: 'k'
	});
});

test('a step is a leader, a modifier, a key or a slot, or says why not', () => {
	assert.equal(refusalOf(Core.parseStep('')), 'empty step');
	assert.equal(refusalOf(Core.parseStep(undefined)), 'empty step');
	assert.equal(refusalOf(Core.parseStep('escape')), 'the cancel key is never a step');
	assert.equal(refusalOf(Core.parseStep('hyper_k')), 'unknown step hyper_k: unknown role hyper');
	assert.equal(refusalOf(Core.parseStep('primary_f9')), 'unknown key f9');
	assert.deepEqual(plain(Core.parseStep('alt_w')), {
		kind: 'slot',
		step: 'alt_w',
		roles: ['alt'],
		key: 'w'
	});
});

test('a trigger names what is wrong with it', () => {
	const cases = [
		['', 'not a string'],
		[7, 'not a string'],
		['tap6-primary_k', 'a key counts up to 5 taps'],
		['triple-primary_k', 'unknown kind triple'],
		['xyz9-primary_k', 'unknown kind xyz9'],
		['double-primary_k-w', 'a repeated tap has exactly one step'],
		['seq-primary_k', 'a sequence has 2 to 4 steps'],
		['seq-primary_k-a-b-c-d', 'a sequence has 2 to 4 steps'],
		['release-left_ctrl', 'two keys are released together'],
		['release-left_ctrl-left_shift-right_shift', 'two keys are released together'],
		['release-left_alt-left_shift', 'unknown released key left_alt'],
		['release-left_ctrl-tab', 'unknown released key tab'],
		['release-left_shift-left_ctrl', 'released keys out of order or repeated'],
		['release-left_ctrl-left_ctrl', 'released keys out of order or repeated']
	];
	for (const [trigger, refusal] of cases)
		assert.equal(refusalOf(Core.parse(trigger)), refusal, String(trigger));
});

test('too many taps is asked of tap triggers only', () => {
	assert.equal(Core.tooManyTaps('tap6-primary_k'), true);
	assert.equal(Core.tooManyTaps('tap5-primary_k'), false);
	assert.equal(Core.tooManyTaps('xyz9-primary_k'), false);
});

test('a trigger is built only of a known kind and a list of steps', () => {
	assert.equal(Core.id('chord', ['primary_k']), null);
	assert.equal(Core.id('sequence', new Set(['primary_k', 's'])), null);
	assert.equal(Core.id('sequence', ['primary_k', 's']), 'seq-primary_k-s');
	assert.equal(Core.id('taps', ['shift'], 6), null);
});

test('the leader is a shortcut or a lone modifier, or says why not', () => {
	for (const value of [undefined, null, ''])
		assert.deepEqual(plain(Core.leader(value)), { leader: null });
	assert.equal(refusalOf(Core.leader('a')), 'the leader is a shortcut or a lone modifier, not key');
	assert.equal(refusalOf(Core.leader('hyper_k')), 'unknown step hyper_k: unknown role hyper');
	assert.deepEqual(plain(Core.leader('shift')), { leader: 'shift' });
});

const one = (changes) => ({ trigger: 'double-primary_k', action: 'a', ...changes });
/** The kinds of problem a list of bindings has. */
const kinds = (bindings, opts) => plain(Core.check(bindings, opts).problems).map((p) => p.kind);

test('a scope must name a known mode and, unless everywhere, an application', () => {
	const wrong = [
		{ mode: 'only' },
		{ mode: 'except', apps: [] },
		{ mode: 'only', apps: [''] },
		{ mode: 'only', apps: [5] },
		{ mode: 'some', apps: ['a'] },
		'only'
	];
	for (const scope of wrong)
		assert.deepEqual(kinds([one({ scope })]), ['invalid_scope'], JSON.stringify(scope));
	for (const scope of [null, undefined, { mode: 'all' }, { mode: 'only', apps: ['mutated'] }])
		assert.deepEqual(kinds([one({ scope })]), [], JSON.stringify(scope));
});

test('everywhere keeps no list of applications', () => {
	const [accepted] = Core.check([one({ scope: { mode: 'all', apps: ['code'] } })]).accepted;
	assert.equal(accepted.scope.apps.size, 0);
	assert.equal(accepted.scope.mode, 'all');
	const [listed] = Core.check([one({ scope: { mode: 'only', apps: ['Code'] } })]).accepted;
	assert.deepEqual([...listed.scope.apps], ['code']);
});

test('a scope holds for an application', () => {
	const only = { mode: 'only', apps: new Set(['code']) };
	const except = { mode: 'except', apps: new Set(['code']) };
	assert.equal(Core.inScope(only, 'code'), true);
	assert.equal(Core.inScope(only, 'vim'), false);
	assert.equal(Core.inScope(only, undefined), false);
	assert.equal(Core.inScope(except, 'code'), false);
	assert.equal(Core.inScope(except, 'vim'), true);
	assert.equal(Core.inScope(except, null), true);
	assert.equal(Core.inScope({ mode: 'all', apps: new Set(['code']) }, 'code'), true);
});

test('two bindings clash only where their scopes can meet', () => {
	const scope = (mode, ...apps) => ({ mode, apps });
	const meet = (a, b) => kinds([one({ scope: a }), one({ scope: b })]).length === 1;
	const all = { mode: 'all' };
	const cases = [
		[all, scope('only', 'a'), true],
		[scope('only', 'a'), all, true],
		[scope('except', 'a'), all, true],
		[scope('except', 'a'), scope('except', 'a'), true],
		[scope('only', 'a', 'b'), scope('only', 'b'), true],
		[scope('only', 'a'), scope('only', 'b'), false],
		[scope('only', 'a'), scope('except', 'a'), false],
		[scope('except', 'a'), scope('only', 'a'), false],
		[scope('only', 'a', 'b'), scope('except', 'a'), true],
		[scope('except', 'a'), scope('only', 'a', 'b'), true]
	];
	for (const [a, b, expected] of cases) assert.equal(meet(a, b), expected, JSON.stringify([a, b]));
});

test('taps of another count or key do not clash, a shorter sequence does', () => {
	const two = (first, second) => kinds([one({ trigger: first }), one({ trigger: second })]);
	assert.deepEqual(two('double-primary_k', 'tap3-primary_k'), []);
	assert.deepEqual(two('double-primary_k', 'double-primary_j'), []);
	assert.deepEqual(two('seq-primary_k-w', 'seq-primary_k-v'), []);
	assert.deepEqual(two('seq-primary_k-w', 'seq-primary_k-w'), ['duplicate']);
	assert.deepEqual(two('seq-primary_k-w-v', 'seq-primary_k-w'), ['prefix']);
	assert.deepEqual(two('double-primary_k', 'seq-primary_k-w'), ['double_vs_sequence']);
	assert.deepEqual(two('double-primary_k', 'seq-primary_j-w'), []);
});

test('a binding needs an action, and keeps its swallow only when asked', () => {
	assert.deepEqual(kinds([one({ action: '' })]), ['invalid']);
	assert.deepEqual(kinds([one({ action: 3 })]), ['invalid']);
	const swallow = (value) => Core.check([one({ swallow: value })]).accepted[0].swallow;
	assert.equal(swallow(true), true);
	assert.equal(swallow('yes'), false);
});

test('the check refuses a leader or a driver it does not know', () => {
	assert.throws(
		() => Core.check([], { leader: 'a' }),
		/^Error: sequences: invalid leader a: the leader is a shortcut or a lone modifier, not key$/
	);
	assert.throws(
		() => Core.check([one({})], { driver: 'beos' }),
		/^Error: sequences: unknown driver beos$/
	);
});
