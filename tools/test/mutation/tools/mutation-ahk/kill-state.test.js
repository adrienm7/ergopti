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

import { killStates, splitStatements } from '../../../../mutation/ahk-kill-state.cjs';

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
	assert.deepEqual(defined('global A, B := 1'), ['!global,a,b']);
	assert.deepEqual(defined('X := 1, Y := 2'), ['!x,y']);
	assert.deepEqual(defined('A.B := C'), ['!a']);
	assert.deepEqual(defined('A["k"] := C + D'), ['!a']);
	assert.deepEqual(defined('SetUp(Z := 2, W)'), ['!z']);
	assert.deepEqual(defined('G("x".Length, 1)'), ['!']);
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

/** The state of the killing test over a suite, whose files and fixtures are changed. */
function stateOf(files = {}, fixtures = {}, always = []) {
	const texts = {
		[RUNNER]: 'RunTests()\n',
		[TEST]: 'Test("a", () => Helper())\n',
		'unit/test_b.ahk': 'Helper() {\n}\nTest("b", () => 1)\n',
		...files
	};
	const named = new Map(Object.entries(fixtures));
	return killStates(new Map(Object.entries(texts)), RUNNER, always, named)(TEST);
}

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
