// tools/test/mutation/tools/mutation-ahk/recorder-wine.test.js

/**
 * ==============================================================================
 * MODULE: What AutoHotkey Reports Of The Functions It Enters
 * DESCRIPTION:
 * The sources and the runner the coverage writes, run by AutoHotkey itself: each
 * function entered is told once, by the test that entered it, and nothing the script
 * sees changes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { childInclude, tellChildren } from '../../../../mutation/ahk-child.cjs';
import { instrument, REACHED, readLogs, recording } from '../../../../mutation/ahk-recorder.cjs';
import { listPlaces, recorderScript, recordPlaces } from '../../../../mutation/ahk-statements.cjs';
import { listFunctions } from '../../../../mutation/ahk-syntax.cjs';
import wine from '../../../lib/wine-host.cjs';
import { foldersOf, runAhk, skip, textsOf } from './lib/wine-script.js';

const LOG = 'log.txt';

/** A source whose functions report, with the file its scripts are told by. */
function reporting(folder, source, ids) {
	tellChildren(folder, wine.windowsPath(path.join(folder, LOG)));
	return instrument(source, listFunctions(source), ids, childInclude(folder));
}

const SOURCE = [
	'First() {',
	'\treturn Second() + Second()',
	'}',
	'Second() => 2',
	'Never() => 3',
	''
].join('\n');

/** What a child script with these lines says, and what it noted. */
const child = (...lines) =>
	runAhk(
		(folder) => ({
			script: ['%QUIET%', ...lines].join('\n'),
			files: { 'source.ahk': reporting(folder, SOURCE, [7, 9, 11]) }
		}),
		(folder, output) => ({
			output,
			noted: textsOf(folder, `${LOG}.child.`),
			said: foldersOf(folder)
		})
	);

const SAY = 'FileOpen("*", "w").Write(First() . " " . First())';

test(
	'a child script notes each function it enters once, in a log of its own',
	{ skip },
	async () => {
		const { output, noted } = await child('#Include source.ahk', SAY);
		assert.deepEqual({ output, noted }, { output: '4 4', noted: ['7\n9\n'] });
	}
);

test('a child script that answers FileAppend itself still notes them', { skip }, async () => {
	const { output, noted } = await child('#Include source.ahk', SAY, 'FileAppend(*) => 0');
	assert.deepEqual({ output, noted }, { output: '4 4', noted: ['7\n9\n'] });
});

test('one that answers both writers cannot be counted, and says so', { skip }, async () => {
	// Neither writer is left to tell it: a folder is.
	const { noted, said } = await child(
		'#Include source.ahk',
		'try First()',
		'catch as Raised',
		'\tDirCreate(A_ScriptDir . "\\" . StrReplace(Raised.Message, " ", "-"))',
		'FileAppend(*) => 0',
		'FileOpen(*) => {Write: (*) => 0}'
	);
	assert.deepEqual(noted, []);
	assert.match(said.join(), /^A-fixture-that-replaces-both-.*-hides-what-it-enters$/);
});

test('the last error of Windows stays the one the script reads', { skip }, async () => {
	const { output } = await child(
		'#Include source.ahk',
		'A_LastError := 1234',
		'First()',
		'FileOpen("*", "w").Write(A_LastError)'
	);
	assert.equal(output, '1234');
});

test('a fixture that answers ProcessExist itself still tells its lines', { skip }, async () => {
	const { output, lines } = await runAhk(
		(folder) => ({
			script: [
				'%QUIET%',
				'#Include source.ahk',
				SAY,
				'State := { Answer: 0 }',
				'ProcessExist(*) => State.Answer'
			].join('\n'),
			files: {
				'recorder.ahk': recorderScript(wine.windowsPath(folder)),
				'source.ahk': recordPlaces(SOURCE, listPlaces(SOURCE), 1, '#Include recorder.ahk')
			}
		}),
		(folder, output) => ({
			output,
			lines: textsOf(folder, '').filter((text) => /^\d+\n/.test(text))
		})
	);
	assert.equal(output, '4 4');
	assert.equal(lines.length, 1);
});

const RUNNER = [
	'\uFEFF%QUIET%',
	// As the suite has it: its files share the names of their variables.
	'#Warn LocalSameAsGlobal, Off',
	'global TEST_STATE_PUT_BACK := 0, Tests := []',
	'#Include source.ahk',
	'#Include setup.ahk',
	'#Include unit/test_a.ahk',
	'ProcessStatePutBack() {',
	'}',
	'TEST_STATE_PUT_BACK := ProcessStatePutBack',
	'for Each in Tests {',
	'\tTEST_STATE_PUT_BACK.Call()',
	'\ttry Each.Call()',
	'}'
];

/** What a recording runner notes of a source, for these tests, beside a set-up. */
const recorded = (source, ids, { tests, setup = '', loading = '' }) =>
	runAhk(
		(folder) => ({
			script: recording(RUNNER.join('\n')),
			files: {
				'source.ahk': reporting(folder, source, ids),
				'setup.ahk': `${setup}\n`,
				'unit/test_a.ahk': `${loading}\n${tests.map((body) => `Tests.Push(() => ${body})`).join('\n')}\n`
			},
			env: { [REACHED]: wine.windowsPath(path.join(folder, LOG)) }
		}),
		(folder, output) => ({ output, ...readLogs(folder, LOG).reached })
	);

test('each test is told apart from the others and from what loads', { skip }, async () => {
	const told = await recorded(SOURCE, [7, 9, 11], {
		setup: 'Never()',
		loading: 'Second()',
		tests: ['First()', '1', 'Second()']
	});
	assert.equal(told.output, '');
	assert.deepEqual(
		[...told.tests],
		[
			[1, [7, 9]],
			[3, [9]]
		]
	);
	assert.deepEqual([...told.files], [['unit/test_a.ahk', [9]]]);
	assert.deepEqual(told.loading, [11], 'the set-up is no test file');
	assert.deepEqual([...told.once], []);
});

const ONCE = [
	'Owner() {',
	'\tstatic Table := Build()',
	'\treturn Table',
	'}',
	'Build() {',
	'\tstatic Held := Deep()',
	'\treturn Held',
	'}',
	'Deep() => 5',
	'Broken() {',
	'\tstatic Held := Raise()',
	'}',
	'Raise() {',
	'\tthrow Error("no value")',
	'}',
	'Later() => 6',
	''
].join('\n');

test(
	'what a static value enters is told of its owner, up to the end of the value',
	{ skip },
	async () => {
		const told = await recorded(ONCE, [1, 2, 3, 4, 5, 6], {
			tests: ['Owner() . Later()', 'Owner() . Deep()', 'Broken()', 'Deep()']
		});
		assert.equal(told.output, '');
		assert.deepEqual(
			[...told.tests],
			[
				[1, [1, 2, 3, 6]],
				[2, [1, 3]],
				[3, [4, 5]],
				[4, [3]]
			]
		);
		assert.deepEqual(
			[...told.once].map(([owner, entered]) => [owner, [...entered].sort()]).sort(),
			[
				[1, [0, 2, 3]],
				[2, [0, 3]],
				[4, [0, 5]]
			],
			'a value that raised does not take what the next test enters'
		);
	}
);
