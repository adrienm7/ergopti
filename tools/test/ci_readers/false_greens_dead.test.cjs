// tools/test/ci_readers/false_greens_dead.test.cjs

/**
 * ==============================================================================
 * MODULE: Dead Test Detection Tests
 * DESCRIPTION:
 * A test that asserts nothing, or that no run registers, is named: whatever its title and
 * its callback look like, and wherever the helper it leans on is defined.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { rel } = require('../../lib/repo-paths.cjs');
const { Finder, named, over, scannerOf } = require('./support/false_greens.cjs');

const ahk = over(Finder.findDeadTests, '.ahk');
const lua = over(Finder.findDeadTests, '.lua');
const EMPTY = ['Tried() {', '	X := 1', '}'];
const PROVED = ['Tried() {', '	AssertEqual(1, X)', '}'];

test('a registered body that asserts nothing is named where it is defined', () => {
	assert.deepEqual(ahk('', ...EMPTY, 'Test("a", Tried)'), ['2: Tried()']);
	const [finding] = Finder.findDeadTests(
		`${__dirname}/a.ahk`,
		[...EMPTY, 'Test("a", Tried)'].join('\n'),
		'.ahk'
	);
	assert.deepEqual(finding, {
		file: `${rel('tools.test')}/ci_readers/a.ahk`,
		line: 1,
		text: 'Tried()',
		detail: 'registered test body asserts nothing'
	});
});

test('an assertion or a throw makes a body real, whatever its case', () => {
	for (const line of ['Assert(X)', 'assertTrue (X)', 'throw Error("a")', 'if X', 'AssertThrows(F)'])
		assert.equal(
			ahk('Tried() {', `	${line}`, '}', 'Test("a", Tried)').length,
			line === 'if X' ? 1 : 0,
			line
		);
});

test('an assertion only written in a comment or a string proves nothing', () => {
	for (const line of [
		'; Assert(X)',
		'X := 1 ; Assert(X)',
		'X := "Assert(1)"',
		'/* Assert(X) */',
		'; throw'
	])
		assert.deepEqual(ahk('Tried() {', `	${line}`, '}', 'Test("a", Tried)'), ['1: Tried()'], line);
});

test('the title may be any expression, over several lines', () => {
	for (const title of ['"a" . Count', '"a, b"', 'Format("{} {}", A, B)', '"a"\n	. "b"'])
		assert.deepEqual(ahk(...EMPTY, ...`	Test(${title},\n		Tried)`.split('\n')), ['1: Tried()'], title);
});

test('a bound or wrapped callback is judged by the functions it names', () => {
	const runner = ['Run(F) {', '	F()', '}'];
	for (const callback of [
		'Tried.Bind(1)',
		'Tried.Bind("a", 2)',
		'() => Tried()',
		'(*) => Run(Tried)',
		'Run.Bind(Tried)'
	]) {
		const last =
			callback.startsWith('Tried') || callback === '() => Tried()' ? '1: Tried()' : '1: Tried()';
		assert.deepEqual(ahk(...EMPTY, ...runner, `Test("a", ${callback})`), [last], callback);
		assert.deepEqual(ahk(...PROVED, ...runner, `Test("a", ${callback})`), [], callback);
	}
	assert.deepEqual(ahk(...EMPTY, 'Test("a", () => AssertEqual(1, Tried()))'), []);
	assert.deepEqual(ahk(...EMPTY, 'Test("a", F.Tried)'), [], 'a member is no function of the file');
});

test('a callback nobody can read here is left alone', () => {
	assert.deepEqual(ahk(...EMPTY, 'Test("a", Unknown)', 'Test("a")', 'Test("a", '), []);
	assert.deepEqual(
		ahk(...EMPTY, '; Test("a", Tried)', 'X := Test("a", Tried)', 'Tests("a", Tried)'),
		[]
	);
});

test('one helper between the body and its assertion is followed, not two', () => {
	const body = ['Tried() {', '	First()', '}', 'Test("a", Tried)'];
	const first = (line) => ['First() {', `	${line}`, '}'];
	const second = ['Second() {', '	Assert(X)', '}'];
	assert.deepEqual(ahk(...body, ...first('Assert(X)')), []);
	assert.deepEqual(ahk(...body, ...first('Second()'), ...second), ['1: Tried()']);
	assert.deepEqual(ahk(...body, ...first('First()')), ['1: Tried()'], 'a helper of itself');
});

test('an arrow delegates once by itself, a bound name does not', () => {
	const chain = [
		'Tried() {',
		'	First()',
		'}',
		'First() {',
		'	Second()',
		'}',
		'Second() {',
		'	Assert(X)',
		'}'
	];
	assert.deepEqual(ahk(...chain, 'Test("a", (*) => Tried())'), []);
	assert.deepEqual(ahk(...chain, 'Test("a", Tried.Bind(1))'), ['1: Tried()']);
	assert.deepEqual(ahk(...chain, 'Test("a", First.Bind(1))'), []);
	assert.deepEqual(ahk(...chain, 'Test("a", Tried )'), ['1: Tried()']);
	assert.deepEqual(ahk('Zero() {', '	Tried()', '}', ...chain, 'Test("a", () => Zero())'), [
		'1: Zero()'
	]);
});

test('a helper named for its assertion may leave it to another one', () => {
	for (const name of ['_A_Expect', '_A_AssertShape', 'expected']) {
		const chain = [
			'Tried() {',
			`	${name}()`,
			'}',
			`${name}() {`,
			'	Child()',
			'}',
			'Test("a", Tried)'
		];
		assert.deepEqual(ahk(...chain, 'Child() {', '	Assert(X)', '}'), [], name);
		assert.deepEqual(ahk(...chain, 'Child() {', '	X := 1', '}'), ['1: Tried()'], name);
	}
});

test('a helper handed over by name is followed', () => {
	assert.deepEqual(
		ahk('Tried() {', '	Run(Body)', '}', 'Body() {', '	Assert(X)', '}', 'Test("a", Tried)'),
		[]
	);
});

test('a callback defined in the function that registers it is found', () => {
	const inner = (line) => [
		'Register() {',
		'	Tried() {',
		`		${line}`,
		'	}',
		'	Test("a", Tried)',
		'}',
		'Register()'
	];
	assert.deepEqual(ahk(...inner('X := 1')), ['2: Tried()']);
	assert.deepEqual(ahk(...inner('Assert(X)')), []);
});

test('of two functions of one name, the one no other holds is judged', () => {
	const held = ['Holder() {', '	Tried() {', '		X := 1', '	}', '}'];
	assert.deepEqual(ahk(...held, ...PROVED, 'Test("a", Tried)'), []);
});

test('a registration in a function that no file calls is named', () => {
	for (const line of ['Test("a", Tried)', 'Test(Name, Tried)', "Test('a', Tried)"]) {
		const register = [...PROVED, 'Register(Name) {', `	${line}`, '}'];
		assert.deepEqual(ahk(...register), [`5: ${line}`], line);
		for (const call of [
			'Register("a")',
			'Register("a") ; why',
			'Register("a",\n	2)',
			'for A in B\n	Register(A)'
		])
			assert.deepEqual(ahk(...register, ...call.split('\n')), [], call);
	}
	const [finding] = Finder.findDeadTests('/a.ahk', 'Register() {\n\tTest("a", F)\n}', '.ahk');
	assert.equal(finding.detail, 'Test() sits in Register(), which no file calls at top level');
	assert.deepEqual(ahk('Register() {', '	; Test("a", F)', '	X := Test("a", F)', '}'), []);
});

test('the helpers and calls of the other files of the suite count', (t) => {
	const suite = scannerOf(t, {
		'unit/helpers.ahk': [
			'Shared() {',
			'	Assert(X)',
			'}',
			'Hollow() {',
			'	X := 1',
			'}',
			'Register("a")'
		],
		'unit/more.ahk': [
			'Shared() {',
			'	X := 1',
			'}',
			'#Include %A_ScriptDir%/fixtures/deep/kept.ahk',
			'#Include %A_ScriptDir%\\fixtures\\kept_too.ahk'
		],
		'fixtures/deep/kept.ahk': ['Kept() {', '	Assert(X)', '}'],
		'fixtures/kept_too.ahk': ['KeptToo() {', '	Assert(X)', '}'],
		'fixtures/child.ahk': ['Child() {', '	Assert(X)', '}', 'Alone("a")'],
		'unit/notes.txt': ['Text() {', '	Assert(X)', '}']
	});
	const scan = (...lines) => named(suite.findDeadTests('/a.ahk', lines.join('\n'), '.ahk'));
	const calling = (name) => scan('Tried() {', `	${name}()`, '}', 'Test("a", Tried)');
	for (const name of ['Shared', 'Kept', 'KeptToo']) assert.deepEqual(calling(name), [], name);
	for (const name of ['Child', 'Text', 'Hollow'])
		assert.deepEqual(calling(name), ['1: Tried()'], name);
	assert.deepEqual(scan('', 'Test("a", Hollow)'), ['2: Hollow()'], 'a body of another file');
	assert.deepEqual(scan('Register(N) {', '	Test(N, Shared)', '}'), []);
	assert.deepEqual(scan('Alone(N) {', '	Test(N, Shared)', '}'), ['2: Test(N, Shared)']);
});

test('an empty Lua case is named, over one line or several', () => {
	for (const empty of [
		'it("a", function() end)',
		"h.it('a', function( ) end )",
		'it("a", function()\nend)',
		'it("a (b, c)", function()\n  -- later: h.assert_true(x)\nend)',
		'it(\n"a", function() --[[ later ]] end)'
	])
		assert.deepEqual(lua('', '  x()', ...empty.split('\n')), [`3: ${empty.split('\n')[0]}`], empty);
	assert.equal(
		Finder.findDeadTests('/a.lua', 'it("a", function() end)', '.lua')[0].detail,
		'empty test body'
	);
	assert.deepEqual(lua('it("a", function() end)', '', "it('b', function() end)").length, 2);
	assert.deepEqual(lua('it("a", function()\r', 'end)\r'), ['1: it("a", function()']);
	for (const real of [
		'it("a", function() f() end)',
		'-- it("a", function() end)',
		'emit("a", function() end)',
		'it("a", function(x) end)'
	])
		assert.deepEqual(lua(real), [], real);
});
