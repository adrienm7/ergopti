// tools/test/ci_readers/false_greens_witness.test.cjs

/**
 * ==============================================================================
 * MODULE: Swallowed Failure Detection Tests
 * DESCRIPTION:
 * Windows only: a throw judged by its message, which may be empty, and an assertion inside
 * a try that has no handler, whose failure AutoHotkey discards.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const test = require('node:test');
const { Finder, ROOT, named, over, scannerOf } = require('./support/false_greens.cjs');

const witness = over(Finder.findMessageWitnesses, '.ahk');
const bare = over(Finder.findBareTryAssertions, '.ahk');
/** A caught message, then a verdict, in one function. */
const judged = (verdict, target = 'X') =>
	witness(
		'Tried() {',
		'	try F()',
		'	catch as E',
		`		${target} := E.Message`,
		...verdict.split('\n').map((line) => `	${line}`),
		'}'
	);

test('a throw judged by its message alone is named where the message is kept', () => {
	assert.deepEqual(
		Finder.findMessageWitnesses(
			path.join(ROOT, 'a/b.ahk'),
			'T() {\n\ttry F()\n\tcatch as E\n\t\tX := E.Message\n\tAssert(X == "")\n}'
		),
		[
			{
				file: 'a/b.ahk',
				line: 4,
				text: 'X := E.Message',
				detail: '"X" holds only E.Message — an Error("") reads as "did not throw"'
			}
		]
	);
	for (const verdict of [
		...['==', '=', '!==', '!=', '<>'].flatMap((sign) => [
			`return X ${sign} ""`,
			`return ""${sign}X`
		]),
		'AssertEqual("", X)',
		'AssertEqual( X , "", "a")',
		'AssertEqual(Bad ? "refused" : "", X)',
		'AssertEqual(Good ? "" : "refused", X, "a")',
		'Assert(X)',
		'AssertTrue(!X, "a")',
		'AssertFalse( X )',
		'N := StrLen(X)',
		'if X',
		'if (!X) {',
		'if ! X {'
	])
		assert.deepEqual(judged(verdict), ['4: X := E.Message'], verdict);
});

test('a verdict that an empty message fails, or on another value, is none', () => {
	for (const verdict of [
		'AssertContains(X, "a")',
		'AssertEqual("a", X)',
		'; Assert(X == "")',
		'Assert(XX == "")',
		'Assert(X.Y == "")',
		'Assert(Y.X == "")',
		'Assert(X[1] == "")',
		'if X = 1',
		'N := StrLen(XY)',
		'AssertThrows(X)',
		'X := 1'
	])
		assert.deepEqual(judged(verdict), [], verdict);
});

test('each spelling of the catch is read', () => {
	const kept = (...lines) => witness('Tried() {', ...lines, '	Assert(X == "")', '}');
	for (const lines of [
		['	catch as E {', '		X := E.Message', '	}'],
		['	} catch as E {', '		Y := {a: 1}', '		X := E.Message', '	}'],
		['	Catch ValueError As E', '', '		; why', '		X := E.Message'],
		['	catch as E {', '		if E {', '			Y := 1', '		}', '		X := E.Message ; why', '	}'],
		['	catch as E', '		Y := 1, X := E.Message'],
		['	catch as E { X := E.Message }'],
		['	catch as E', '		X:=E.Message ']
	])
		assert.equal(kept(...lines).length, 1, lines.join(' / '));
	for (const lines of [
		['	catch as E', '		Y := 1', '	X := E.Message'],
		['	catch as E {', '		Y := 1', '	}', '	X := E.Message'],
		['	catch as E', '		X := Err.Message'],
		['	catch as E', '		X := E.Message . "."'],
		['	catch as E', '		X := "a" . E.Message'],
		['	catch', '		X := E.Message'],
		['	; catch as E', '		X := E.Message'],
		['	Catcher("as E")', '		X := E.Message'],
		['	catch as E {', '		; X := E.Message', '	}']
	])
		assert.deepEqual(kept(...lines), [], lines.join(' / '));
	assert.deepEqual(witness('Assert(X == "")', 'catch as E'), []);
	assert.equal(
		witness('Assert(X == "")', 'catch as E X := E.Message').length,
		1,
		'on the last line'
	);
});

test('a state set in the catch is the witness', () => {
	const kept = (flag) =>
		witness('catch as E {', `	${flag}`, '	X := E.Message', '}', 'Assert(X == "")').length;
	for (const flag of ['Caught := true', 'State["thrown"] := True', 'F.Thrown:=true'])
		assert.equal(kept(flag), 0, flag);
	for (const flag of [
		'Caught := false',
		'Caught := trueish',
		'; Caught := true',
		'Y := "Z := true"',
		'Y := 1'
	])
		assert.equal(kept(flag), 1, flag);
	assert.equal(
		witness('catch as E', '	X := E.Message', 'Caught := true', 'Assert(X == "")').length,
		1,
		'after it'
	);
});

test('a local is judged in its function, a member anywhere', () => {
	const apart = (target, read) =>
		witness(
			'One() {',
			'	catch as E',
			`		${target} := E.Message`,
			'}',
			'Two() {',
			`	Assert(${read} == "")`,
			'}'
		).length;
	assert.equal(apart('X', 'X'), 0);
	assert.equal(apart('this.Failure', 'Fixture.Failure'), 1);
	assert.equal(apart('this.Failure', 'Fixture.Failures'), 0);
	assert.equal(apart('State["failure"]', 'Other["failure"]'), 1);
	assert.equal(apart('State["failure"]', 'Other["f.ilure"]'), 0);
	assert.equal(apart('this.Failure', 'this.Failure.Text'), 0);
	assert.equal(apart('this.Failure', 'Failure'), 0);
	assert.equal(apart('A.B', 'AXB'), 0, 'the dot is a dot');
	assert.equal(
		witness('catch as E', '	X := E.Message', 'Two() {', '	Assert(X == "")', '}').length,
		1,
		'outside any function'
	);
	assert.equal(
		witness('Two() {', '	Assert(X == "")', '	catch as E', '		X := E.Message', '}').length,
		1,
		'before it'
	);
});

test('each message kept is named', () => {
	assert.deepEqual(
		witness(
			'T() {',
			'	catch as E {',
			'		X := E.Message',
			'		Y := E.Message',
			'		Z := E.Message',
			'	}',
			'	Assert(X == "")',
			'	Assert(Z == "")',
			'}'
		),
		['3: X := E.Message', '5: Z := E.Message']
	);
});

test('an assertion in a try without a handler is named', () => {
	assert.deepEqual(Finder.findBareTryAssertions(path.join(ROOT, 'a/b.ahk'), '\n\ttry Assert(X)'), [
		{
			file: 'a/b.ahk',
			line: 2,
			text: 'try Assert(X)',
			detail: 'bare try is an empty catch — a failed assertion in its body is swallowed'
		}
	]);
	for (const lines of [
		['try Assert(X)', 'Clean()'],
		['Try AssertEqual(1,', '	X)', 'Clean()'],
		['try', '', '	Assert(X)', 'Clean()'],
		['try {', '	Assert(X)', '}', 'Clean()'],
		['try', '{', '	F()', '	Assert(X)', '}'],
		['try F()', '	&& Assert(X)', 'Clean()'],
		['try { Assert(X) }'],
		['F() { try Assert(X)', '}'],
		['{ } try Assert(X)'],
		['try if X {', '	Assert(X)', '}', 'Clean()'],
		['try _K_AssertRefused(X)'],
		['try K_ExpectOne (X)'],
		['try Expect(X)']
	])
		assert.deepEqual(bare(...lines).length, 1, lines.join(' / '));
});

test('a try with a handler, or that asserts nothing, is left alone', () => {
	for (const lines of [
		['try Assert(X)', 'catch as E', '	throw E'],
		['try Assert(X)', '', 'Finally Clean()'],
		['try {', '	Assert(X)', '} finally {', '	Clean()', '}'],
		['try {', '	Assert(X)', '} catch {', '	Clean()', '}'],
		['try', '	Assert(X)', 'finally Clean()'],
		['try F()', 'Assert(X)'],
		['try F()', '', 'Assert(X)', 'finally Clean()'],
		['try {', '	F()', '}', 'Assert(X)'],
		['try {', '	F()', '	; Assert(X)', '	Y := "Assert(X)"', '}'],
		['try { F() } Assert(X)'],
		['try X.Assert(1)'],
		['try X.K_Assert(1)'],
		['try Asserted := 1'],
		['; try Assert(X)'],
		['retry Assert(X)'],
		['X := {try: Assert(X)}'],
		['try'],
		['try', ''],
		['/* try Assert(X)', '*/']
	])
		assert.deepEqual(bare(...lines), [], lines.join(' / '));
});

test('each try is judged by its own body', () => {
	assert.deepEqual(bare('try F()', 'try Assert(X)', 'try F()'), ['2: try Assert(X)']);
	assert.deepEqual(bare('try {', '	Assert(X)', '}', 'catch', '	try Assert(Y)'), ['5: try Assert(Y)']);
	assert.deepEqual(bare('try { F() } try { Assert(X) }').length, 1);
	assert.deepEqual(bare('try', '	{ F() }', '	Assert(X)'), []);
});

test('a call to a function that asserts is an assertion', (t) => {
	const own = (line) => bare('try Helper(X)', 'Clean()', 'Helper(A) {', `	${line}`, '}').length;
	assert.equal(own('Assert(A)'), 1);
	assert.equal(own('A := 1'), 0);
	assert.equal(own('; Assert(A)'), 0);
	assert.equal(
		bare('try X.Helper(X)', 'Clean()', 'Helper(A) {', '	Assert(A)', '}').length,
		0,
		'a method of another'
	);
	assert.equal(bare('try K_Expecting(X)', 'K_Expecting(A) {', '}').length, 1);
	assert.equal(
		bare('try One(X)', 'One(AssertIt := Assert(1)) {', '}').length,
		0,
		'only its body counts'
	);
	const suite = scannerOf(t, {
		'support/a.ahk': [
			'Shared(A) {',
			'	Assert(A)',
			'}',
			'Hollow(A) {',
			'	A := 1',
			'}',
			'Titled(A := Assert(1)) {',
			'}'
		]
	});
	const scan = (line) => named(suite.findBareTryAssertions('/a.ahk', line));
	assert.deepEqual(scan('try Shared(X)'), ['1: try Shared(X)']);
	assert.deepEqual(scan('try Hollow(X)'), []);
	assert.deepEqual(scan('try Titled(X)'), []);
});
