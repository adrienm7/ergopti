// tools/test/mutation/tools/mutation-verdicts/mutants-ahk.test.js

/**
 * ==============================================================================
 * MODULE: AutoHotkey Mutation Operators
 * DESCRIPTION:
 * What the AutoHotkey list changes that Lua does not, and the directives,
 * hotkeys and names it leaves alone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import mutantsModule from '../../../../mutation/mutants.cjs';

const { applyMutant, listMutants } = mutantsModule;

const show = (mutant) => `${mutant.original} -> ${mutant.replacement}`;
const only = (source, operator) =>
	listMutants(source, 'ahk')
		.filter((mutant) => mutant.operator === operator)
		.map(show);

test('its comparisons, logic and steps swap', () => {
	assert.deepEqual(only('f(a = b, a != b, a == b, a !== b)', 'comparison'), [
		'= -> !=',
		'!= -> =',
		'== -> !==',
		'!== -> =='
	]);
	assert.deepEqual(only('f(a && b || c, i++, i--, i += 1, i -= 1)', 'comparison'), [
		'&& -> ||',
		'|| -> &&',
		'++ -> --',
		'-- -> ++',
		'+= -> -=',
		'-= -> +='
	]);
	assert.deepEqual(only('f(a < 1)', 'comparison'), ['< -> <=', '< -> >=']);
	assert.deepEqual(only('f(a ~= b)', 'comparison'), []);
});

test('a percent sign reads a name and a star before a bracket spreads a list', () => {
	assert.deepEqual(only('f(a % b)', 'arithmetic'), []);
	assert.deepEqual(only('f(g(args*), [args*], h(args*, 1))', 'arithmetic'), []);
	assert.deepEqual(only('f(a * b, a / b, a - 1)', 'arithmetic'), ['* -> /', '/ -> *', '- -> +']);
});

test('not and ! are removed, words are read whatever their case', () => {
	assert.deepEqual(only('x := !a', 'negation'), ['! -> ']);
	assert.deepEqual(only('x := NOT a', 'negation'), ['NOT -> ']);
	assert.deepEqual(only('x := TRUE And False', 'boolean'), ['TRUE -> false', 'False -> true']);
	assert.deepEqual(only('x := a AND b', 'logic'), ['AND -> or']);
});

test('a label of an object or a named value is no boolean', () => {
	assert.deepEqual(only('x := {true: 1, false = 2}', 'boolean'), []);
});

test('a condition is forced in parentheses, up to the brace opening its block', () => {
	assert.deepEqual(only('if a {\n}', 'condition'), ['a -> (true)', 'a -> (false)']);
	assert.deepEqual(only('If a\n{\n}', 'condition'), ['a -> (true)', 'a -> (false)']);
	assert.deepEqual(only('While a < 1\n\tx := 1', 'condition'), ['a < 1 -> (false)']);
	assert.deepEqual(only('if {\n}', 'condition'), []);
});

test('a returned value becomes an empty string, joined lines included', () => {
	assert.deepEqual(only('F() {\n\treturn a\n\t\t. b\n}', 'return'), ['a\n\t\t. b -> ""']);
	assert.deepEqual(only('F() {\n\treturn x\n}', 'return'), ['x -> ""']);
	assert.deepEqual(only('F() {\n\treturn ""\n}', 'return'), []);
	assert.deepEqual(only('F() {\n\treturn\n}', 'return'), []);
	assert.deepEqual(only('return f(x', 'return'), []);
});

test('a call starts a statement after a brace, else or try, and is removed whole', () => {
	const gone = (source) => only(source, 'statement');
	assert.deepEqual(gone('F() {\n\tG()\n}'), ['G() -> ']);
	assert.deepEqual(gone('try G()\n'), ['G() -> ']);
	assert.deepEqual(gone('if a {\n} else G()'), ['G() -> ']);
	assert.deepEqual(gone('if x {\n}\ng(1)'), ['g(1) -> ']);
	assert.deepEqual(gone('x := y\nG()'), ['G() -> ']);
});

test('a statement after a line that ends by itself is removed too', () => {
	for (const word of ['return', 'break', 'continue', 'throw', 'finally', 'catch', 'loop'])
		for (const line of [word, word.toUpperCase(), 'global', 'static', 'i++', 'i--']) {
			const source = `${line}\nb := 1\ng(b)`;
			assert.deepEqual(only(source, 'assignment'), ['b := 1 -> '], source);
			assert.deepEqual(only(source, 'statement'), ['g(b) -> '], source);
			assert.deepEqual(only(`${line}\ng(b)`, 'statement'), ['g(b) -> '], source);
		}
	assert.deepEqual(only('return g(b)', 'statement'), [], 'a returned value is no statement');
});

test('a keyword before brackets is no call', () => {
	for (const word of ['if', 'while', 'for', 'loop', 'switch', 'catch', 'return', 'throw'])
		assert.deepEqual(only(`${word} (a)\n\tg()`, 'statement'), ['g() -> '], word);
});

test('a switch label opens statements, on its line and below', () => {
	for (const label of [
		'case 1:',
		'case "a", b[1]:',
		'case (a ? b : c):',
		'case a ? b : c:',
		'Default:'
	]) {
		assert.deepEqual(only(`${label} g()`, 'statement'), ['g() -> '], label);
		assert.deepEqual(only(`${label}\n\tx := 1\n\tg()`, 'assignment'), ['x := 1 -> '], label);
		assert.deepEqual(only(`${label} return x`, 'return'), ['x -> ""'], label);
		assert.deepEqual(
			only(`${label}\n\tif x\n\t\tg()`, 'condition'),
			['x -> (true)', 'x -> (false)'],
			label
		);
	}
});

test('no other colon opens a statement', () => {
	for (const source of [
		'x := a ? b : g()',
		'x := a ? b\n: g()',
		'case 1: x := a ? b : g()',
		'case f(1\n: g())',
		'case [1: g()',
		'x := { a: g() }',
		'case 1\ng(a: h())'
	])
		assert.ok(!only(source, 'statement').some((mutant) => mutant.startsWith('g() ')), source);
});

test('a boolean after a colon is a value', () => {
	assert.deepEqual(only('x := a ? b : true', 'boolean'), ['true -> false']);
	assert.deepEqual(only('x := { a: false }', 'boolean'), ['false -> true']);
	assert.deepEqual(only('x := a.true', 'boolean'), [], 'a member is a name');
});

test('a value ending in a step leaves the next line alone', () => {
	assert.deepEqual(only('x := i++\ng()', 'assignment'), ['x := i++ -> ']);
	assert.deepEqual(only('x := i--\ng()', 'assignment'), ['x := i-- -> ']);
});

test('an assignment with := or .= is removed, not a comparison or a fat arrow', () => {
	const gone = (source) => only(source, 'assignment');
	assert.deepEqual(gone('x := 1'), ['x := 1 -> ']);
	assert.deepEqual(gone('x .= "a"'), ['x .= "a" -> ']);
	assert.deepEqual(gone('x = 1'), []);
	assert.deepEqual(gone('x += 1'), []);
	assert.deepEqual(gone('x := () => 1'), []);
	assert.deepEqual(gone('x := 1\ny := 2'), ['x := 1 -> ', 'y := 2 -> ']);
	assert.deepEqual(gone('x := a\n\t\t&& b'), ['x := a\n\t\t&& b -> ']);
	assert.deepEqual(gone('x := a\n++i'), ['x := a -> ']);
	assert.deepEqual(gone('x := a\n!b'), ['x := a -> ']);
});

test('directives, hotkeys and hotstrings are left alone, other lines are not', () => {
	const source = [
		'#Requires AutoHotkey v2.0',
		'  #Include "a.ahk"',
		'::btw::by the way',
		':*:omw::on my way',
		'^j::Send("x")',
		'a::b',
		'x := "y"'
	].join('\n');
	const mutants = listMutants(source, 'ahk');
	assert.ok(mutants.length > 0);
	assert.deepEqual([...new Set(mutants.map((mutant) => mutant.line))], [7]);
});

test('a Lua source has no directive lines', () => {
	assert.deepEqual(listMutants('a::b("x")', 'lua').map(show), ['"x" -> ""']);
});

test('the words of a log line stay, the call is removed', () => {
	assert.deepEqual(only('F() {\n\tLogger.Info("a %s", "b")\n}', 'string'), []);
	assert.deepEqual(only('F() {\n\tLogger.Info("a")\n}', 'statement'), ['Logger.Info("a") -> ']);
});

test('applying a mutant removes or replaces only its range', () => {
	const source = 'F() {\n\tif !a\n\t\tG()\n}\n';
	const [negation] = listMutants(source, 'ahk').filter((mutant) => mutant.operator === 'negation');
	assert.equal(applyMutant(source, negation), 'F() {\n\tif a\n\t\tG()\n}\n');
});
