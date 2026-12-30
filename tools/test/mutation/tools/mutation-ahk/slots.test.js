// tools/test/mutation/tools/mutation-ahk/slots.test.js

/**
 * ==============================================================================
 * MODULE: Places An AutoHotkey Mutant Is Woven Into
 * DESCRIPTION:
 * A batch holds the mutants of whole expressions and statements that run each time
 * their function does. One place read wrong, and the script does not load or a value
 * set once is judged as if it were set again.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { listSlots } from '../../../../mutation/ahk-weave.cjs';

/** The places in a function holding some lines: « e » an expression, « s » a statement. */
const places = (...lines) => {
	const source = `F() {\n${lines.map((line) => `\t${line}`).join('\n')}\n}\n`;
	return listSlots(source).map(({ kind, start, end }) => `${kind[0]} ${source.slice(start, end)}`);
};

test('a condition is one place, and its block has its own', () => {
	assert.deepEqual(places('if A {', '\tG(1)', '}'), ['e A', 's G(1)']);
	assert.deepEqual(places('while A > 1 {', '\tG(1)', '}'), ['e A > 1', 's G(1)']);
	assert.deepEqual(places('loop {', '\tG(1)', '} until A > 2'), ['s G(1)', 'e A > 2']);
	assert.deepEqual(places('switch A + 1 {', '\tcase 2:', '\t\tG(1)', '}'), ['e A + 1', 's G(1)']);
	assert.deepEqual(places('switch {', '\tcase A: G(1)', '}'), ['s G(1)']);
});

test('what a keyword stands before is read, not the keyword', () => {
	assert.deepEqual(places('try G(1)', 'catch Error as E {', '\tG(2)', '}', 'finally', '\tG(3)'), [
		's G(1)',
		's G(2)',
		's G(3)'
	]);
	assert.deepEqual(places('try {', '\tG(1)', '} finally {', '\tG(3)', '}'), ['s G(1)', 's G(3)']);
});

test('a jump is no place: nothing can stand beside it', () => {
	assert.deepEqual(
		places('loop {', '\tif A', '\t\tbreak', '\tcontinue', '}', 'goto Done', 'G(1)'),
		['e A', 's G(1)']
	);
});

test('a value is returned on the line of its word only', () => {
	assert.deepEqual(places('return A'), ['e A']);
	assert.deepEqual(places('if A', '\treturn', 'G(1)'), ['e A', 's G(1)']);
	assert.deepEqual(places('H() { return }', 'G(1)'), ['s G(1)']);
	assert.deepEqual(places('return {k: 5}'), ['e {k: 5}']);
});

test('the value of one declared name is a place, a static one is set only once', () => {
	assert.deepEqual(places('local A := B + 1'), ['e B + 1']);
	assert.deepEqual(places('global A := B + 1'), ['e B + 1']);
	assert.deepEqual(places('static A := B + 1', 'G(1)'), ['s G(1)']);
	assert.deepEqual(places('local A := 1, B := 2', 'G(1)'), ['s G(1)']);
	assert.deepEqual(places('local A, B', 'global', 'G(1)'), ['s G(1)']);
	assert.deepEqual(places('local A', 'G(1)', 'H(2)'), ['s G(1)', 's H(2)']);
});

test('statements a comma joins are one place, to their end', () => {
	assert.deepEqual(places('A := 1, B', 'G(1)'), ['s A := 1, B', 's G(1)']);
	assert.deepEqual(places('return A, B'), []);
	assert.deepEqual(places('return G(A, B)'), ['e G(A, B)'], 'a comma inside a call joins nothing');
	assert.deepEqual(places('return [A, B]'), ['e [A, B]']);
	assert.deepEqual(places('if A, B', '\tG(1)'), ['s G(1)']);
});

test('the count of a loop is a place, what the other loops read is none', () => {
	assert.deepEqual(places('loop A + 1 {', '\tG(1)', '}'), ['e A + 1', 's G(1)']);
	assert.deepEqual(places('loop A + 1', '\tG(1)'), ['e A + 1', 's G(1)']);
	assert.deepEqual(places('Loop Files Dir {', '\tG(1)', '}'), ['s G(1)']);
	assert.deepEqual(places('for K, V in [A, B] {', '\tG(1)', '}'), ['e [A, B]', 's G(1)']);
});

test('a label ends at its own colon', () => {
	assert.deepEqual(
		places(
			'switch A {',
			'\tcase G("x", [1]): B(2)',
			'\tcase 3, 4:',
			'\t\tB(5)',
			'\tdefault: B(6)',
			'}'
		),
		['e A', 's B(2)', 's B(5)', 's B(6)']
	);
	assert.deepEqual(places('switch A {', '\tdefault:', '\t\tB(6)', '}'), ['e A', 's B(6)']);
});

test('a variable named Default hides no statement after it', () => {
	assert.deepEqual(places('Default := A ? 1 : 2', 'Default.Size := 3', 'return Default'), [
		's Default := A ? 1 : 2',
		's Default.Size := 3',
		'e Default'
	]);
});

test('a text laid out below its line is no place', () => {
	assert.deepEqual(places('local A :=', '(', 'text', ')', 'G(1)'), ['s G(1)']);
	assert.deepEqual(places('A :=', '(', 'text', ')'), ['s A :=\n\t(\n\ttext\n\t)']);
});

test('a function is read from its first character to its last', () => {
	const at = (source) => listSlots(source).map(({ start, end }) => source.slice(start, end));
	assert.deepEqual(at('F() {G(1)\n}\n'), ['G(1)']);
	assert.deepEqual(at('F() {\n\tH() {\n\t\tG(1)\n}}\nK() {\n\tG(2)\n}'), ['G(1)', 'G(2)']);
	assert.deepEqual(at('F() {\n\tH() {\n\t\tG(1)\n\t}G(2)\n}'), ['G(1)', 'G(2)']);
	assert.deepEqual(at('F() =>\n\tH() => 1'), ['H() => 1'], 'one that ends with the other');
	assert.deepEqual(at('F(A) => A + 1'), ['A + 1']);
	assert.deepEqual(at('F(A) => A, 1'), ['A'], 'the comma opens another expression');
});

test('a function in another is read once, and the code after it goes on', () => {
	assert.deepEqual(places('H(X) => X + 12', 'G(1)', 'I() {', '\tG(2)', '}', 'G(3)'), [
		'e X + 12',
		's G(1)',
		's G(2)',
		's G(3)'
	]);
});

/** The places of a whole file. */
const placesOf = (...lines) => {
	const source = lines.join('\n');
	return listSlots(source).map(({ kind, start, end }) => `${kind[0]} ${source.slice(start, end)}`);
};

test('an arrow function ends before the hotkey of a comma', () => {
	// AutoHotkey loads both: the bracket is a key.
	assert.deepEqual(placesOf('F() => 1', ', & [::return'), ['e 1']);
	assert.deepEqual(placesOf(',::return', 'F() => 1', ', & [::return'), ['e 1']);
	assert.deepEqual(placesOf('F() => G(1, 2)'), ['e G(1, 2)']);
});

test('a text cut in the middle stops the reading, which never turns in circles', () => {
	assert.throws(() => placesOf('F() { for }', '{'), TypeError);
	assert.throws(() => placesOf('F() {', ' case', '}', '^[::return'), TypeError);
});
