// packages/features/emulator/tests/web/unit/text_field.test.js

/**
 * ==============================================================================
 * MODULE: Emulator Text Field Tests
 * DESCRIPTION:
 * Holds applyOps to what a textarea does with the same edits and keys: the
 * text, the caret, the selection and its fixed end after each operation, at
 * the bounds of the text and of its lines, and the operations it gives back.
 *
 * A field is written as a reader sees it: `|` is the caret; `[` and `]` hold a
 * selection, its moving end marked by `|` (`a[bc|]d`, or `a[|bc]d` when it was
 * made leftwards).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { applyOps } from '../../../src/web/index.js';

// ============================
// ======= 1/ Helpers =========
// ============================

/** The state a drawn field stands for. */
function field(drawn) {
	const value = drawn.replace(/[[\]|]/g, '');
	if (!drawn.includes('[')) {
		const caret = drawn.indexOf('|');
		return { value, start: caret, end: caret, anchor: caret };
	}
	const start = drawn.indexOf('[');
	const leftwards = drawn[start + 1] === '|';
	const end = drawn.indexOf(']') - 2;
	return { value, start, end, anchor: leftwards ? end : start };
}

/** What a field holds once some operations are applied; none may be given back. */
function after(drawn, ...ops) {
	const { state, rest } = applyOps(field(drawn), ops);
	assert.deepEqual(rest, [], 'every operation was applied');
	return state;
}

const key = (name, ...mods) => ({ op: 'key', key: name, mods });

/** Checks a table of [field, key, modifiers, field expected]. */
function presses(rows) {
	for (const [before, name, mods, expected] of rows)
		assert.deepEqual(
			after(before, key(name, ...mods)),
			field(expected),
			`${mods.concat(name).join('+')} on ${JSON.stringify(before)}`
		);
}

// ============================
// ======= 2/ Edits ===========
// ============================

test('an insertion goes in at the caret, which follows it', () => {
	assert.deepEqual(after('a|d', { op: 'insert', text: 'bc' }), field('abc|d'));
});

test('an insertion takes the place of the selection', () => {
	assert.deepEqual(after('a[bc|]d', { op: 'insert', text: 'X' }), field('aX|d'));
	assert.deepEqual(after('a[|bc]d', { op: 'insert', text: 'X' }), field('aX|d'));
});

test('a deletion takes the characters before the caret, never more than there are', () => {
	assert.deepEqual(after('abc|d', { op: 'delete', count: 2 }), field('a|d'));
	assert.deepEqual(after('ab|c', { op: 'delete', count: 9 }), field('|c'));
});

test('a deletion takes the selection along', () => {
	assert.deepEqual(after('ab[cd|]e', { op: 'delete', count: 1 }), field('a|e'));
});

test('operations apply in order, each on what the one before left', () => {
	assert.deepEqual(
		after(
			'|',
			{ op: 'insert', text: 'teh' },
			{ op: 'delete', count: 2 },
			{ op: 'insert', text: 'he' },
			key('ArrowLeft')
		),
		field('th|e')
	);
});

test('Backspace and Delete take one character, a word with Ctrl, or the selection', () => {
	presses([
		['ab|c', 'Backspace', [], 'a|c'],
		['|abc', 'Backspace', [], '|abc'],
		['a[bc|]d', 'Backspace', [], 'a|d'],
		['one two, |x', 'Backspace', ['ctrl'], 'one |x'],
		['a|bc', 'Delete', [], 'a|c'],
		['abc|', 'Delete', [], 'abc|'],
		['a[|bc]d', 'Delete', [], 'a|d'],
		['a|, two b', 'Delete', ['ctrl'], 'a| b']
	]);
});

test('Enter opens a line, in place of the selection', () => {
	presses([
		['a|b', 'Enter', [], 'a\n|b'],
		['a[bc|]d', 'Enter', [], 'a\n|d']
	]);
});

test('a key left to the browser edits the text as its keystroke does', () => {
	assert.deepEqual(after('ab|c', { op: 'pass', code: 'Backspace' }), field('a|c'));
	assert.deepEqual(after('ab|c', { op: 'pass', code: 'Enter' }), field('ab\n|c'));
});

// ============================
// ======= 3/ Caret ===========
// ============================

test('the arrows move by a character and stop at both ends of the text', () => {
	presses([
		['ab|c', 'ArrowLeft', [], 'a|bc'],
		['|abc', 'ArrowLeft', [], '|abc'],
		['a|bc', 'ArrowRight', [], 'ab|c'],
		['abc|', 'ArrowRight', [], 'abc|']
	]);
});

test('Ctrl moves by a word: letters of any script, digits and underscores', () => {
	presses([
		['one two,  |', 'ArrowLeft', ['ctrl'], 'one |two,  '],
		['été_2|', 'ArrowLeft', ['ctrl'], '|été_2'],
		['  |a', 'ArrowLeft', ['ctrl'], '|  a'],
		['|, été_2 x', 'ArrowRight', ['ctrl'], ', été_2| x'],
		['a |mot', 'ArrowRight', ['ctrl'], 'a mot|'],
		['a|  ', 'ArrowRight', ['ctrl'], 'a  |']
	]);
});

test('Home and End reach the ends of the line, of the text with Ctrl', () => {
	presses([
		['ab\ncd|e\nf', 'Home', [], 'ab\n|cde\nf'],
		['ab\n|cd', 'Home', [], 'ab\n|cd'],
		['a|b\ncd', 'Home', [], '|ab\ncd'],
		['ab\nc|d', 'Home', ['ctrl'], '|ab\ncd'],
		['ab\nc|de\nf', 'End', [], 'ab\ncde|\nf'],
		['ab\nc|d', 'End', [], 'ab\ncd|'],
		['|\nab', 'End', [], '|\nab'],
		['a|b\ncd', 'End', ['ctrl'], 'ab\ncd|']
	]);
});

test('Up and Down reach the start of the line above and below', () => {
	presses([
		['ab\ncd\ne|f', 'ArrowUp', [], 'ab\n|cd\nef'],
		['ab\nc|d', 'ArrowUp', [], '|ab\ncd'],
		['a|b\ncd', 'ArrowUp', [], '|ab\ncd'],
		['a|b\ncd\nef', 'ArrowDown', [], 'ab\n|cd\nef'],
		['ab\nc|d', 'ArrowDown', [], 'ab\ncd|'],
		['ab\nc|d', 'ArrowUp', ['ctrl'], 'ab\nc|d'],
		['a|b\ncd', 'ArrowDown', ['ctrl'], 'a|b\ncd']
	]);
});

// ============================
// ======= 4/ Selection =======
// ============================

test('Shift moves one end of the selection and keeps the other', () => {
	presses([
		['a|bcd', 'ArrowRight', ['shift'], 'a[b|]cd'],
		['a[b|]cd', 'ArrowRight', ['shift'], 'a[bc|]d'],
		['a[bc|]d', 'ArrowLeft', ['shift'], 'a[b|]cd'],
		['abc|d', 'ArrowLeft', ['shift'], 'ab[|c]d'],
		['ab[|c]d', 'ArrowLeft', ['shift'], 'a[|bc]d'],
		['a[|bc]d', 'ArrowRight', ['shift'], 'ab[|c]d'],
		['one two|', 'ArrowLeft', ['ctrl', 'shift'], 'one [|two]']
	]);
});

test('a selection turned over its fixed end goes on from it', () => {
	const once = after('ab|cd', key('ArrowRight', 'shift'), key('Home', 'shift'));
	assert.deepEqual(once, field('[|ab]cd'));
});

test('without Shift, Ctrl with an arrow and Home leave the selection from its moving end', () => {
	presses([
		['a[bc|]d ef', 'ArrowRight', ['ctrl'], 'abcd| ef'],
		['ab c[|de]f', 'ArrowLeft', ['ctrl'], 'ab |cdef'],
		['a\nb[c\nd|]e', 'Home', [], 'a\nbc\n|de'],
		['a\nb[|c\nd]e', 'Home', [], 'a\n|bc\nde']
	]);
});

test('a state without a fixed end is selected from its start', () => {
	const bare = { value: 'abcd', start: 1, end: 2 };
	const wider = { value: 'abcd', start: 1, end: 3, anchor: 1 };
	assert.deepEqual(applyOps(bare, [key('ArrowRight', 'shift')]).state, wider);
	const unset = { ...bare, anchor: undefined };
	assert.deepEqual(applyOps(unset, [key('ArrowRight', 'shift')]).state, wider);
	assert.deepEqual(applyOps(bare, []).state, { ...bare, anchor: 1 });
});

// ============================
// ======= 5/ Refusals ========
// ============================

test('what a text field cannot do is given back untouched, in order', () => {
	const ops = [
		{ op: 'shortcut', mods: ['ctrl'], char: 'c' },
		{ op: 'insert', text: 'x' },
		{ op: 'key', key: 'PageUp', mods: ['ctrl'] },
		{ op: 'pass', code: 'F5' },
		{ op: 'action', action: 'copy' },
		// A chord on a key that edits when it is pressed alone.
		{ op: 'shortcut', mods: ['ctrl'], char: null, code: 'Backspace' }
	];
	const { state, rest } = applyOps(field('a|b'), ops);
	assert.deepEqual(state, field('ax|b'));
	assert.deepEqual(rest, [ops[0], ops[2], ops[3], ops[4], ops[5]]);
});

test('a state that holds no text is refused', () => {
	for (const state of [undefined, null, {}, { value: 3, start: 0, end: 0 }])
		assert.throws(() => applyOps(state, []), {
			name: 'TypeError',
			message: 'applyOps: a text state is required'
		});
});
