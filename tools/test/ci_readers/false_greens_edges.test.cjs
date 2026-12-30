// tools/test/ci_readers/false_greens_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: False-Green Reader Edge Tests
 * DESCRIPTION:
 * The borders of what find-false-greens.cjs reads: where a function, a statement, a string or a
 * case ends, and which of the lines around an assertion belong to it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { Finder, over, scannerOf } = require('./support/false_greens.cjs');

const dead = over(Finder.findDeadTests, '.ahk');
const absence = over(Finder.findVacuousAbsence, '.ahk');
const witness = over(Finder.findMessageWitnesses, '.ahk');
const bare = over(Finder.findBareTryAssertions, '.ahk');
const skipped = over(Finder.findCorpusSkips, '.ahk');
const status = over(Finder.findPcallOnly, '.lua');
const dropped = over(Finder.findPcallSwallowedAssertions, '.lua');
const scan = over(Finder.findUnflooredScans, '.lua');

test('a function is found right after its parameters, and held up to its last line', () => {
	const names = (source) => Finder.ahkFunctionBlocks(source).map(({ name }) => name);
	assert.deepEqual(names('A(){\nX := 1\n}\nB() {\n}'), ['A', 'B']);
	assert.deepEqual(names('A() {\nB() { } }'), ['A']);
});

test('two lines are never read as one', () => {
	assert.deepEqual(
		absence(
			'T() {',
			'Body := _DriverFuncBodyOrEmpty("F")',
			'Assert(X)',
			'Found := InStr(Body, "a") > 0',
			'Assert(InStr(Body, "b") = 0)',
			'}'
		),
		['5: Assert(InStr(Body, "b") = 0)']
	);
	assert.deepEqual(dead('Tried() {', 'X := 1', 'Assert(X)', '}', 'Test("a", Tried)'), []);
	assert.deepEqual(status('local ok, v = pcall(f)', 'assert_true(ok,', 'v)'), [
		'2: assert_true(ok,'
	]);
});

test('helpers that call each other prove nothing', () => {
	assert.deepEqual(
		dead(
			'Tried() {',
			'	Run(_AssertA)',
			'}',
			'_AssertA() {',
			'	Run(_AssertB)',
			'}',
			'_AssertB() {',
			'	Run(_AssertA)',
			'}',
			'Test("a", Tried)'
		),
		['1: Tried()']
	);
});

test('a test registered without a body is left to the framework, which refuses it', () => {
	assert.deepEqual(dead('Test("a")', 'undefined() {', '}'), []);
});

test('a fixture that includes itself, or lies deeper, is read once', (t) => {
	const suite = scannerOf(t, {
		'run_all.ahk': ['#Include %A_ScriptDir%\\fixtures\\deep\\kept.ahk'],
		'fixtures/deep/kept.ahk': [
			'#Include %A_ScriptDir%\\fixtures\\deep\\kept.ahk',
			'Kept() {',
			'	Assert(X)',
			'}'
		]
	});
	assert.deepEqual(suite.findDeadTests('a.ahk', 'Test("a", Kept)', '.ahk'), []);
	assert.equal(suite.findDeadTests('a.ahk', 'F() {\n}\nTest("a", F)', '.ahk').length, 1);
});

test('a status and its result are looked for after the call only', () => {
	assert.deepEqual(status('local ok, v = pcall(f)', 'assert_eq(v, 1)', 'assert_true(ok)'), []);
	assert.deepEqual(status('assert_eq(v, 1)', 'local ok, v = pcall(f)', 'assert_true(ok)'), [
		'3: assert_true(ok)'
	]);
});

test('an assertion after the end of a case is not one of the case', () => {
	assert.deepEqual(
		status('it("a", function()', '  assert_true(pcall(f))', 'end) assert_eq(x, 1)'),
		['2: assert_true(pcall(f))']
	);
	assert.deepEqual(
		status(
			'it("a", function()',
			'end)',
			'it("b", function()',
			'  assert_true(pcall(f))',
			'  assert_eq(x, 1)'
		),
		[]
	);
	assert.deepEqual(status('it("a", function()', '  assert_true(pcall(f))'), [
		'2: assert_true(pcall(f))'
	]);
});

test('a case that ends on the line after its first one holds nothing of the next', () => {
	assert.deepEqual(
		status(
			'it("a", function() assert_true(pcall(f))',
			'end)',
			'it("b", function()',
			'  assert_eq(x, 1)',
			'end)'
		),
		['1: it("a", function() assert_true(pcall(f))']
	);
});

test('an inline status is compared where its call ends', () => {
	for (const call of ['f', 'f, ")"', "f, 'a\\')'", 'f, g(1)'])
		assert.deepEqual(status(`assert_eq(pcall(${call}), false)`), [], call);
	for (const line of ['assert_eq(pcall(f, false), true)', 'assert_eq(pcall(f,'])
		assert.deepEqual(status(line), [`1: ${line}`]);
});

test('a guard before the corpus is read is no skip of it', () => {
	assert.deepEqual(
		skipped('T() {', '	if !Corpus {', '		return', '	}', '	Corpus := LoadCorpus()', '}'),
		[]
	);
	const skippedLua = over(Finder.findCorpusSkips, '.lua');
	assert.deepEqual(skippedLua('if not data then return end', 'local data = load_corpus()'), []);
});

test('a catch is judged by the message it keeps, and by nothing else', () => {
	assert.deepEqual(
		witness('T() {', '	try F()', '	X := undefined.Message', '	Assert(X == "")', '}'),
		[]
	);
	assert.deepEqual(
		witness(
			'T() {',
			'	try F()',
			'	catch as E',
			'		Thrown := true, X := E.Message',
			'	Assert(X == "")',
			'}'
		),
		[]
	);
	assert.deepEqual(witness('T() {', '	try F()', '	catch as E'), []);
});

test('the body of a try is its own statement', () => {
	for (const body of [
		['if (Assert(X)) { try Go()', '}'],
		['try { Go()', '} Assert(X)'],
		['try { Go() } Assert(X)'],
		['try for X in L {', '	Assert(X)', '} catch as E {', '	Y := 1', '}'],
		['try {', '	Assert(X)', '}', 'catch as E {', '}']
	])
		assert.deepEqual(bare('T() {', ...body, '}'), [], body.join('|'));
	for (const body of [
		['try { Assert(X) }'],
		['try {', '	Go()', '	Assert(X)', '}'],
		['try', '	Assert(X)'],
		['try', 'Assert(X)'],
		['try Go(),', '	Assert(X)'],
		['try {', '	Assert(X)', '}', '', 'Y := 1']
	])
		assert.deepEqual(bare('T() {', ...body, '}'), [`2: ${body[0]}`], body.join('|'));
	assert.deepEqual(bare('try Assert(X)'), ['1: try Assert(X)']);
	assert.deepEqual(bare('try'), []);
});

test('a statement goes on after a line that ends with a comma or an operator', () => {
	for (const end of [
		...[',', '.', '?', ':', '*', '/', '^', '~', '<', '>', '=', '!', '&', '|', '&&', '+', '-'],
		...['and', 'OR', 'is', 'in', 'contains', 'not']
	])
		for (const comment of ['', ' ', ' ; why'])
			assert.deepEqual(
				bare(`try Go() ${end}${comment}`, '	Assert(X)'),
				[`1: ${`try Go() ${end}${comment}`.trim()}`],
				end
			);
	for (const whole of [
		'X++',
		'X--',
		'X := "a"',
		"X := 'a' ; why",
		'Go() ; and',
		'X := Brand',
		'Go()'
	])
		assert.deepEqual(bare(`try ${whole}`, 'Assert(X)'), [], whole);
	assert.deepEqual(bare('try Go(1) ,', '', '	Go(2) ,', '	Assert(X)', 'Y := 1').length, 1);
});

test('a helper asserts wherever its body stands, but not by its name alone', () => {
	for (const helper of [
		['Check(A) { Assert(A) }'],
		['Check(A) {', '	Assert(A)', '}'],
		['Check(A) {', '	; why', '	Assert(A)', '}'],
		['Check(A,', '	B := Map()) { Assert(A)', '}']
	])
		assert.deepEqual(bare(...helper, 'try Check(X)').length, 1, helper.join('|'));
	assert.deepEqual(bare('Check(A := Expected(1)) {', '	X := A', '}', 'try Check(X)'), []);
});

test('a long string or comment ends at its own bracket, wherever it starts', () => {
	for (const [source, code] of [
		['--[[a]]b', '       b'],
		['[[]]b', '[  ]b'],
		['[[a', '[ a'],
		['--[=[a]]b', '         '],
		['--\na', '  \na'],
		['--[[]]--[[]]a', '            a'],
		['[[a]]"b"[[c]]', '[   ]" "[   ]'],
		['""a', '""a'],
		['"\\', '" '],
		['"a\\\nb" c', '"  \n " c'],
		[`x = [${'='.repeat(70)}["]${'='.repeat(70)}] y`, `x = [${' '.repeat(143)}] y`]
	])
		assert.equal(Finder.luaMask(source), code, JSON.stringify(source));
});

test('a case is placed by its line, on one line too', () => {
	assert.deepEqual(
		Finder.luaItBlocks('\nit("a", f)\nit ("b", g)').map(({ start, text }) => [start, text]),
		[
			[2, 'it("a", f)'],
			[3, 'it ("b", g)']
		]
	);
	const line = 'it("a", function() for w in s:gmatch("x") do assert_eq(w, 1) end end)';
	assert.deepEqual(scan(line), [`1: ${line}`]);
});

test('a status written again before it is read is dropped', () => {
	const call = 'local ok = pcall(function() assert_true(x) end)';
	for (const next of ['ok = 1', 'local ok = 1', '  local a, ok = f()', 'ok, b = f()'])
		assert.deepEqual(dropped(call, next), [`1: ${call}`], next);
	for (const next of ['return ok == 1', 'ok2 = ok', 'f(ok, a == 1)', 'if ok then x = 1 end'])
		assert.deepEqual(dropped(call, next), [], next);
	assert.deepEqual(dropped(call, 'return ok == 1', 'ok = 1'), []);
});
