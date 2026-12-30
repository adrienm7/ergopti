// tools/test/ci_readers/false_greens_absence.test.cjs

/**
 * ==============================================================================
 * MODULE: Tautology And Vacuous Absence Tests
 * DESCRIPTION:
 * An assertion on a constant, and an absence asserted of a function body that may be empty,
 * hold whatever the driver does.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const test = require('node:test');
const { Finder, ROOT, over } = require('./support/false_greens.cjs');

const constant = (extension) => over(Finder.findTautologies, extension);
const absence = (...lines) =>
	over(Finder.findVacuousAbsence, '.ahk')(
		'Tried() {',
		'	B := _DriverFuncBodyOrEmpty("F")',
		...lines.map((line) => `	${line}`),
		'}'
	);

test('an assertion on a constant is named', () => {
	for (const line of [
		'AssertTrue(true)',
		'AssertTrue( True , "a")',
		'assert (1)',
		'Assert(true, "a")',
		'AssertFalse(false)',
		'AssertFalse(0, "a")'
	])
		assert.deepEqual(constant('.ahk')('', `	${line}`), [`2: ${line}`], line);
	for (const line of [
		'h.assert_true(true)',
		'assert(true, "a")',
		'h.assert_false( false )',
		'assert_true (true, "a")'
	])
		assert.deepEqual(constant('.lua')('', `	${line}`), [`2: ${line}`], line);
	assert.deepEqual(Finder.findTautologies(path.join(ROOT, 'a/b.lua'), 'assert(true)', '.lua'), [
		{ file: 'a/b.lua', line: 1, text: 'assert(true)' }
	]);
});

test('an assertion on a value is not', () => {
	for (const line of [
		'AssertTrue(X)',
		'AssertTrue(trueish)',
		'AssertTrue(10)',
		'AssertFalse(true)',
		'AssertTrue(false)',
		'MyAssertTrue(true)',
		'; AssertTrue(true)',
		'AssertEqual(1, X)'
	])
		assert.deepEqual(constant('.ahk')(line), [], line);
	for (const line of [
		'-- assert(true)',
		'h.assert_true(x)',
		'h.assert_true(true == x)',
		'h.assert_false(true)'
	])
		assert.deepEqual(constant('.lua')(line), [], line);
});

const ABSENT = [
	'Assert(InStr(B, "x") == 0)',
	'Assert(InStr(B, "x(", true) = 0, "a")',
	'AssertTrue(InStr(B, G("x"))<1)',
	'Assert(!InStr(B, "x"))',
	'Assert(! InStr( B , "x"))',
	'Assert(not InStr(B, "x"))',
	'AssertFalse(InStr(B, "x"))',
	'AssertEqual(0, InStr(B, "x"))',
	"AssertEqual(InStr(B, 'x)'), 0)",
	'Assert(instr(B, "x") == 0)'
];

test('an absence asserted of a body that may be empty is named, however it is written', () => {
	for (const line of ABSENT) assert.deepEqual(absence('X := 1', line), [`4: ${line}`], line);
	const source =
		'F() {\n}\nTried() {\n\tB := _DriverFuncBodyOrEmpty("F")\n\tAssert(!InStr(B, "x"))\n}';
	assert.deepEqual(Finder.findVacuousAbsence(path.join(ROOT, 'a/b.ahk'), source), [
		{
			file: 'a/b.ahk',
			line: 5,
			text: 'Assert(!InStr(B, "x"))',
			detail: '"B" is never proven non-empty'
		}
	]);
});

test('what proves that the body holds something clears it', () => {
	for (const proof of [
		'Assert(B != "")',
		'Assert(B !== "", "a")',
		'AssertTrue( B != "")',
		'Assert(!(B) || B)\n	Assert(StrLen(B) > 0)',
		'Assert(InStr(B, "y") > 0)',
		'Assert(InStr(B, "y(") >= 1, "a")',
		'Assert(X and InStr(B, "y") > 0)',
		'Assert(InStr(B, "y"))',
		'AssertTrue(InStr(B, "y"), "a")',
		'AssertContains(B, "y")',
		'Assert(B == "" or X)',
		'Assert(!B = "")'
	])
		assert.deepEqual(absence(...proof.split('\n'), 'Assert(!InStr(B, "x"))'), [], proof);
});

test('what does not prove it leaves the absence named', () => {
	for (const line of [
		'; Assert(B != "")',
		'Assert(C != "")',
		'Assert(BB != "")',
		'if InStr(B, "y") > 0',
		'Assert(InStr(C, "y") > 0)',
		'Assert(InStr(B, "y") == 0 and InStr(C, "z") > 0)',
		'AssertContains(C, B)',
		'X := B != ""'
	])
		assert.ok(
			absence(line, 'Assert(!InStr(B, "x"))').some((text) => text === '4: Assert(!InStr(B, "x"))'),
			line
		);
});

test('an absence is only judged of such a body, in an assertion of its function', () => {
	assert.deepEqual(
		absence(
			'; Assert(!InStr(B, "x"))',
			'if !InStr(B, "x")',
			'Assert(!InStr(C, "x"))',
			'Assert(InStr(B, "x") == 5)'
		),
		[]
	);
	const vacuous = over(Finder.findVacuousAbsence, '.ahk');
	assert.deepEqual(
		vacuous('Tried() {', '	B := _DriverFuncBody("F")', '	Assert(!InStr(B, "x"))', '}'),
		[]
	);
	assert.deepEqual(
		vacuous(
			'One() {',
			'	B := _DriverFuncBodyOrEmpty("F")',
			'}',
			'Two() {',
			'	Assert(!InStr(B, "x"))',
			'}'
		),
		[]
	);
});

test('two such bodies are judged apart, and a line is named once', () => {
	const two = (...lines) => absence('C := _DriverFuncBodyOrEmpty("G")', ...lines);
	assert.deepEqual(two('Assert(B != "")', 'Assert(!InStr(B, "x"))', 'Assert(!InStr(C, "x"))'), [
		'6: Assert(!InStr(C, "x"))'
	]);
	assert.equal(two('Assert(!InStr(B, "x") and !InStr(C, "x"))').length, 1);
	assert.deepEqual(two('Assert(C != "")', 'Assert(!InStr(C, "x"))', 'Assert(!InStr(B, "x"))'), [
		'6: Assert(!InStr(B, "x"))'
	]);
});
