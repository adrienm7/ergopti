// packages/features/ergotype-engine/tests/common/unit/session.mutation.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Session Mutation Tests
 * DESCRIPTION:
 * The session of session.js to the exact value: whole snapshots after each
 * scenario, both sides of the replacement delay, the exact characters each
 * equivalence accepts, and the state a refused call leaves untouched. The script
 * runs in Node's own context, where a mutation run can reach it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const FILE = path.join(__dirname, '../../../src/common/engine/session.js');
vm.runInThisContext(fs.readFileSync(FILE, 'utf8'), { filename: FILE });
const session = globalThis.TYPING_TRAINER_SESSION;

const DEFAULTS = {
	ignoreCase: false,
	ignoreAccents: false,
	nbspAsSpace: true,
	apostrophes: true
};

/** The snapshot of an exercise nobody has typed in, with some fields changed. */
function snapshotOf(text, changes) {
	return {
		mode: 'strict',
		text,
		done: 0,
		wrong: '',
		expected: Array.from(text)[0],
		finished: false,
		startedAt: null,
		endedAt: null,
		correct: 0,
		errors: 0,
		keystrokes: 0,
		errorsByChar: new Map(),
		...changes
	};
}

// ============================
// ======= 1/ Settings ========
// ============================

test('the modes, the settings and the replacement delay are the documented ones', () => {
	assert.deepStrictEqual(session.MODES, ['strict', 'insert']);
	assert.equal(session.DEFAULT_MODE, 'strict');
	assert.deepStrictEqual(session.EQUIVALENCES, DEFAULTS);
	assert.equal(session.REPLACE_MS, 60);
});

test('settings are filled with the defaults, which stay as they are', () => {
	assert.deepStrictEqual(session.equivalences(), DEFAULTS);
	assert.deepStrictEqual(session.equivalences({ ignoreCase: true, apostrophes: false }), {
		...DEFAULTS,
		ignoreCase: true,
		apostrophes: false
	});
	assert.deepStrictEqual(session.equivalences(null), DEFAULTS);
});

test('an unknown setting or one that is not a boolean throws', () => {
	for (const name of ['ignoreSpaces', 'toString'])
		assert.throws(() => session.equivalences({ [name]: true }), {
			message: `typing trainer: no equivalence ${name}`
		});
	assert.throws(() => session.equivalences({ ignoreCase: 1 }), {
		message: 'typing trainer: ignoreCase is not a boolean'
	});
});

const CASE = { ignoreCase: true };
const ACCENTS = { ignoreAccents: true };
for (const [expected, options, characters] of [
	['e', undefined, ['e']],
	['\u00a0', undefined, ['\u00a0', ' ']],
	['\u202f', undefined, ['\u202f', ' ']],
	['\u00a0', { nbspAsSpace: false }, ['\u00a0']],
	[' ', undefined, [' ']],
	["'", undefined, ["'", '\u2019']],
	['\u2019', undefined, ['\u2019', "'"]],
	['\u2019', { apostrophes: false }, ['\u2019']],
	['é', undefined, ['é']],
	['é', ACCENTS, ['é', 'e']],
	// Two marks on one letter, then a syllable of three letters, then a lone mark.
	['ế', ACCENTS, ['ế', 'e']],
	['한', ACCENTS, ['한']],
	['\u0301', ACCENTS, ['\u0301']],
	['a', CASE, ['a', 'A']],
	['A', CASE, ['A', 'a']],
	// The capital of ß is two letters: no key press types it.
	['ß', CASE, ['ß']],
	// The lowercase of İ is an i and a combining dot.
	['İ', CASE, ['İ']],
	['É', { ...CASE, ...ACCENTS }, ['É', 'E', 'é', 'e']]
])
	test(`${JSON.stringify(expected)} accepts ${JSON.stringify(characters)} with ${JSON.stringify(options)}`, () => {
		assert.deepStrictEqual(session.accepted(expected, options), characters);
	});

// ============================
// ======= 2/ Typing ==========
// ============================

test('an exercise needs a text and a known mode', () => {
	for (const text of ['', undefined, ['a']])
		assert.throws(() => session.create(text), { message: 'typing trainer: nothing to type' });
	assert.throws(() => session.create('a', { mode: 'soft' }), {
		message: 'typing trainer: no error mode soft'
	});
	assert.throws(() => session.create('a', { equivalences: { nope: true } }), {
		message: 'typing trainer: no equivalence nope'
	});
	assert.deepStrictEqual(session.create('ab').snapshot(), snapshotOf('ab'));
	assert.deepStrictEqual(session.create('ab', {}).snapshot(), snapshotOf('ab'));
	assert.deepStrictEqual(
		session.create('ab', { mode: 'insert' }).snapshot(),
		snapshotOf('ab', { mode: 'insert' })
	);
});

test('strict: a wrong key counts on the expected character and hides', () => {
	const run = session.create('a😀');
	assert.deepStrictEqual(run.type('x', 5), {
		accepted: false,
		expected: 'a',
		finished: false,
		serial: 1
	});
	run.type('y', 100);
	assert.deepStrictEqual(
		run.snapshot(),
		snapshotOf('a😀', {
			startedAt: 5,
			errors: 2,
			keystrokes: 2,
			errorsByChar: new Map([['a', 2]])
		})
	);
	assert.deepStrictEqual(run.type('a', 200), {
		accepted: true,
		expected: 'a',
		finished: false,
		serial: 3
	});
	assert.deepStrictEqual(run.type('😀', 300), {
		accepted: true,
		expected: '😀',
		finished: true,
		serial: 4
	});
	assert.deepStrictEqual(
		run.snapshot(),
		snapshotOf('a😀', {
			done: 2,
			expected: null,
			finished: true,
			startedAt: 5,
			endedAt: 300,
			correct: 2,
			errors: 2,
			keystrokes: 4,
			errorsByChar: new Map([['a', 2]])
		})
	);
	assert.throws(() => run.type('a', 400), { message: 'typing trainer: the exercise is over' });
});

test('insert: wrong keys show, and the right one is wrong after them', () => {
	const run = session.create('ab', { mode: 'insert' });
	run.type('a', 0);
	assert.deepStrictEqual(run.type('x', 100), {
		accepted: true,
		expected: 'b',
		finished: false,
		serial: 2
	});
	run.type('b', 200);
	assert.deepStrictEqual(
		run.snapshot(),
		snapshotOf('ab', {
			mode: 'insert',
			done: 1,
			wrong: 'xb',
			expected: 'b',
			startedAt: 0,
			correct: 1,
			errors: 2,
			keystrokes: 3,
			errorsByChar: new Map([['b', 2]])
		})
	);
	assert.equal(run.erase(400), true);
	assert.equal(run.erase(600), true);
	assert.equal(run.snapshot().wrong, '');
	assert.equal(run.type('b', 800).finished, true);
});

test('a refused keystroke changes nothing', () => {
	const run = session.create('ab');
	for (const char of ['', 'ab'])
		assert.throws(() => run.type(char, 0), {
			message: 'typing trainer: type one character at a time'
		});
	assert.throws(() => run.type('a'), {
		message: 'typing trainer: a keystroke needs its time'
	});
	assert.deepStrictEqual(run.snapshot(), snapshotOf('ab'));
});

test('the session follows the equivalences it is given', () => {
	const strictSpace = session.create('\u00a0', { equivalences: { nbspAsSpace: false } });
	assert.equal(strictSpace.type(' ', 0).accepted, false);
	assert.equal(session.create('\u00a0').type(' ', 0).accepted, true);
});

test('a snapshot is a copy: changing its errors leaves the session', () => {
	const run = session.create('a');
	run.type('x', 0);
	run.snapshot().errorsByChar.clear();
	assert.deepStrictEqual(run.snapshot().errorsByChar, new Map([['a', 1]]));
});

// ============================
// ======= 3/ Backspace =======
// ============================

/** What a Backspace leaves of « ab » after a right and a wrong key, typed at 1000. */
function afterBackspace(at, how) {
	const run = session.create('ab');
	run.type('a', 900);
	run.type('x', 1000);
	const erased = run.erase(at, how);
	const { errors, keystrokes, errorsByChar } = run.snapshot();
	return { erased, errors, keystrokes, byChar: [...errorsByChar] };
}

const REPLACED = { erased: true, errors: 0, keystrokes: 1, byChar: [] };
const CORRECTED = { erased: true, errors: 1, keystrokes: 2, byChar: [['b', 1]] };
for (const [name, at, how, expected] of [
	['at the same time', 1000, undefined, REPLACED],
	['at the delay', 1060, undefined, REPLACED],
	['at the delay, not held', 1060, { repeat: false }, REPLACED],
	['after the delay', 1061, undefined, CORRECTED],
	['on a clock that went back', 999, undefined, CORRECTED],
	['held down', 1010, { repeat: true }, CORRECTED]
])
	test(`a Backspace ${name} ${expected === REPLACED ? 'replaces' : 'corrects'}`, () => {
		assert.deepStrictEqual(afterBackspace(at, how), expected);
	});

test('a replacement takes back a right character', () => {
	const run = session.create('abc');
	run.type('a', 0);
	run.type('b', 100);
	assert.equal(run.erase(110), true);
	assert.deepStrictEqual(
		run.snapshot(),
		snapshotOf('abc', {
			done: 1,
			expected: 'b',
			startedAt: 0,
			correct: 1,
			keystrokes: 1
		})
	);
});

test('a replacement takes back one error of several on a character', () => {
	const run = session.create('ab');
	run.type('x', 0);
	run.type('y', 100);
	run.erase(110);
	assert.deepStrictEqual([...run.snapshot().errorsByChar], [['a', 1]]);
	assert.equal(run.snapshot().errors, 1);
});

test('the delay runs from the previous Backspace too', () => {
	const run = session.create('ab');
	run.type('a', 0);
	run.type('x', 100);
	assert.equal(run.erase(500), true, 'the visitor erases the wrong key');
	assert.equal(run.erase(550), true, 'the driver erases the right one');
	const { done, correct, errors, keystrokes } = run.snapshot();
	assert.deepStrictEqual(
		{ done, correct, errors, keystrokes },
		{ done: 0, correct: 0, errors: 1, keystrokes: 1 }
	);
});

test('a visitor’s Backspace keeps the right text, whole', () => {
	const run = session.create('ab');
	run.type('a', 0);
	const before = run.snapshot();
	assert.equal(run.erase(500), false);
	assert.deepStrictEqual(run.snapshot(), before);
	assert.equal(run.erase(520), true, 'the character is still there to replace');
});

test('a Backspace erases nothing in an empty field or once the text is typed', () => {
	const run = session.create('a');
	assert.equal(run.erase(0), false);
	assert.equal(run.snapshot().startedAt, null, 'a Backspace starts no clock');
	run.type('a', 10);
	const over = run.snapshot();
	assert.equal(run.erase(20), false);
	assert.deepStrictEqual(run.snapshot(), over);
	assert.throws(() => run.erase(), {
		message: 'typing trainer: a Backspace needs its time'
	});
});

test('only a wrong character still in the field stands', () => {
	const run = session.create('ab');
	const right = run.type('a', 0).serial;
	const wrong = run.type('x', 100).serial;
	assert.equal(run.standing(right), false);
	assert.equal(run.standing(wrong), true);
	assert.equal(run.standing(99), false);
	run.erase(500);
	assert.equal(run.standing(wrong), false);
});
