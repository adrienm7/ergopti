// tools/test/mutation/tools/mutation-verdicts/node-mutants.test.js

/**
 * ==============================================================================
 * MODULE: JavaScript Mutation Operators
 * DESCRIPTION:
 * Every operator on a JavaScript source, the wording and module paths left
 * alone, and where each mutant looks for its coverage.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import nodeMutants from '../../../../mutation/node-mutants.cjs';

const { listNodeMutants, parses } = nodeMutants;

const show = (mutant) => `${mutant.original} -> ${mutant.replacement}`;
const all = (source) => listNodeMutants(source).map(show);
const only = (source, operator) =>
	listNodeMutants(source)
		.filter((mutant) => mutant.operator === operator)
		.map(show);

test('each operator of two operands swaps', () => {
	assert.deepEqual(only('f(a < b, a > b, a <= b, a >= b)', 'comparison'), [
		'< -> <=',
		'< -> >=',
		'> -> >=',
		'> -> <=',
		'<= -> <',
		'<= -> >',
		'>= -> >',
		'>= -> <'
	]);
	assert.deepEqual(only('f(a == b, a != b, a === b, a !== b)', 'comparison'), [
		'== -> !=',
		'!= -> ==',
		'=== -> !==',
		'!== -> ==='
	]);
	assert.deepEqual(only('f(a + b, a - b, a * b, a / b, a % b, a ** b)', 'arithmetic'), [
		'+ -> -',
		'- -> +',
		'* -> /',
		'/ -> *',
		'% -> *',
		'** -> *'
	]);
	assert.deepEqual(only('a += 1; b -= 1', 'arithmetic'), ['+= -> -=', '-= -> +=']);
	assert.deepEqual(only('f(a && b, a || b, a ?? b)', 'logic'), [
		'&& -> ||',
		'|| -> &&',
		'?? -> &&'
	]);
	assert.deepEqual(only('f(a | b, a << b, a instanceof B, a in b); a = b', 'arithmetic'), []);
});

test('the operator is found past parentheses and comments', () => {
	const source = 'x((a /* + */) // -\n + b)';
	const [plus] = listNodeMutants(source).filter((mutant) => mutant.original === '+');
	assert.equal(source.slice(plus.start, plus.end), '+');
	assert.equal(plus.start, source.lastIndexOf('+'));
	assert.equal(plus.line, 2);
	assert.equal(plus.endLine, 2);
});

test('a logical mutant looks for coverage at its first operand, another at itself', () => {
	const source = 'x = first || second\ny = c + d';
	const [logic] = listNodeMutants(source).filter((mutant) => mutant.operator === 'logic');
	assert.equal(logic.reach, source.indexOf('first'));
	const [sum] = listNodeMutants(source).filter((mutant) => mutant.operator === 'arithmetic');
	assert.equal(sum.reach, sum.start);
});

test('a sign and a negation are removed, another unary operator is kept', () => {
	assert.deepEqual(only('f(-a, !b)', 'sign'), ['- -> ']);
	assert.deepEqual(only('f(-a, !b)', 'negation'), ['! -> ']);
	assert.deepEqual(all('f(typeof a, ~a, +a, void a, delete a.b)'), [
		'f(typeof a, ~a, +a, void a, delete a.b) -> void 0'
	]);
});

test('an increment turns into a decrement and back, before or after', () => {
	const source = 'i++; j--; ++k; --l;';
	const found = listNodeMutants(source).filter((mutant) => mutant.operator === 'arithmetic');
	assert.deepEqual(
		found.map((mutant) => `${mutant.start} ${show(mutant)}`),
		['1 ++ -> --', '6 -- -> ++', '10 ++ -> --', '15 -- -> ++']
	);
});

test('a string and a template empty, or fill when empty', () => {
	assert.deepEqual(only("x = ['a', '', `b${c}`, ``, \"\"]", 'string'), [
		"'a' -> ''",
		"'' -> 'mutated'",
		'`b${c}` -> ``',
		'`` -> `mutated`',
		'"" -> \'mutated\''
	]);
});

test('booleans and numbers change, a regular expression never matches', () => {
	assert.deepEqual(only('x = [true, false]', 'boolean'), ['true -> false', 'false -> true']);
	assert.deepEqual(only('x = [1, 2.5, 0x10]', 'number'), ['1 -> 2', '2.5 -> 3.5', '0x10 -> 17']);
	assert.deepEqual(only('x = /a+/g', 'string'), ['/a+/g -> /(?!)/']);
});

test('a condition is forced both ways, a loop only to false', () => {
	const forced = (source) => only(source, 'condition');
	assert.deepEqual(forced('if (a) b'), ['a -> true', 'a -> false']);
	assert.deepEqual(forced('x = a ? 1 : 2'), ['a -> true', 'a -> false']);
	assert.deepEqual(forced('while (a) b'), ['a -> false']);
	assert.deepEqual(forced('do b; while (a)'), ['a -> false']);
	assert.deepEqual(forced('for (;a;) b'), ['a -> false']);
	assert.deepEqual(forced('for (;;) b'), []);
	assert.deepEqual(forced('if (true) b; if (false) c'), []);
	assert.deepEqual(forced('for (const x of y) {}; switch (a) {}'), []);
});

test('a returned value and the value of an arrow become undefined', () => {
	const back = (source) => only(source, 'return');
	assert.deepEqual(back('function f() { return a }'), ['a -> undefined']);
	assert.deepEqual(back('g(() => b)'), ['b -> undefined']);
	assert.deepEqual(back('g(() => { c() })'), []);
	assert.deepEqual(back('function f() { return }'), []);
	for (const empty of ['undefined', 'null', 'true', 'false', "''", '""', '``', 'void 0'])
		assert.deepEqual(back(`function f() { return ${empty} }`), [], empty);
	assert.deepEqual(back('function f() { return trueness }'), ['trueness -> undefined']);
	assert.deepEqual(back('function f() { return 10 }'), ['10 -> undefined']);
});

test('a call made for its effect is removed, awaited or optional ones too', () => {
	const gone = (source) => only(source, 'statement');
	assert.deepEqual(gone('f(1)'), ['f(1) -> void 0']);
	assert.deepEqual(gone('async function g() { await f() }'), ['await f() -> void 0']);
	assert.deepEqual(gone('a?.b()'), ['a?.b() -> void 0']);
	assert.deepEqual(gone('x = f(); a.b; new F(); c++'), []);
	assert.deepEqual(gone('class A extends B { constructor() { super() } }'), []);
});

test('a throw is removed', () => {
	assert.deepEqual(only('throw e', 'statement'), ['throw e -> {}']);
});

test('the words of an error, a log or a module path are left alone', () => {
	const kept = [
		"require('a')",
		"require.resolve('a')",
		"import('a')",
		"import x from 'a'",
		"export * from 'a'",
		"export { b } from 'a'",
		"new Error('m')",
		"new TypeError('m')",
		"new MyException('m')",
		"fail('m')",
		"die('m')",
		"warn('m')",
		"refuse('m')",
		"console.log('m')",
		"log('m')",
		"_log.info('m')",
		"logger.info('m')",
		"logs.write('m')",
		"this.logError('m')",
		"Logger.info('m')",
		"LOG.warn('m')",
		"process.stdout.write('m')",
		"process.stderr.write('m')",
		"log_x('m')",
		"fail('a' + b)",
		'x.fail(`m ${y}`)'
	];
	for (const source of kept) assert.deepEqual(only(source, 'string'), [], source);
});

test('a name that only looks like logging or failing is not wording', () => {
	for (const source of ["login('m')", "failure('m')", "warning('m')", "catalog('m')"])
		assert.deepEqual(only(source, 'string'), ["'m' -> ''"], source);
	assert.deepEqual(only("a['log']('m')", 'string'), ["'log' -> ''", "'m' -> ''"]);
});

test('the message of an assertion is kept, the values it compares are not', () => {
	const strings = (source) => only(source, 'string');
	assert.deepEqual(strings("assert(x === 'a', 'm')"), ["'a' -> ''"]);
	assert.deepEqual(strings("assert.ok(x === 'a', 'm')"), ["'a' -> ''"]);
	assert.deepEqual(strings("assert.equal('a', 'b', 'm')"), ["'a' -> ''", "'b' -> ''"]);
	assert.deepEqual(strings("check('a', 'b')"), ["'a' -> ''", "'b' -> ''"]);
});

test('a sum within a message is wording, its other operators are not', () => {
	assert.deepEqual(only("fail('a' + b)", 'arithmetic'), []);
	assert.deepEqual(only('fail(a - b)', 'arithmetic'), ['- -> +']);
	assert.deepEqual(only('fail(a && b)', 'logic'), ['&& -> ||']);
});

test('a function inside a message is code again', () => {
	assert.deepEqual(only("fail(() => 'x' + y)", 'arithmetic'), ['+ -> -']);
	assert.deepEqual(only("fail(function () { g('x') })", 'string'), ["'x' -> ''"]);
});

test('a mutant says its lines, and they come in source order, the widest first', () => {
	const source = 'f(\n\ta,\n\tb\n)';
	const [gone] = listNodeMutants(source);
	assert.deepEqual([gone.line, gone.endLine, gone.start, gone.end], [1, 4, 0, source.length]);
	const found = listNodeMutants('x = 1\ny = 2\n\nif (z) f(3)');
	assert.deepEqual(
		found.map((mutant) => mutant.line),
		[1, 2, 4, 4, 4, 4]
	);
	assert.deepEqual(all('return 1 + 2'), ['1 + 2 -> undefined', '1 -> 2', '+ -> -', '2 -> 3']);
	assert.deepEqual(all('f(1)'), ['f(1) -> void 0', '1 -> 2']);
});

test('a script may return and await at its top, or be a module', () => {
	assert.deepEqual(only('return a', 'return'), ['a -> undefined']);
	assert.deepEqual(only('await f()', 'statement'), ['await f() -> void 0']);
	assert.deepEqual(only('export const a = 1', 'number'), ['1 -> 2']);
});

test('a source says whether it parses', () => {
	assert.equal(parses('const a = 1'), true);
	assert.equal(parses('const a ='), false);
	assert.throws(() => parses(undefined), TypeError);
});

test('a script may await at its top where a module could not be read', () => {
	assert.equal(parses('with (a) b\nawait f()'), true);
});

test('a computed member is not the name of what is called', () => {
	assert.deepEqual(only("a[log]('m')", 'string'), ["'m' -> ''"]);
});

test('a mutant at the start of a line is on that line', () => {
	assert.equal(listNodeMutants('x\nf()')[0].line, 2);
	assert.equal(listNodeMutants('\n\nf()')[0].line, 3);
});

test('a number too large to grow by one is left alone', () => {
	assert.deepEqual(only('x = 9007199254740992', 'number'), []);
});
