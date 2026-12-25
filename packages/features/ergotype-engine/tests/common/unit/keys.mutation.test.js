// packages/features/ergotype-engine/tests/common/unit/keys.mutation.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Keys Mutation Tests
 * DESCRIPTION:
 * The strokes and the input of keys.js to the exact value: which of several
 * strokes wins, what a dead key composes, what an allowed set refuses, and what
 * each press asks of the typist and answers. The script runs in Node's own
 * context, where a mutation run can reach it (the entry's load() hides process).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const FILE = path.join(__dirname, '../../../src/common/engine/keys.js');
vm.runInThisContext(fs.readFileSync(FILE, 'utf8'), { filename: FILE });
const keys = globalThis.TYPING_TRAINER_KEYS;

const LEVELS = ['base', 'shift', 'altgr', 'shift_altgr'];
const TYPIST = { LEVELS, create: () => assert.fail('the strokes create no typist') };
const SPACE_STROKES = [{ code: 'Space', level: 'base' }];

/** The strokes of a layout, as a plain object (character to « code/level » list). */
function strokesOf(layout) {
	const index = keys.strokeIndex({ id: 'sample', ...layout }, TYPIST);
	return Object.fromEntries(
		[...index].map(([char, strokes]) => [char, strokes.map((s) => `${s.code}/${s.level}`)])
	);
}

/** A typist that answers a given result and records what it is asked. */
function recordingTypist(result) {
	const calls = [];
	return {
		calls,
		LEVELS,
		create(layout) {
			calls.push(['create', layout]);
			return {
				press(code, held) {
					calls.push(['press', code, held]);
					return result;
				},
				reset: () => void calls.push(['reset']),
				pending: () => '^'
			};
		}
	};
}

// ============================
// ======= 1/ Strokes =========
// ============================

test('every level of a row gives its stroke, and an empty cell gives none', () => {
	assert.deepStrictEqual(
		strokesOf({
			rows: {
				KeyA: ['a', 'A', 'æ', 'Æ', 'fifth'],
				KeyB: ['', null, undefined, 'b'],
				KeyC: [{}, { dead: 5 }, 'c']
			}
		}),
		{
			a: ['KeyA/base'],
			A: ['KeyA/shift'],
			æ: ['KeyA/altgr'],
			Æ: ['KeyA/shift_altgr'],
			b: ['KeyB/shift_altgr'],
			c: ['KeyC/altgr'],
			' ': ['Space/base']
		}
	);
});

test('the lower level wins, then the earlier key', () => {
	const strokes = strokesOf({
		rows: { KeyA: ['a', 'x', 'y'], KeyB: ['x', 'b', 'c'], KeyC: ['x', 'b', 'd', 'y'] }
	});
	assert.deepStrictEqual(strokes.x, ['KeyB/base'], 'base beats Shift, the first base key stays');
	assert.deepStrictEqual(strokes.b, ['KeyB/shift'], 'the earlier key of one level');
	assert.deepStrictEqual(strokes.y, ['KeyA/altgr'], 'a higher level does not replace');
});

test('a layout that types a space keeps its own stroke for it', () => {
	assert.deepStrictEqual(strokesOf({ rows: { KeyA: ['a', ' '] } })[' '], ['KeyA/shift']);
});

test('a dead key composes its opener and the typed key, when that key exists', () => {
	assert.deepStrictEqual(
		strokesOf({
			rows: {
				KeyE: ['e', 'E'],
				// The text of this key spells like a rule for another dead key.
				KeyT: ['dead:acute', 'i', 'o'],
				KeyD: [null, { dead: 'circ' }, { dead: 'circ' }],
				KeyF: [{ dead: 'circ' }]
			},
			dead: {
				circ: {
					e: 'ê',
					E: 'Ê',
					u: 'û',
					i: { dead: 'circ' },
					o: '',
					'dead:acute': '^´',
					' ': '^'
				}
			}
		}),
		{
			e: ['KeyE/base'],
			E: ['KeyE/shift'],
			'dead:acute': ['KeyT/base'],
			i: ['KeyT/shift'],
			o: ['KeyT/altgr'],
			' ': ['Space/base'],
			ê: ['KeyF/base', 'KeyE/base'],
			Ê: ['KeyF/base', 'KeyE/shift'],
			'^': ['KeyF/base', 'Space/base']
		}
	);
});

test('one press beats two, even on a higher level', () => {
	const strokes = strokesOf({
		rows: { KeyD: [{ dead: 'circ' }], KeyE: ['e', null, null, 'ê'] },
		dead: { circ: { e: 'ê' } }
	});
	assert.deepStrictEqual(strokes['ê'], ['KeyE/shift_altgr']);
});

test('of two compositions, the opener on the lower level wins', () => {
	const strokes = strokesOf({
		rows: { KeyD: [null, { dead: 'one' }], KeyF: [{ dead: 'two' }], KeyE: ['e'] },
		dead: { one: { e: 'é' }, two: { e: 'é' } }
	});
	assert.deepStrictEqual(strokes['é'], ['KeyF/base', 'KeyE/base']);
});

test('an undeclared dead key throws, with or without a dead table', () => {
	const message = 'typing trainer: sample names the undeclared dead key circ';
	const rows = { KeyD: [{ dead: 'circ' }] };
	assert.throws(() => strokesOf({ rows }), { message });
	assert.throws(() => strokesOf({ rows, dead: { acute: {} } }), { message });
});

test('a layout without an id or rows throws', () => {
	for (const layout of [
		undefined,
		null,
		{ rows: {} },
		{ id: 3, rows: {} },
		{ id: 'a' },
		{ id: 'a', rows: null },
		{ id: 'a', rows: 'KeyA' }
	])
		assert.throws(() => keys.strokeIndex(layout, TYPIST), {
			message: 'typing trainer: a layout needs an id and its rows'
		});
});

test('strokes and input refuse what is not the typist', () => {
	const message = 'typing trainer: pass the « Essayer » typist (LAYOUT_TRY_TYPING)';
	const layout = { id: 'sample', rows: {} };
	for (const typist of [
		undefined,
		null,
		{ create() {} },
		{ LEVELS: 'base', create() {} },
		{ LEVELS }
	]) {
		assert.throws(() => keys.strokeIndex(layout, typist), { message });
		assert.throws(() => keys.emulatedInput(layout, typist), { message });
	}
});

// ============================
// ======= 2/ Restriction =====
// ============================

test('strokes are allowed when every one is on an allowed key and level', () => {
	const strokes = [
		{ code: 'KeyD', level: 'base' },
		{ code: 'KeyE', level: 'shift' }
	];
	const both = new Set(['KeyD', 'KeyE']);
	const levels = new Set(['base', 'shift']);
	for (const [allowed, expected] of [
		[{}, true],
		[{ codes: both }, true],
		[{ levels }, true],
		[{ codes: both, levels }, true],
		[{ codes: new Set(['KeyD']) }, false],
		[{ codes: new Set(['KeyD']), levels }, false],
		[{ levels: new Set(['base']) }, false],
		[{ codes: both, levels: new Set(['base']) }, false],
		[{ codes: new Set(), levels: new Set() }, false]
	])
		assert.equal(keys.strokesAllowed(strokes, allowed), expected);
});

test('a text is typable when each character is, on the allowed keys', () => {
	const index = new Map([
		['a', [{ code: 'KeyA', level: 'base' }]],
		['b', [{ code: 'KeyB', level: 'base' }]],
		[' ', SPACE_STROKES]
	]);
	const all = keys.typableBy(index);
	assert.equal(all(''), true);
	assert.equal(all('ab a'), true);
	assert.equal(all('abz'), false);
	assert.equal(all('zab'), false);
	const some = keys.typableBy(index, { codes: new Set(['KeyA']) });
	assert.equal(some('aa'), true);
	assert.equal(some('ab'), false);
});

test('one accepted character suffices, and each character is asked once', () => {
	const index = new Map([['a', [{ code: 'KeyA', level: 'base' }]]]);
	const asked = [];
	const typable = keys.typableBy(index, null, (char) => {
		asked.push(char);
		return char === 'A' ? ['A', 'a'] : [char];
	});
	assert.equal(typable('AA'), true);
	assert.equal(typable('Az'), false);
	assert.equal(typable('Az'), false, 'a refusal is remembered as one');
	assert.deepStrictEqual(asked, ['A', 'z']);
});

test('each level names the modifiers it holds, and another one throws', () => {
	assert.deepStrictEqual(LEVELS.map(keys.modifiersOf), [
		[],
		['shift'],
		['altgr'],
		['shift', 'altgr']
	]);
	for (const level of ['control', 'toString'])
		assert.throws(() => keys.modifiersOf(level), {
			message: `typing trainer: no level ${level}`
		});
});

// ============================
// ======= 3/ Input ===========
// ============================

test('a press gives the typist its code and modifiers, and returns its text', () => {
	const layout = { id: 'sample', rows: {} };
	const typist = recordingTypist({ owned: true, text: 'é', pending: null });
	const input = keys.emulatedInput(layout, typist);
	assert.deepStrictEqual(input.press({ code: 'KeyE' }), { kind: 'text', text: 'é' });
	input.press({ code: 'KeyE', shift: 1, altgr: true });
	input.press({ code: 'KeyE', caps: true });
	assert.deepStrictEqual(typist.calls, [
		['create', layout],
		['press', 'KeyE', { shift: false, altgr: false, caps: false }],
		['press', 'KeyE', { shift: true, altgr: true, caps: false }],
		['press', 'KeyE', { shift: false, altgr: false, caps: true }]
	]);
	assert.equal(typist.calls[0][1], layout);
});

test('Backspace erases and forgets the waiting dead key, without typing', () => {
	const typist = recordingTypist({ owned: true, text: 'x', pending: null });
	const input = keys.emulatedInput({}, typist);
	assert.deepStrictEqual(input.press({ code: 'Backspace' }), { kind: 'erase' });
	assert.deepStrictEqual(typist.calls.slice(1), [['reset']]);
});

test('a key without text waits, does nothing, or types the space bar', () => {
	const answer = (result, code) => keys.emulatedInput({}, recordingTypist(result)).press({ code });
	const waiting = { owned: true, text: '', pending: 'circ' };
	const silent = { owned: true, text: '', pending: null };
	const foreign = { owned: false, text: '', pending: null };
	assert.deepStrictEqual(answer(waiting, 'KeyD'), { kind: 'wait' });
	assert.deepStrictEqual(answer(silent, 'KeyD'), { kind: 'none' });
	assert.deepStrictEqual(answer(foreign, 'Enter'), { kind: 'none' });
	assert.deepStrictEqual(answer(foreign, 'Space'), { kind: 'text', text: ' ' });
	assert.deepStrictEqual(answer(silent, 'Space'), { kind: 'none' }, 'the layout holds the key');
});

test('reset and pending are the typist’s', () => {
	const typist = recordingTypist(null);
	const input = keys.emulatedInput({}, typist);
	assert.equal(input.pending(), '^');
	assert.equal(typist.calls.length, 1);
	input.reset();
	assert.deepStrictEqual(typist.calls.slice(1), [['reset']]);
});

test('the space bar has the browser’s code', () => {
	assert.equal(keys.SPACE_CODE, 'Space');
});
