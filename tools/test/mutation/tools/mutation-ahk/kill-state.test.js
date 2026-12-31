// tools/test/mutation/tools/mutation-ahk/kill-state.test.js

/**
 * ==============================================================================
 * MODULE: The Statements A Kill Depends On
 * DESCRIPTION:
 * A kill lasts while the test that gave it and what this one names stay the same.
 * How a file is cut into statements, and what each one defines and uses, decides it:
 * read wrong, a kill outlives a changed helper or is given up for nothing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import test from 'node:test';

import { readKillStates, splitStatements } from '../../../../mutation/ahk-kill-state.cjs';

/** What each statement of some lines defines, after a « ! » for one that runs at load. */
const defined = (...lines) =>
	splitStatements(lines.join('\n'))
		.slice(1)
		.map(({ loads, defines }) => `${loads ? '!' : ''}${defines.join(',')}`);

test('a definition, a test and what runs at load are told apart', () => {
	assert.deepEqual(defined('Class Box {', '}'), ['box']);
	assert.deepEqual(defined('F(A) {', '\treturn A', '}'), ['f']);
	assert.deepEqual(defined('F(A) => A'), ['f']);
	assert.deepEqual(defined('Test("a", () => (X := 1))'), ['']);
	assert.deepEqual(defined('SetUp("a")'), ['!']);
	assert.deepEqual(defined('Test := 1'), ['!test'], 'a variable of that name registers nothing');
	assert.deepEqual(defined('F(A'), ['!'], 'one cut before its end defines nothing');
});

test('every variable a statement gives something to is one it defines', () => {
	assert.deepEqual(defined('global A, B := 1'), ['!a,b']);
	assert.deepEqual(
		defined('global A := F(C, D), B'),
		['!a,b'],
		'what a call is given is only read'
	);
	assert.deepEqual(defined('global A := F(C'), ['!a'], 'one cut before its end');
	assert.deepEqual(defined('X := 1, Y := 2'), ['!x,y']);
	assert.deepEqual(defined('A.B := C'), ['!a']);
	assert.deepEqual(defined('A["k"] := C + D'), ['!a']);
	assert.deepEqual(defined('SetUp(Z := 2, W)'), ['!z']);
	assert.deepEqual(defined('G("x".Length, 1)'), ['!']);
});

test('a name that is only read is given nothing', () => {
	for (const line of [
		'for Row in [["one", 1]]',
		'SetUp(Row[1], Row.Name, Row[1].Name)',
		'SetUp(A_ScriptDir . "/shop.txt")',
		'SetUp(Label . Text, Label [1])',
		'SetUp(Report.Bind(1))',
		'SetUp(A == 1 or [A] is Array)'
	])
		assert.deepEqual(defined(line), ['!'], line);
});

test('a value, a step or a method called on it gives something to a name', () => {
	for (const line of [
		'Box := 1',
		'Box .= "a"',
		'Box["a"].Size := 1',
		'Box.Sizes[1][2] += 1',
		'Box.Push(1)',
		'Box.Owner.Clear()',
		'Box["a"](1)',
		'Box[Bind](1)',
		'SetUp(Box.Bind(1).Call())',
		'SetUp(Box++)',
		'SetUp(--Box.Size)'
	])
		assert.deepEqual(defined(line), ['!box'], line);
	assert.deepEqual(defined('X := A', '++B'), ['!x,b'], 'a step is for the name of its line');
	assert.deepEqual(defined('Box'), ['!']);
	assert.deepEqual(defined('Box['), ['!'], 'one cut before its end');
});

test('every way to assign gives something to a name', () => {
	const signs = ':= += -= *= /= //= .= |= &= ^= >>= <<= >>>= ??='.split(' ');
	for (const sign of signs) assert.deepEqual(defined(`Box ${sign} 1`), ['!box'], sign);
});

test('a word of the language is given nothing by the step that follows it', () => {
	const words =
		'as and contains false in is isset not or super true unset break case catch continue else ' +
		'finally for global goto if local loop return static switch throw try until while';
	for (const word of words.split(' '))
		assert.deepEqual(defined(`SetUp(1 ${word} ++Count)`), ['!count'], word);
});

test('a statement starts with a name at column 0 outside every bracket', () => {
	const count = (...lines) => splitStatements(lines.join('\n')).length - 1;
	assert.equal(count('A := 1', 'B := A'), 2);
	assert.equal(count('A := A', 'B()'), 2, 'the last word of a line opens nothing');
	assert.equal(count('G(', 'A,', 'B)'), 1);
	assert.equal(count('F() {', '\tA := 1', '}', '1 + 2', '"text"'), 1);
	assert.equal(count('\tA := 1'), 0);
	assert.equal(count('\uFEFFA := 1'), 1);
});

test('a statement uses the names it writes, not the members of others', () => {
	const [, { uses }] = splitStatements('F(A) => A.B + "text" . C + 12');
	assert.deepEqual([...uses].sort(), ['a', 'c', 'f']);
});

test('what stands before the first statement has a state of its own', () => {
	const digest = (text) => createHash('sha256').update(text).digest('hex');
	const states = (text) => splitStatements(text).map(({ loads, state }) => [loads, state]);
	assert.deepEqual(states('; one\nF() => 1\n'), [
		[true, digest('; one\n')],
		[false, digest('F() => 1\n')]
	]);
	assert.deepEqual(states('#Requires AutoHotkey v2.0\nF() => 1\n')[0], [
		true,
		digest('#Requires AutoHotkey v2.0\n')
	]);
	assert.deepEqual(states('; alone\n'), [[true, digest('; alone\n')]]);
});

const RUNNER = 'run_all.ahk';
const TEST = 'unit/test_a.ahk';

/** What the kills of a suite depend on, whose files and fixtures are changed. */
function statesOf(files = {}, fixtures = {}, always = []) {
	const texts = {
		[RUNNER]: 'RunTests()\n',
		[TEST]: 'Test("a", () => Helper())\n',
		'unit/test_b.ahk': 'Helper() {\n}\nTest("b", () => 1)\n',
		...files
	};
	const named = new Map(Object.entries(fixtures));
	return readKillStates(new Map(Object.entries(texts)), RUNNER, always, named);
}

/** The state of the killing test over it. */
const stateOf = (...suite) => statesOf(...suite).state(TEST);

// A table of cases of another test, and a killing test with the same everyday words.
const TABLE = (rows) => `for Row in [${rows}]\n\tTest("case " . Row[1], Check.Bind(Row[2]))\n`;
const LOOPS = 'Test("a", Loop)\nLoop() {\n\tfor Row in [1]\n\t\tHelper(Row)\n}\n';
const withTable = (rows) => ({ [TEST]: LOOPS, 'unit/test_table.ahk': TABLE(rows) });

test('one more row in a table of cases ends no other kill', () => {
	assert.equal(stateOf(withTable('["one", 1]')), stateOf(withTable('["one", 1], ["two", 2]')));
});

test('the state an earlier tool gave is told as it was', () => {
	const former = (files) => statesOf(files).former(TEST);
	assert.notEqual(former(withTable('["one", 1]')), former(withTable('["one", 1], ["two", 2]')));
	// The digest that tool wrote for this suite.
	assert.equal(
		former(withTable('["one", 1]')),
		'27c18295260a53191e29f79db7ef9f2a3e96189cdd482371bad238ad721711ad'
	);
	assert.equal(former({}), statesOf().state(TEST), 'the same where it read nothing wrong');
	const [, { formerly }] = splitStatements('SetUp(A . "x", B[1], C, D == 1, E := 2)');
	assert.deepEqual(formerly, ['a', 'b', 'e'], 'a text joined and a row read counted');
});

test('the statements behind a kill are named by file and first line', () => {
	const states = statesOf({ 'unit/test_kept.ahk': 'SetUp(1)\n' }, {}, ['unit/test_kept.ahk']);
	const labels = (list) =>
		list.map(([label, state]) => (assert.match(state, /^[0-9a-f]{64}$/), label));
	assert.deepEqual(labels(states.shared()), [
		'run_all.ahk « its first lines »',
		'run_all.ahk « RunTests() »',
		'unit/test_kept.ahk « its first lines »',
		'unit/test_kept.ahk « SetUp(1) »'
	]);
	assert.deepEqual(labels(states.own(TEST)), [
		'unit/test_a.ahk « its first lines »',
		'unit/test_a.ahk « Test("a", () => Helper()) »',
		'unit/test_b.ahk « Helper() { »'
	]);
	const helped = { 'unit/test_kept.ahk': 'Helper()\n' };
	const both = statesOf(helped, {}, ['unit/test_kept.ahk']);
	assert.ok(labels(both.shared()).includes('unit/test_b.ahk « Helper() { »'));
	assert.deepEqual(
		labels(both.own(TEST)),
		['unit/test_a.ahk « its first lines »', 'unit/test_a.ahk « Test("a", () => Helper()) »'],
		'what every kill needs is not named again'
	);
	const long = statesOf({ [TEST]: `Test("${'a'.repeat(200)}", 1)\n` }).own(TEST)[1][0];
	assert.equal(long, `unit/test_a.ahk « Test("${'a'.repeat(84)} »`);
});

test('a helper that sets a variable of the driver does not own it', () => {
	const over = (value) =>
		stateOf({
			'../code.ahk': 'global Speed := 0\n',
			[TEST]: 'Test("a", () => Speed)\n',
			'support/fast.ahk': `Speed := ${value}\n`
		});
	assert.equal(over(1), over(2));
	const owned = (value) =>
		stateOf({ [TEST]: 'Test("a", () => Speed)\n', 'support/fast.ahk': `Speed := ${value}\n` });
	assert.notEqual(owned(1), owned(2), 'one only a helper sets is its own');
});

test('what a file every runner keeps does at load counts, its tests do not', () => {
	const kept = (text) => stateOf({ 'unit/test_kept.ahk': text }, {}, ['unit/test_kept.ahk']);
	assert.notEqual(kept('SetUp(1)\n'), kept('SetUp(2)\n'));
	assert.equal(kept('Test("k", () => 1)\n'), kept('Test("k", () => 2)\n'));
	assert.equal(kept('K() {\n\treturn 1\n}\n'), kept('K() {\n\treturn 2\n}\n'));
});

/** Whether the state follows the text of a fixture, for a killing test of these lines. */
const follows = (name, lines, more = {}, files = {}) => {
	const over = (text) =>
		stateOf({ [TEST]: `${lines.join('\n')}\n`, ...files }, { [name]: [text], ...more });
	return over('one') !== over('two');
};

test('a fixture counts for the test that names it, not for one whose comment does', () => {
	assert.ok(follows('child.ahk', ['Test("a", () => Run("Child.ahk"))']));
	assert.ok(!follows('child.ahk', ['Test("a", () => Run("other.ahk"))']));
	assert.ok(!follows('child.ahk', ['Test("a", () => (', '\t; like child.ahk', '\t1))']));
	assert.ok(follows('child.ahk', ['Test("a", () => (', '\t; as before', '\tRun("child.ahk")))']));
});

test('a fixture counts for the test whose child script includes it, by any path', () => {
	const lines = ['Test("a", () => Run("child.ahk"))'];
	for (const include of ['inner.ahk', '..\\support\\inner.ahk', '"../support/inner.ahk"'])
		assert.ok(follows('inner.ahk', lines, { 'child.ahk': [`#Include ${include}\n`] }), include);
});

test('two fixtures of one name count apart', () => {
	const over = (...texts) =>
		stateOf({ [TEST]: 'Test("a", () => Run("child.ahk"))\n' }, { 'child.ahk': texts });
	assert.notEqual(over('ab', 'c'), over('a', 'bc'));
});

test('a fixture only the driver or the runner names decides no test', () => {
	const files = { '../code.ahk': 'Code() => "child.ahk"\n', [RUNNER]: 'RunTests("child.ahk")\n' };
	const lines = ['Test("a", () => Code())'];
	assert.ok(!follows('child.ahk', lines, {}, files));
});
