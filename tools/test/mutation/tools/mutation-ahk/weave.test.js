// tools/test/mutation/tools/mutation-ahk/weave.test.js

/**
 * ==============================================================================
 * MODULE: Many AutoHotkey Mutants In One Script
 * DESCRIPTION:
 * Which mutants stand together in a script, what the script then says, and which line
 * names which mutant: a mutant left out by mistake costs a process, one woven wrong
 * stops every other one of its script.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { placeFinder, weave } from '../../../../mutation/ahk-weave.cjs';

const INCLUDE = '#Include told.ahk';
// The longest text one place may hold, and what each variant adds to it.
const LONGEST = 12000;
const CHOICE = 40;

/** A mutant replacing the only place some text stands in a source. */
function change(source, original, replacement, operator = 'number') {
	const start = source.indexOf(original);
	assert.equal(source.indexOf(original, start + 1), -1, `« ${original} » stands once`);
	return { start, end: start + original.length, original, replacement, operator };
}

/** A script from its lines, without the switch written after the source. */
const scriptOf = (cloth) => cloth.text.slice(0, cloth.text.indexOf(`\n${INCLUDE}\n`));

test('the variants of an expression stand in turn before the original', () => {
	const source = 'F() {\n\treturn 7 + 8\n}\n';
	const cloth = weave(source, [change(source, '7', '1'), change(source, '8', '2')], INCLUDE);
	assert.deepEqual(cloth.woven, [0, 1]);
	assert.equal(
		scriptOf(cloth),
		[
			'F() {',
			'\treturn  (MutationSwitch.Met[1] := true, MutationSwitch.On = 1 ? (1 + 8',
			')',
			': MutationSwitch.On = 2 ? (7 + 2',
			')',
			': (7 + 8',
			'))',
			'}',
			''
		].join('\n')
	);
	assert.deepEqual(cloth.owners, [, [0, 1], [0, 1], [0, 1], [0, 1], [0, 1], [0, 1]]);
});

test('the variants of a statement are branches, the original the last one', () => {
	const source = 'F() {\n\tG(7, 8)\n}\n';
	const cloth = weave(source, [change(source, '7', '1'), change(source, '8', '2')], INCLUDE);
	assert.equal(
		scriptOf(cloth),
		[
			'F() {',
			'\t',
			'switch 1 {',
			'case 1:',
			'MutationSwitch.Met[1] := true',
			'if (MutationSwitch.On = 1) {',
			'G(1, 8)',
			'}',
			'else if (MutationSwitch.On = 2) {',
			'G(7, 2)',
			'}',
			'else {',
			'G(7, 8)',
			'}',
			'}',
			'',
			'}',
			''
		].join('\n')
	);
	assert.equal(cloth.owners[0], undefined, 'the line before names no mutant');
	assert.deepEqual(
		Object.keys(cloth.owners).map(Number),
		[...Array(15).keys()].slice(1).concat(15)
	);
});

test('a mutant at either end of a place is in it', () => {
	const source = 'F() {\n\treturn 7 + 8\n}\n';
	const [first, last] = [change(source, '7', '1'), change(source, '8', '2')];
	const outside = change(source, 'return 7', '');
	assert.deepEqual(weave(source, [first, last, outside], INCLUDE).apart, [2]);
	const place = placeFinder(source);
	assert.deepEqual([first, last, outside].map(place), [1, 1, undefined]);
});

test('a place holds so much text and no more, the next script holds the rest', () => {
	const source = 'F() {\n\treturn 7\n}\n';
	const of = (length) => change(source, '7', 'A'.repeat(length));
	const cloth = (...lengths) => weave(source, lengths.map(of), INCLUDE);
	assert.deepEqual(cloth(LONGEST).full, []);
	assert.deepEqual(cloth(LONGEST + 1).full, [0]);
	const left = LONGEST - CHOICE - 100;
	assert.deepEqual(cloth(100, left).full, [], 'the second fits to the letter');
	assert.deepEqual(cloth(100, left + 1).full, [1]);
	assert.deepEqual(cloth(100, 50, left - CHOICE - 50).full, []);
	assert.deepEqual(cloth(100, 50, left - CHOICE - 49).full, [2]);
});

test('a mutant that leaves a bracket or a name open runs apart', () => {
	const source = 'F() {\n\treturn 7\n}\n';
	const apart = (replacement) =>
		weave(source, [change(source, '7', replacement)], INCLUDE).apart.length === 1;
	for (const whole of ['G([1], {k: 2})', 'N.%A%', '%A%%B%', '"("', '"%"'])
		assert.ok(!apart(whole), whole);
	for (const cut of ['(7', '7)', '([7)]', 'N.%A', 'A%B%C%', '']) assert.ok(apart(cut), cut);
});

test('a statement removed leaves its place empty, a part of one runs apart', () => {
	const source = 'F() {\n\tA := 7, G(8)\n}\n';
	const removed = (original, operator) =>
		weave(source, [change(source, original, '', operator)], INCLUDE);
	assert.deepEqual(removed('A := 7, G(8)', 'statement').woven, [0]);
	assert.deepEqual(removed('A := 7, G(8)', 'assignment').woven, [0]);
	for (const operator of ['statement', 'assignment']) {
		assert.deepEqual(removed('A := 7', operator).apart, [0]);
		assert.deepEqual(removed('G(8)', operator).apart, [0]);
	}
	assert.deepEqual(removed('G(8)', 'string').woven, [0], 'only these two remove a whole one');
});

test('a sum is woven, a spread turned into one is not', () => {
	const source = 'F(A) {\n\tG(A*)\n\tH(2 * 3)\n}\n';
	const spread = change(source, '*)', '/)', 'arithmetic');
	spread.end -= 1;
	spread.replacement = '/';
	const product = { ...change(source, '* 3', '/', 'arithmetic') };
	product.end = product.start + 1;
	const cloth = weave(source, [spread, product], INCLUDE);
	assert.deepEqual([cloth.apart, cloth.woven], [[0], [1]]);
});
