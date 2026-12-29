// tools/test/mutation/tools/mutation-verdicts/mutants-lua.test.js

/**
 * ==============================================================================
 * MODULE: Lua Mutation Operators
 * DESCRIPTION:
 * Every operator on a Lua source, and everything left alone: what stays out of
 * the list is never tested, so each is pinned.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import mutantsModule from '../../../../mutation/mutants.cjs';

const { applyMutant, listMutants } = mutantsModule;

const show = (mutant) => `${mutant.original} -> ${mutant.replacement}`;
const all = (source) => listMutants(source, 'lua').map(show);
const only = (source, operator) =>
	listMutants(source, 'lua')
		.filter((mutant) => mutant.operator === operator)
		.map(show);

test('a mutant says where it is and what made it', () => {
	const source = 'x = a\n\t+ b';
	const [plus] = listMutants(source, 'lua').filter((mutant) => mutant.operator === 'arithmetic');
	assert.deepEqual(plus, {
		start: 7,
		end: 8,
		line: 2,
		endLine: 2,
		original: '+',
		replacement: '-',
		operator: 'arithmetic',
		token: true
	});
});

test('comparisons swap with their neighbors, equality with inequality', () => {
	assert.deepEqual(only('f(a < b, a > b, a <= b, a >= b, a == b, a ~= b)', 'comparison'), [
		'< -> <=',
		'< -> >=',
		'> -> >=',
		'> -> <=',
		'<= -> <',
		'<= -> >',
		'>= -> >',
		'>= -> <',
		'== -> ~=',
		'~= -> =='
	]);
});

test('arithmetic swaps between two values, and only there', () => {
	assert.deepEqual(only('f(a + b, a - b, a * b, a / b, a % b, a // b)', 'arithmetic'), [
		'+ -> -',
		'- -> +',
		'* -> /',
		'/ -> *',
		'% -> *',
		'// -> *'
	]);
	assert.deepEqual(only('f(a .. b, #a, a ^ b, a | b, a << b)', 'arithmetic'), []);
});

test('a minus is a sign after an opening, a keyword or nothing, an operator after a value', () => {
	const signs = (source) => only(source, 'sign');
	for (const source of ['return -x', 'f(-x)', 'a = -x', '-x', 'b = y or -x'])
		assert.deepEqual(signs(source), ['- -> '], source);
	for (const source of ['f(a) -x', 'a[1] -x', '{} -x', 'true -x', 'nil -x', 'false -x', '1 -x'])
		assert.deepEqual(signs(source), [], source);
});

test('booleans swap, and and or swap, a not is removed', () => {
	assert.deepEqual(only('a = true b = false', 'boolean'), ['true -> false', 'false -> true']);
	assert.deepEqual(only('a = x and y or z', 'logic'), ['and -> or', 'or -> and']);
	assert.deepEqual(only('a = not x', 'negation'), ['not -> ']);
});

test('a member or a key is a name, not a value', () => {
	assert.deepEqual(only('f(a.true, a.not_, a:false(), a.and_)', 'boolean'), []);
	assert.deepEqual(only('t = { true = 1 }', 'boolean'), []);
});

test('a condition is forced both ways, a loop only to false', () => {
	assert.deepEqual(only('if a then end', 'condition'), ['a -> true', 'a -> false']);
	assert.deepEqual(only('if x then elseif a == 1 then end', 'condition').slice(2), [
		'a == 1 -> true',
		'a == 1 -> false'
	]);
	assert.deepEqual(only('while a do end', 'condition'), ['a -> false']);
	assert.deepEqual(only('for i = 1, 2 do end', 'condition'), []);
	assert.deepEqual(only('if f(function() end) then end', 'condition'), [
		'f(function() end) -> true',
		'f(function() end) -> false'
	]);
	assert.deepEqual(only('if t[a] or {a} then end', 'condition'), [
		't[a] or {a} -> true',
		't[a] or {a} -> false'
	]);
});

test('a condition without an end, or empty, is left alone', () => {
	for (const source of [
		'if a',
		'if then end',
		'while do end',
		'if (a then',
		'if a == function() end then end'
	])
		assert.deepEqual(only(source, 'condition'), [], source);
});

test('a returned value becomes nil, up to the end of its line or block', () => {
	const back = (source) => only(source, 'return');
	assert.deepEqual(back('return x'), ['x -> nil']);
	assert.deepEqual(back('return a, b'), ['a, b -> nil']);
	assert.deepEqual(back('return f(a,\n b) end'), ['f(a,\n b) -> nil']);
	assert.deepEqual(back('return x end'), ['x -> nil']);
	assert.deepEqual(back('return x; y()'), ['x -> nil']);
	assert.deepEqual(back('t = { return x }'), ['x -> nil']);
	assert.deepEqual(back('return { 1 }'), ['{ 1 } -> nil']);
});

test('a return of nothing, of a function or of the next line has no return mutant', () => {
	for (const source of [
		'return',
		'return\nx',
		'return nil',
		'return true',
		'return false',
		'return ""',
		'return function() end',
		'return (x',
		'x.return = 1'
	])
		assert.deepEqual(only(source, 'return'), [], source);
});

test('a call made for its effect is removed', () => {
	const gone = (source) => only(source, 'statement');
	assert.deepEqual(gone('f(a)'), ['f(a) -> do end']);
	assert.deepEqual(gone('a.b:c(1)(2)\nd[1]()'), ['a.b:c(1)(2) -> do end', 'd[1]() -> do end']);
	assert.deepEqual(gone('if x then f() end'), ['f() -> do end']);
	assert.deepEqual(gone('do g() end'), ['g() -> do end']);
	assert.deepEqual(gone('if x then a = 1 else g() end'), ['g() -> do end']);
	assert.deepEqual(gone('repeat g()\nuntil x'), ['g() -> do end']);
	assert.deepEqual(gone('x = 1; g()'), ['g() -> do end']);
	assert.deepEqual(gone('x = y\ng()'), ['g() -> do end']);
});

test('a word only AutoHotkey reserves is a name like another', () => {
	assert.deepEqual(only('loop.run()\ndefault()\nclass = 1', 'statement'), [
		'loop.run() -> do end',
		'default() -> do end'
	]);
	assert.deepEqual(only('x = loop\nstatic = case', 'assignment'), [
		'x = loop -> do end',
		'static = case -> do end'
	]);
	assert.deepEqual(only('x = global - 1', 'arithmetic'), ['- -> +']);
	assert.deepEqual(only('x = global - 1', 'sign'), []);
});

test('a label ends the assignment before it and opens the statement after it', () => {
	assert.deepEqual(only('x = 1\n::next::\nf()', 'assignment'), ['x = 1 -> do end']);
	assert.deepEqual(only('x = 1\n::next::\nf()', 'statement'), ['f() -> do end']);
});

test('statements sharing a line are removed one by one', () => {
	assert.deepEqual(only('x = y f()', 'statement'), ['f() -> do end']);
	assert.deepEqual(only('f(); g() h()', 'statement'), [
		'f() -> do end',
		'g() -> do end',
		'h() -> do end'
	]);
	assert.deepEqual(only('if a then f() return end', 'statement'), ['f() -> do end']);
	assert.deepEqual(only('local function f(a) x = 1 g() end', 'statement'), ['g() -> do end']);
	assert.deepEqual(only('local function f(a) x = 1 g() end', 'assignment'), ['x = 1 -> do end']);
	assert.deepEqual(only('while a do break\nf() end', 'statement'), ['f() -> do end']);
});

test('a call whose value is used, or one that is no call, is not a statement', () => {
	for (const source of [
		'local x = f()',
		'a.b',
		'a[f()]',
		't = { f() }',
		'f() .. x',
		'a.b(1).c = 2',
		'return f()',
		'x = 1 +\nf()',
		'f(',
		'f[1](',
		'local function f() end'
	])
		assert.deepEqual(only(source, 'statement'), [], source);
});

test('an assignment is removed, its declaration and its functions stay', () => {
	const gone = (source) => only(source, 'assignment');
	assert.deepEqual(gone('a = 1'), ['a = 1 -> do end']);
	assert.deepEqual(gone('a.b.c = 1'), ['a.b.c = 1 -> do end']);
	assert.deepEqual(gone('a[1].b, c = 2, 3'), ['a[1].b, c = 2, 3 -> do end']);
	assert.deepEqual(gone('a = f(x)\nb = 2'), ['a = f(x) -> do end', 'b = 2 -> do end']);
	assert.deepEqual(gone('a = x\nand y'), ['a = x\nand y -> do end']);
	assert.deepEqual(gone('do a = 1 end'), ['a = 1 -> do end']);
	assert.deepEqual(gone('a = { 1,\n2 }'), ['a = { 1,\n2 } -> do end']);
	assert.deepEqual(gone('if x then a = 1 else b = 2 end'), ['a = 1 -> do end', 'b = 2 -> do end']);
});

test('what is no assignment, or assigns a function or nothing, stays', () => {
	for (const source of [
		'local a = 1',
		'a = function() end',
		't.a = function() return 1 end',
		'a == 1',
		'a <= 1',
		'a.b',
		'a, 1 = 2',
		'a[1 = 2',
		'a(x',
		't = { a = 1 }.a',
		'a =',
		'a = (1',
		'for a = 1, 2 do end',
		'end = 1'
	])
		assert.deepEqual(
			only(source, 'assignment').filter((each) => !each.startsWith('t = {')),
			[],
			source
		);
});

test('a name in a table is a key, and a semicolon there separates', () => {
	const gone = (source) => only(source, 'assignment');
	assert.deepEqual(gone('t = { u = 1; v = 2 }'), ['t = { u = 1; v = 2 } -> do end']);
	assert.deepEqual(gone('t = { a, b }\nc = 1'), ['t = { a, b } -> do end', 'c = 1 -> do end']);
	// A function body inside a table holds statements again.
	for (const body of ['x = 1', 'repeat\nx = 1\nuntil y', 'if y then\nx = 1\nend', 'do\nx = 1\nend'])
		assert.deepEqual(gone(`t = { function()\n${body}\nend }`).slice(1), ['x = 1 -> do end'], body);
	// A member called like a keyword opens and closes nothing.
	assert.deepEqual(gone('t = { a.end_, a.do_ }\ny = 1').at(-1), 'y = 1 -> do end');
	assert.deepEqual(gone('t = {\n a.function_,\n b = 2 }'), [
		't = {\n a.function_,\n b = 2 } -> do end'
	]);
});

test('a number grows by one, a string empties, an empty one fills', () => {
	assert.deepEqual(only('a = 1 b = 0x10 c = 1.5', 'number'), [
		'1 -> 2',
		'0x10 -> 17',
		'1.5 -> 2.5'
	]);
	assert.deepEqual(only('f("a", "", \'\', [[]], [==[]==], [[x]])', 'string'), [
		'"a" -> ""',
		'"" -> "mutated"',
		'\'\' -> "mutated"',
		'[[]] -> "mutated"',
		'[==[]==] -> "mutated"',
		'[[x]] -> ""'
	]);
});

test('the words of a log line and a module name are left alone, the call is not', () => {
	for (const source of [
		'log("a")',
		'Logger.info(LOG, "a %s", "b")',
		'logger:warn("a")',
		'_log_debug("a")',
		'LOG.error("a" .. "b")',
		'pcall(Logger.info, LOG, "a")',
		'xpcall(logger.warn, h, "a")',
		'require("a.b")',
		'require "a.b"'
	])
		assert.deepEqual(only(source, 'string'), [], source);
	assert.deepEqual(only('Logger.info("a") print("b")', 'string'), ['"b" -> ""']);
	assert.deepEqual(only('pcall(print, "a")', 'string'), ['"a" -> ""']);
	assert.deepEqual(only('catalog("a")', 'string'), ['"a" -> ""']);
	assert.deepEqual(only('Logger.name = "b"', 'string'), ['"b" -> ""']);
	assert.deepEqual(only('x = require_("a")', 'string'), ['"a" -> ""']);
	assert.deepEqual(only('Logger.info("a")', 'statement'), ['Logger.info("a") -> do end']);
});

test('an attribute in angle brackets is no comparison', () => {
	assert.deepEqual(only('local v <const> = 1', 'comparison'), []);
	assert.deepEqual(only('local v <close> = f()', 'comparison'), []);
	assert.deepEqual(only('a = v < other > 1', 'comparison'), [
		'< -> <=',
		'< -> >=',
		'> -> >=',
		'> -> <='
	]);
});

test('a name every JavaScript object has is no rule', () => {
	assert.deepEqual(all('f(constructor, toString, __proto__, hasOwnProperty)'), [
		'f(constructor, toString, __proto__, hasOwnProperty) -> do end'
	]);
});

test('applying a mutant keeps two signs from becoming one token or a comment', () => {
	const applied = (source, original) =>
		applyMutant(
			source,
			listMutants(source, 'lua').find((mutant) => mutant.original === original)
		);
	assert.equal(applied('v = x+-z', '+'), 'v = x- -z');
	assert.equal(applied('v = x-+z', '-'), 'v = x+ +z');
	assert.equal(applied('v = a<-1', '<'), 'v = a<= -1');
	assert.equal(applied('return-x', '-'), 'return x');
	assert.equal(applied('a=b', 'a=b'), 'do end');
	assert.equal(applied('v = not(x)', 'not'), 'v = (x)');
	assert.equal(applied('v = 1+2', '+'), 'v = 1-2');
});

test('a piece inside a literal keeps its exact text', () => {
	assert.equal(applyMutant('"a-b"', { start: 2, end: 3, replacement: '--' }), '"a--b"');
});

test('another language is refused', () => {
	assert.throws(() => listMutants('x', 'go'), /no mutation operators for go/);
});
