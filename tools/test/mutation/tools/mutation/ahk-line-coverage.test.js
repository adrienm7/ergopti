// tools/test/mutation/tools/mutation/ahk-line-coverage.test.js

/**
 * ==============================================================================
 * MODULE: AutoHotkey Line Coverage
 * DESCRIPTION:
 * A line the recorder does not see is counted nowhere, and the figure then says
 * more than what was measured. Each shape that hid one is a case here, with what
 * the measure must answer for it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import {
	coverageOf,
	includeCopies,
	numberPlaces
} from '../../../../mutation/ahk-line-coverage.cjs';
import { listPlaces, recordPlaces } from '../../../../mutation/ahk-statements.cjs';

const { rel } = repoPaths;
const source = (...lines) => `${lines.join('\n')}\n`;

/** The places of a source, as « line kind text », a function's entry without its text. */
function seen(text) {
	return listPlaces(text).map(({ kind, line, start, end, name }) =>
		[line, kind, name ?? text.slice(start, end)].join(' ')
	);
}

test('a return, a break and a continue alone on their line are places', () => {
	const text = source(
		'F(List) {',
		'\tfor Item in List {',
		'\t\tif Item == 1',
		'\t\t\tcontinue',
		'\t\tbreak',
		'\t}',
		'\tif !List.Length',
		'\t\treturn',
		'\tTell({ return: 1 }.return)',
		'}'
	);
	assert.deepEqual(seen(text), [
		'1 entry F',
		'2 expression List',
		'3 expression Item == 1',
		'4 jump continue',
		'5 jump break',
		'7 expression !List.Length',
		'8 jump return',
		'9 statement Tell({ return: 1 }.return)'
	]);
});

test('the body of an arrow function without a name is a place beside its statement', () => {
	const text = source('F() {', '\tSetTimer((*) => Late(1), -10)', '}');
	assert.deepEqual(seen(text), [
		'1 entry F',
		'2 statement SetTimer((*) => Late(1), -10)',
		'2 arrow Late(1)'
	]);
});

test('an arrow function in a ternary ends at the « : » of that ternary', () => {
	const text = source('F(Hook) {', '\tCall := Hook ? (P) => (P ? 1 : 2) : 0', '}');
	assert.ok(seen(text).includes('2 arrow (P ? 1 : 2)'), seen(text).join('\n'));
	const nested = source('F(Hook) {', '\tCall := Hook ? (P) => P ? 1 : 2 : 0', '}');
	assert.ok(seen(nested).includes('2 arrow P ? 1 : 2'), seen(nested).join('\n'));
});

test('a named arrow function is its one expression, counted once', () => {
	assert.deepEqual(seen(source('Twice(X) => X * 2')), ['1 expression X * 2']);
});

test('a condition continued by « != » at the start of a line is one place', () => {
	const text = source('F(A, B) {', '\tif Key(A)', '\t\t\t!= Key(B) {', '\t\treturn', '\t}', '}');
	assert.deepEqual(seen(text), [
		'1 entry F',
		'2 expression Key(A)\n\t\t\t!= Key(B)',
		'4 jump return'
	]);
});

test('a variable named Default hides nothing of what follows it', () => {
	const text = source(
		'F(Kind) {',
		'\tDefault := 1',
		'\tswitch Kind {',
		'\t\tdefault:',
		'\t\t\tTell(Default)',
		'\t}',
		'}'
	);
	assert.deepEqual(seen(text), [
		'1 entry F',
		'2 statement Default := 1',
		'3 expression Kind',
		'5 statement Tell(Default)'
	]);
});

test('a criterion ends with its line, or with the bracket it opens there', () => {
	assert.deepEqual(
		seen(source('#HotIf Ready()', '*SC001::return', '#HotIf (', '\tReady()', ')', 'a::b')),
		['1 criterion Ready()', '4 criterion Ready()']
	);
});

test('a criterion a source names by its text is no place', () => {
	const sources = [
		{
			source: source(
				'#HotIf Ready()',
				'#HotIf Mine()',
				'#HotIf Mode() == "digits"',
				'#HotIf A("b")'
			)
		},
		{ source: source('global MINE := "Mine()"', 'global MODE := \'Mode() == "digits"\'') },
		{ source: source('F() => "A(`"b`")"') }
	];
	numberPlaces(sources);
	assert.deepEqual(
		sources.map(({ places, first }) => [first, places.length]),
		[
			[1, 1],
			[2, 0],
			[2, 1]
		]
	);
});

test('what a written hotkey runs is a place, in its block or on its line', () => {
	const text = source(
		'#HotIf Ready()',
		'*SC001::KeyDown("escape")',
		'*SC001 up::',
		'*SC00F up::',
		'{',
		'\tif Held',
		'\t\treturn',
		'}',
		'a::b'
	);
	assert.deepEqual(seen(text), [
		'1 criterion Ready()',
		'2 hotkey *SC001::',
		'5 entry *SC00F up::',
		'6 expression Held',
		'7 jump return'
	]);
});

test('the copy only adds: without what was inserted it is the source again', () => {
	const text = source('F(List) {', '\tSetTimer((*) => Late(List), -10)', '\treturn List', '}');
	const places = listPlaces(text);
	const copy = recordPlaces(text, places, 7, '#Include recorder.ahk');
	places.forEach((_, index) => assert.ok(copy.includes(`ErgoptiCoverage.At(${7 + index})`)));
	const bare = copy
		.replace('\n#Include recorder.ahk\n', '')
		.replace(/\nswitch 1 \{\ncase 1:\nErgoptiCoverage\.At\(\d+\)\n\t/g, '')
		.replaceAll('\n}\n', '\n}')
		.replace(/ \(ErgoptiCoverage\.At\(\d+\), \(/g, '')
		.replaceAll('\n))', '')
		.replace(/\nErgoptiCoverage\.At\(\d+\)\n/g, '');
	for (const line of ['F(List) {', 'SetTimer((*) => Late(List), -10)', 'return List'])
		assert.ok(bare.includes(line), bare);
});

test('a script that reads the copy meets no call at the margin and finds each bracket line', () => {
	const text = source('F() {', '\tTell()', '}', '#HotIf (', '\tReady()', ')', 'SC001:: Tell()');
	const lines = recordPlaces(text, listPlaces(text), 1, '#Include recorder.ahk').split('\n');
	assert.deepEqual(
		lines.filter((line) => /^Tell\(/.test(line)),
		[]
	);
	assert.ok(lines.includes('#HotIf (') && lines.includes(')'), lines.join('\n'));
});

test('a line counts as run only when everything that starts on it ran', () => {
	const text = source('F() {', '\tSetTimer((*) => Late(1), -10)', '}', 'G() {', '\tTell()', '}');
	const places = listPlaces(text);
	const met = new Set([1, 2]);
	assert.deepEqual(coverageOf({ file: 'f.ahk', places, first: 1 }, met), {
		file: 'f.ahk',
		places: 5,
		missed: 3,
		lines: 4,
		missedLines: [2, 4, 5],
		functions: 2,
		missedFunctions: [{ name: 'G', line: 4 }]
	});
});

test('the include lines name the copy beside each measured source, and no other script', () => {
	const windows = rel('ergoptia.windows');
	const copied = new Set([`${windows}/core/a.ahk`, `${windows}/core/b.ahk`]);
	const from = (file, ...lines) => includeCopies(source(...lines), file, copied);
	assert.equal(
		from(`${windows}/tests/run_all.ahk`, '#Include ../core/a.ahk ; first', '#Include unit/t.ahk'),
		source('#Include ../core/a.coverage ; first', '#Include unit/t.ahk')
	);
	assert.equal(
		from(`${windows}/core/a.ahk`, '#Include %A_LineFile%\\..\\b.ahk', '#Include c.ahk'),
		source('#Include %A_LineFile%\\..\\b.coverage', '#Include c.ahk')
	);
	assert.equal(
		from(`${windows}/tests/unit/t.ahk`, '#Include %A_ScriptDir%/../core/b.ahk', 'F("a.ahk")'),
		source('#Include %A_ScriptDir%/../core/b.coverage', 'F("a.ahk")')
	);
});
