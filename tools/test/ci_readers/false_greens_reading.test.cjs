// tools/test/ci_readers/false_greens_reading.test.cjs

/**
 * ==============================================================================
 * MODULE: False-Green Scanner Reading Tests
 * DESCRIPTION:
 * How find-false-greens.cjs reads a source before it judges it: what is code, where a
 * function, a block or a statement ends, and which function a line is in.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { Finder } = require('./support/false_greens.cjs');

test('strings and comments are no code of a line', () => {
	for (const [line, code] of [
		['X := 1', 'X := 1'],
		['X := "a;b}" . Y ; {"', 'X :=  . Y '],
		["X := 'a\"b' . Y", 'X :=  . Y'],
		['X := "a\'b" . Y', 'X :=  . Y'],
		['X := "a`"b" . Y', 'X :=  . Y'],
		['X := "a``" . Y', 'X :=  . Y'],
		['X := `n', 'X := `n'],
		['', '']
	])
		assert.equal(Finder.ahkStructuralCode(line), code, line);
});

test('a continuation section is data, up to the line that closes it', () => {
	const data = (...lines) => Finder.ahkContinuationLines(lines).map(Number).join('');
	assert.equal(data('X := "', '(', 'a', ' ) b', 'c'), '00100');
	assert.equal(data('\t( LTrim Join', 'a', '\t)"', 'b'), '0100');
	assert.equal(data('(', 'a', '(', ')', 'b'), '01100');
	assert.equal(data('(X)', 'a'), '00');
	assert.equal(data('(X', 'a'), '00');
	assert.equal(data('F(', 'a'), '00');
	assert.equal(data('( LTrim(', 'a'), '00');
	assert.equal(data('( LTrim)', 'a'), '00');
});

test('block comments and continuation data are blank', () => {
	const code = (...lines) => Finder.ahkCodeLines(lines);
	assert.deepEqual(code('/* a', 'b', '*/', 'c'), ['', '', '', 'c']);
	assert.deepEqual(code('  /* a', 'b */', 'c'), ['', '', 'c']);
	assert.deepEqual(code('/* a */', 'b'), ['', 'b']);
	assert.deepEqual(code('/*/', 'b', ' */ ', 'c'), ['', '', '', 'c']);
	assert.deepEqual(code('/* a', '*/ b', 'c'), ['', '', 'c']);
	assert.deepEqual(code('/* a', 'b */ c', 'd'), ['', '', '']);
	assert.deepEqual(code('/* a */ b', 'c'), ['', '']);
	assert.deepEqual(code('X := 1 /* a', 'b'), ['X := 1 /* a', 'b']);
	assert.deepEqual(code('  ; a', '(', 'b', ')', 'c "d"'), ['', '(', '', ')', 'c ']);
});

test('a call is read to its closing bracket, argument by argument', () => {
	const call = (...lines) => Finder.ahkCall(lines, 0);
	assert.deepEqual(call('F(a, G(b, c), [d, e], {f: 1, g: 2}) + 1'), {
		given: ['a', ' G(b, c)', ' [d, e]', ' {f: 1, g: 2}'],
		line: 0,
		col: 35,
		after: '+ 1'
	});
	assert.deepEqual(call('  F(', 'a,', '(b)', ')  '), {
		given: [' a', ' (b) '],
		line: 3,
		col: 1,
		after: ''
	});
	assert.deepEqual(call('x) F(a)'), { given: ['a'], line: 0, col: 7, after: '' });
	assert.deepEqual(Finder.ahkCall(['F(a)', 'G(b)'], 1).given, ['b']);
	assert.equal(call('F(a', 'b'), null);
});

test('a block ends with its own brace, or with the source', () => {
	const end = (code, line = 0, col = 0) => Finder.ahkBlockEnd(code, line, col);
	assert.deepEqual(end(['{ {a} } b']), { line: 0, col: 7 });
	assert.deepEqual(end(['} {', '{', '}', '  } }'], 0, 1), { line: 3, col: 3 });
	assert.deepEqual(end(['{ }', 'x { }'], 1), { line: 1, col: 5 });
	assert.deepEqual(end(['{', 'ab']), { line: 1, col: 2 });
});

test('a statement ends where nothing carries it on', () => {
	const end = (...code) => Finder.ahkStatementEnd(code, { line: 0, col: 0 });
	assert.deepEqual(end('F()', 'G()'), { line: 0, col: 3 });
	assert.deepEqual(end('F('), { line: 0, col: 2 });
	assert.deepEqual(end('F()', '', ''), { line: 0, col: 3 });
	for (const [open, close] of ['()', '[]', '{}'])
		assert.deepEqual(end(`F${open}`, 'a', `b${close}`, 'c'), { line: 2, col: 2 });
	assert.deepEqual(end('F([{', '})', ']', 'c'), { line: 2, col: 1 });
	for (const next of [', a', '. a', '? a', ': a', '&& a', '|| a', 'and a', 'OR a', 'is a', 'in a'])
		assert.deepEqual(end('F()', '', next, 'G()'), { line: 2, col: next.length }, next);
	for (const next of [
		'contains a',
		'+ a',
		'- a',
		'* a',
		'/ a',
		'< a',
		'> a',
		'= a',
		'! a',
		'^ a',
		'~ a',
		'| a',
		'& a'
	])
		assert.deepEqual(end('F()', next, 'G()'), { line: 1, col: next.length }, next);
	for (const next of ['.5', ':= a', '++a', '--a', 'order()', 'island()', 'a, b'])
		assert.deepEqual(end('F()', next), { line: 0, col: 3 }, next);
	assert.deepEqual(Finder.ahkStatementEnd([') F(', 'a)'], { line: 0, col: 1 }), {
		line: 1,
		col: 2
	});
});

const NESTED = [
	'Outer(A, B := 1) {',
	'	if (A) {',
	'		X := "}"',
	'	}',
	'	Inner() {',
	'		Y := 1',
	'	}',
	'	; }',
	'	Z := 1',
	'}',
	'Call(1)',
	'Wide(A,',
	'	B := Map()) {',
	'	Z := 2',
	'}',
	'One() { X := {a: 1} }',
	'Arrow(A) => A',
	'Loop(3) {',
	'}'
];

test('each function of a source is found, whatever holds it', () => {
	const source = NESTED.join('\n');
	const all = Finder.ahkAllFunctionBlocks(source);
	assert.deepEqual([...all.keys()].sort(), ['Inner', 'One', 'Outer', 'Wide']);
	assert.deepEqual(
		['Outer', 'Inner', 'Wide', 'One'].map((name) => [all.get(name).start, all.get(name).end]),
		[
			[1, 10],
			[5, 7],
			[12, 15],
			[16, 16]
		]
	);
	assert.equal(all.get('Inner').text, NESTED.slice(4, 7).join('\n'));
	assert.deepEqual(
		Finder.ahkFunctionBlocks(source).map(({ name }) => name),
		['Outer', 'Wide', 'One']
	);
	assert.equal(Finder.ahkAllFunctionBlocks(NESTED.join('\r\n')).get('Inner').end, 7);
});

test('of two functions of one name, the first is kept', () => {
	const all = Finder.ahkAllFunctionBlocks('F() {\n}\nF() {\n}');
	assert.equal(all.get('F').start, 1);
});

test('a control block is no function, however it is written', () => {
	for (const word of [
		'if',
		'Else',
		'while',
		'for',
		'loop',
		'TRY',
		'catch',
		'finally',
		'switch',
		'case',
		'until',
		'return'
	])
		assert.equal(Finder.ahkAllFunctionBlocks(`${word} (X) {\n}`).size, 0, word);
});

test('each line knows the innermost function that holds it', () => {
	const owners = Finder.ahkEnclosingFunction(NESTED.join('\n'));
	assert.deepEqual(owners.slice(0, 11), [
		null,
		'Outer',
		'Outer',
		'Outer',
		'Outer',
		'Inner',
		'Inner',
		'Outer',
		'Outer',
		'Outer',
		null
	]);
	assert.deepEqual(owners.slice(11), [null, 'Wide', 'Wide', 'Wide', null, null, null, null]);
});

test('the braces and functions of a child script are not those of its writer', () => {
	const source = ['F() {', '	X := "', '(', 'Child() {', '}', '}}', ')"', '	Y := 1', '}', 'G()'].join(
		'\n'
	);
	const all = Finder.ahkAllFunctionBlocks(source);
	assert.deepEqual([all.get('F').end, all.get('Child').start, all.get('Child').end], [9, 4, 5]);
	assert.deepEqual(Finder.ahkEnclosingFunction(source).slice(1), [...Array(8).fill('F'), null]);
});

test('a source calls outside any function what no function holds', () => {
	const called = Finder.ahkTopLevelCalls(
		[
			'First()',
			'  Second(1, "a") ; why',
			'Third(1,',
			'	2)',
			'Defined(A) {',
			'	Held()',
			'}',
			'Arrow(A) => Other(A)',
			'X := Assigned()',
			'Chained(1).Next()',
			'for V in L {',
			'	Looped(V)',
			'}',
			'; Commented()',
			'"',
			'(',
			'Written()',
			')"',
			'Unclosed('
		].join('\r\n')
	);
	assert.deepEqual([...called], ['First', 'Second', 'Third', 'Looped']);
});

test('the comments and strings of Lua are blank, each place kept', () => {
	for (const [source, code] of [
		['a -- b\nc', 'a     \nc'],
		['a -- b', 'a     '],
		['a - b', 'a - b'],
		['a --[[b\nc]] d', 'a      \n    d'],
		['a --[==[b]]c]==] d', 'a                d'],
		['a --[[b', 'a      '],
		['x = [[b"\n]] c', 'x = [   \n ] c'],
		['x = [=[b]]]=] c', 'x = [       ] c'],
		['t[1] = "a" .. \'b"\'', 't[1] = " " .. \'  \''],
		['"a\\"b" c', '"    " c'],
		['"a\nb" c', '" \nb"  '],
		['"a', '" '],
		["'a\\\\' b", "'   ' b"],
		['a --[b\nc', 'a     \nc']
	])
		assert.equal(Finder.luaMask(source), code, JSON.stringify(source));
});

test('a Lua bracket is closed by its own', () => {
	assert.equal(Finder.luaCloseParen('f(a(b)c)d)', 1), 8);
	assert.equal(Finder.luaCloseParen('(f)(a', 3), 5);
});

test('a Lua case ends with its own block', () => {
	const cases = (...lines) =>
		Finder.luaItBlocks(lines.join('\n')).map(({ start, text }) => [start, text.split('\n').length]);
	assert.deepEqual(
		cases(
			'describe("a", function()',
			'  it("one", function()',
			'    for a in b do',
			'      if a then c() end',
			'    end',
			'    repeat d() until e',
			'  end)',
			'  h.it("two", function() f() end)',
			'  g()',
			'  it("three", function()',
			'    h()'
		),
		[
			[2, 6],
			[8, 1],
			[10, 2]
		]
	);
	assert.deepEqual(cases('visit(a)', 'x = 1'), []);
});

test('a Lua block ends with its own keyword, whatever opened it', () => {
	const end = (code, from = 0) => {
		const at = Finder.luaBlockEnd(code, from);
		return code.slice(at);
	};
	for (const inner of [
		'x()',
		'for a in b do c() end',
		'while a do b() end',
		'do a() end',
		'repeat a() until b',
		'if a then b() end',
		'if a then b() elseif c then d() elseif e\nthen f() else g() end',
		'local ending, done = function() end, 1'
	])
		assert.equal(end(`function() ${inner} end) y() end`), 'end) y() end', inner);
	assert.equal(end('end function() end z', 3), 'end z');
	assert.equal(end('function() x()'), '');
});
