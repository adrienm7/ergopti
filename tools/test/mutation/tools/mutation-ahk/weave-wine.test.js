// tools/test/mutation/tools/mutation-ahk/weave-wine.test.js

/**
 * ==============================================================================
 * MODULE: A Woven Script Run By AutoHotkey
 * DESCRIPTION:
 * A script holding many mutants loads, does what the source does while none is on,
 * and a child script says that it loaded the source whatever its fixture answers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { childInclude, tellChildren } from '../../../../mutation/ahk-child.cjs';
import { weave } from '../../../../mutation/ahk-weave.cjs';
import { listMutants } from '../../../../mutation/mutants.cjs';
import wine from '../../../lib/wine-host.cjs';
import { foldersOf, runAhk, skip, textsOf } from './lib/wine-script.js';

const LOG = 'loaded.txt';
const SOURCE = [
	'Scale(A) {',
	'\tDouble := A * 2',
	'\tif Double > 4',
	'\t\tDouble += 1',
	'\tfor Extra in [10, 20]',
	'\t\tDouble += Extra',
	'\treturn Double',
	'}',
	''
].join('\n');
const MUTANTS = listMutants(SOURCE, 'ahk');

/** What a script with these lines and the woven source says, and who said it loaded it. */
const woven = (lines, { told = true } = {}) =>
	runAhk(
		(folder) => {
			tellChildren(folder, told ? wine.windowsPath(path.join(folder, LOG)) : undefined);
			return {
				script: ['%QUIET%', ...lines].join('\n'),
				files: { 'source.ahk': weave(SOURCE, MUTANTS, childInclude(folder)).text }
			};
		},
		(folder, output) => ({ output, loaded: textsOf(folder, LOG), said: foldersOf(folder) })
	);

test('no mutant is on until its number is', { skip }, async () => {
	const sum = MUTANTS.findIndex(
		({ original, replacement }) => original === '*' && replacement === '/'
	);
	const { output } = await woven([
		'#Include source.ahk',
		'Said := Scale(1) . " " . Scale(3)',
		`MutationSwitch.On := ${sum + 1}`,
		'FileOpen("*", "w").Write(Said . " " . Scale(4))'
	]);
	assert.equal(output, '32 37 32.0');
});

test('a script told of a log says that it loaded the source', { skip }, async () => {
	assert.deepEqual(await woven(['#Include source.ahk']), { output: '', loaded: ['x'], said: [] });
	assert.deepEqual(await woven(['#Include source.ahk', 'FileAppend(*) => 0']), {
		output: '',
		loaded: ['x'],
		said: []
	});
});

test('a script told of none loads in silence', { skip }, async () => {
	assert.deepEqual(await woven(['#Include source.ahk'], { told: false }), {
		output: '',
		loaded: [],
		said: []
	});
});

test('one that answers both writers cannot say it, and stops', { skip }, async () => {
	const { output, said } = await woven([
		'Told(Raised, *) {',
		'\tDirCreate(A_ScriptDir . "\\" . StrReplace(Raised.Message, " ", "-"))',
		'\tExitApp(1)',
		'}',
		'OnError(Told, -1)',
		'#Include source.ahk',
		'DirCreate("went-on")',
		'FileAppend(*) => 0',
		'FileOpen(*) => {Write: (*) => 0}'
	]);
	assert.equal(output, '');
	assert.match(said.join(), /^A-fixture-that-replaces-both-.*-hides-what-it-loads$/);
});
