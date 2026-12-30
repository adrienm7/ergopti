// tools/test/mutation/tools/mutation-verdicts/mutants-boundaries.test.js

/**
 * ==============================================================================
 * MODULE: Where a Statement, a Value or a Call Ends
 * DESCRIPTION:
 * The boundaries of the Lua and AutoHotkey operators: a mutant that takes too
 * much or too little of a line only yields a file that does not load, and is
 * then never tested.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import mutantsModule from '../../../../mutation/mutants.cjs';

const { applyMutant, listMutants } = mutantsModule;

const show = (mutant) => `${mutant.original} -> ${mutant.replacement}`;
const only = (source, language, operator) =>
	listMutants(source, language)
		.filter((mutant) => mutant.operator === operator)
		.map(show);

test('Lua reads words as they are written', () => {
	assert.deepEqual(only('a = True b = AND', 'lua', 'boolean'), []);
	assert.deepEqual(only('a = True b = AND', 'lua', 'logic'), []);
});

test('or becomes and in AutoHotkey too', () => {
	assert.deepEqual(only('x := a or b', 'ahk', 'logic'), ['or -> and']);
});

test('a keyword before a minus makes it a sign', () => {
	for (const source of ['case -1:', 'throw -x', 'x := loop -x'])
		assert.deepEqual(only(source, 'ahk', 'sign'), ['- -> '], source);
});

test('a number with no finite value is left alone', () => {
	assert.deepEqual(only('x = 1e999', 'lua', 'number'), []);
});

test('a call takes the brackets it nests and the members of what it returns', () => {
	assert.deepEqual(only('f((a), b)', 'lua', 'statement'), ['f((a), b) -> do end']);
	assert.deepEqual(only('a().b()', 'lua', 'statement'), ['a().b() -> do end']);
});

test('a bare name or a call left open is no statement', () => {
	for (const source of ['x', 'x\ny = 1', 'f\n(', 'f(a\n) .. x'])
		assert.deepEqual(only(source, 'lua', 'statement'), [], source);
});

test('a brace closing a block opens the next statement on its line', () => {
	assert.deepEqual(only('if a {\n\tx := 1\n} G()', 'ahk', 'statement'), ['G() -> ']);
});

test('a block inside a table function closes before the next field', () => {
	// The name after the semicolon is a key of the table, never a statement.
	for (const body of ['', 'if y then end', 'do end', 'repeat until y']) {
		const source = `t = { function() ${body} end; v = 2 }`;
		assert.deepEqual(only(source, 'lua', 'assignment'), [`${source} -> do end`], source);
	}
	for (const body of ['if y then\nend', 'do\nend', 'repeat\nuntil y']) {
		const source = `t = { function()\n${body}\nx = 1\nend }`;
		assert.deepEqual(only(source, 'lua', 'assignment').slice(1), ['x = 1 -> do end'], source);
	}
});

test('a member is assigned through a call, an index or a method call', () => {
	for (const source of ['a(1).b = 2', 'a[1] = 2', 'a:b(1).c = 2'])
		assert.deepEqual(only(source, 'lua', 'assignment'), [`${source} -> do end`], source);
});

test('a semicolon ends a value', () => {
	assert.deepEqual(only('x = 1; g()', 'lua', 'assignment'), ['x = 1 -> do end']);
});

test('a value holding a function anywhere is not removed', () => {
	assert.deepEqual(only('a = x or function() end', 'lua', 'assignment'), []);
});

test('an AutoHotkey value goes on along its line and may start on the next', () => {
	const gone = (source) => only(source, 'ahk', 'assignment');
	assert.deepEqual(gone('x := a++'), ['x := a++ -> ']);
	assert.deepEqual(gone('x := a b'), ['x := a b -> ']);
	assert.deepEqual(gone('x :=\n!a'), ['x :=\n!a -> ']);
});

test('an AutoHotkey step or block on the next line ends a value', () => {
	const gone = (source) => only(source, 'ahk', 'assignment');
	assert.deepEqual(gone('x := a\n--i'), ['x := a -> ']);
	assert.deepEqual(gone('x := a\n{\n}'), ['x := a -> ']);
});

test('a hotstring whose trigger holds a bracket or a quote is left alone', () => {
	for (const line of [':*:(c)::Send("y")', '::d\'a::Send("y")'])
		assert.deepEqual(listMutants(line, 'ahk'), [], line);
});

test('Python is listed by its own operators', () => {
	assert.deepEqual(listMutants('f(a == 1)\n', 'python').map(show), [
		'f(a == 1) -> pass',
		'== -> !=',
		'1 -> 2'
	]);
});

test('a piece that is no token is put back exactly as given', () => {
	const mutant = { start: 2, end: 3, replacement: 'a' };
	assert.equal(applyMutant('"a+b"', mutant), '"aab"');
});

test('the words of a log line written without brackets are left alone', () => {
	for (const source of ['log "a"', "Logger.info 'a'", 'log [[a]]'])
		assert.deepEqual(only(source, 'lua', 'string'), [], source);
	assert.deepEqual(only('LogInfo "a"', 'ahk', 'string'), []);
	assert.deepEqual(only('say "a"', 'lua', 'string'), ['"a" -> ""']);
});

test('every string of a log call is wording, wherever it stands', () => {
	for (const source of ['log(-x, "a")', 'log(x.y, "a")'])
		assert.deepEqual(only(source, 'lua', 'string'), [], source);
});

test('a comparison or a joining after a log name is no call without brackets', () => {
	for (const source of ['x := log == y "a"', 'x := log . "a"'])
		assert.deepEqual(only(source, 'ahk', 'string'), ['"a" -> ""'], source);
});

test('a bracket left open assigns nothing, whatever the file starts with', () => {
	for (const source of ['= 1\nx[', '(= 1)\nx[', 'x['])
		assert.deepEqual(only(source, 'lua', 'assignment'), [], source);
});

test('names on lines of their own assign nothing', () => {
	assert.deepEqual(only('x\ny\nz = 1', 'lua', 'assignment'), ['z = 1 -> do end']);
});

test('a value takes a call written without brackets and stops at a closing brace', () => {
	assert.deepEqual(only('x = f "a"', 'lua', 'assignment'), ['x = f "a" -> do end']);
	assert.deepEqual(only('if a {\n\tx := 1 }', 'ahk', 'assignment'), ['x := 1 -> ']);
});
