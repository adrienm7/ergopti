// tools/test/mutation/tools/mutation-ahk/includes.test.js

/**
 * ==============================================================================
 * MODULE: The Lines That Include A File
 * DESCRIPTION:
 * Which lines of an AutoHotkey source are directives, the file each one brings, and
 * what is said of one that cannot be followed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { readIncludes } from '../../../../mutation/ahk-includes.cjs';
import { inSuite } from './lib/suite.js';

const FROM = 'unit/a/test_a.ahk';
const FILES = { 'unit/a/beside.ahk': '', 'core/beside.ahk': '', 'core/other.ahk': '' };

/** The files the lines of a test file bring. */
const brought = (...lines) =>
	inSuite(FILES, (tests) => readIncludes(lines.join('\n'), FROM, tests).map(({ file }) => file));

test('only a line starting with the directive includes', async () => {
	assert.deepEqual(await brought('#Include beside.ahk', '\t#Include beside.ahk'), [
		'unit/a/beside.ahk',
		'unit/a/beside.ahk'
	]);
	assert.deepEqual(await brought('A#Include beside.ahk'), []);
	assert.deepEqual(await brought('G(1) #Include beside.ahk'), []);
	assert.deepEqual(await brought('# Include beside.ahk'), []);
	assert.deepEqual(await brought('#Requires AutoHotkey v2.0', '%Include%.Call()'), []);
});

test('what a directive names after its own file ignores the folder set before it', async () => {
	assert.deepEqual(
		await brought(
			'#Include %A_ScriptDir%/core',
			'#Include other.ahk',
			'#Include %A_LineFile%/../beside.ahk'
		),
		[undefined, 'core/other.ahk', 'unit/a/beside.ahk']
	);
});

for (const target of ['<Library>', 'C:\\beside.ahk', '/beside.ahk', '%Folder%/beside.ahk'])
	test(`« ${target} » is left to AutoHotkey`, async () => {
		await assert.rejects(brought('; first', `#Include ${target}`), {
			message: `${FROM}:2: the written runner cannot follow « #Include ${target} »: only AutoHotkey can resolve it`
		});
	});

test('a file that is not there is named from the tests folder', async () => {
	await assert.rejects(brought('#Include ../gone.ahk'), {
		message: `${FROM}:1: the written runner cannot follow « #Include ../gone.ahk »: unit/gone.ahk is not there`
	});
});
