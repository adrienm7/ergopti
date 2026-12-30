// tools/test/mutation/tools/mutation-ahk/syntax.test.js

/**
 * ==============================================================================
 * MODULE: Where AutoHotkey Functions And Conditions End
 * DESCRIPTION:
 * A function read too short or too long gives its mutants to the wrong tests: each
 * shape that could move its start, its body or its end is read here.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	expressionEnd,
	functionAt,
	headEnd,
	listFunctions,
	NONE
} from '../../../../mutation/ahk-syntax.cjs';
import { listMutants } from '../../../../mutation/mutants.cjs';
import { tokenize } from '../../../../mutation/tokens.cjs';

/** Each function of some lines as « name: its text ». */
const read = (...lines) => {
	const source = lines.join('\n');
	return listFunctions(source).map(
		({ name, start, end }) => `${name}: ${source.slice(start, end)}`
	);
};

/** What follows the opening of the only function of some lines. */
const bodyOf = (...lines) => {
	const source = lines.join('\n');
	const [{ body }] = listFunctions(source);
	return source.slice(body);
};

test('a list among the parameters does not end them', () => {
	const shape = 'F(A := [1, 2], B := {k: 3}) {\n\treturn A\n}';
	assert.deepEqual(read(shape), [`F: ${shape}`]);
});

test('an indexed property is a function, and so is its getter', () => {
	assert.deepEqual(read('class Box {', '\tItem[K] {', '\t\tget => this.Held[K]', '\t}', '}'), [
		'Item: Item[K] {\n\t\tget => this.Held[K]\n\t}',
		'get: get => this.Held[K]'
	]);
});

test('a function cut before its end is none', () => {
	assert.deepEqual(read('F() {', '\tG(1)'), []);
	assert.deepEqual(read('F(A, [B'), []);
	assert.deepEqual(read('{', 'F(A'), []);
	assert.deepEqual(read('{', '}', 'F(A'), [], 'the block before it is not its body');
	assert.deepEqual(read('F() =>'), []);
	assert.deepEqual(read('F() => G(1'), []);
});

test('a value or a call on the line of another word defines nothing', () => {
	assert.deepEqual(read('Size => 4'), ['Size: Size => 4'], 'the number is no function');
	assert.deepEqual(read('Made := By(X) => X'), []);
	assert.deepEqual(read('Box {', '}'), []);
});

test('an arrow function ends where the brackets around it close', () => {
	assert.deepEqual(read('Sort(', '\tBy(A) => A)'), ['By: By(A) => A']);
	assert.deepEqual(read('List := [', '\tBy(A) => A]'), ['By: By(A) => A']);
	assert.deepEqual(read('class Box {', '\tSize { get => 4 }', '}'), ['get: get => 4']);
});

test('an arrow function goes on over the lines its operators join', () => {
	assert.deepEqual(read('F(A) =>', '\tA', '\t+ 1', 'G()'), ['F: F(A) =>\n\tA\n\t+ 1']);
});

test('a bare scope word stays the first line, a declaration does not', () => {
	assert.equal(bodyOf('F() {', '\tglobal', '\treturn 1', '}'), '\n\treturn 1\n}');
	assert.equal(bodyOf('F() {', '\tstatic A', '\treturn A', '}'), '\n\tstatic A\n\treturn A\n}');
	assert.equal(bodyOf('F() {', '\tstatic A := 1', '}'), '\n\tstatic A := 1\n}');
});

test('a function holds its first character and not the one after it', () => {
	const functions = [
		{ name: 'outer', start: 0, end: 20 },
		{ name: 'inner', start: 5, end: 10 }
	];
	const at = (offset) => functionAt(functions, offset)?.name;
	assert.equal(at(5), 'inner');
	assert.equal(at(9), 'inner');
	assert.equal(at(10), 'outer');
	assert.equal(functionAt(functions, 20), null);
});

/** The text of the condition after the first word of a source. */
const conditionOf = (source) => {
	const tokens = tokenize(source, 'ahk');
	const last = headEnd(tokens, 1);
	return last === NONE ? null : source.slice(tokens[1].start, tokens[last].end);
};

test('a condition ends before its block, whatever braces and lines it holds', () => {
	assert.equal(conditionOf('if A {\n\tG()\n}'), 'A');
	assert.equal(conditionOf('if {k: A}.k {\n}'), '{k: A}.k');
	assert.equal(conditionOf('if {k\n\t: A}.k {\n}'), '{k\n\t: A}.k');
	assert.equal(conditionOf('if F(A\n\t, B) {\n}'), 'F(A\n\t, B)');
	assert.equal(conditionOf('if A\n\tG()'), 'A');
	assert.equal(conditionOf('until A }'), 'A');
	assert.equal(conditionOf('if A'), 'A');
	assert.equal(conditionOf('if A {'), 'A');
});

test('a condition that is not there, or never closed, has no end', () => {
	assert.equal(conditionOf('if'), null);
	assert.equal(conditionOf('if (A'), null);
	assert.equal(expressionEnd(tokenize('A', 'ahk'), 1), NONE);
	assert.equal(expressionEnd(tokenize('A + (B', 'ahk'), 0), NONE);
});

test('a condition cut before its end has no mutant of its own', () => {
	const whole = (source) =>
		listMutants(source, 'ahk').filter(({ operator }) => operator === 'condition').length;
	assert.deepEqual([whole('if (A)\n\tG()'), whole('if (A')], [2, 0]);
});
