// tools/test/mutation/tools/mutation/ahk-runner-include-forms.test.js

/**
 * ==============================================================================
 * MODULE: Include Forms of a Written Runner
 * DESCRIPTION:
 * A test a module keeps, listed in support/_generated/module_tests.ahk, hands over its
 * sources like any other when a runner leaves it out; and an include the runner
 * cannot resolve stops it with its line, never skipped silently.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { openRunner } from '../../../../mutation/ahk-runner.cjs';

const END = '; Watchdog: kill the process if RunTests()';
const KEPT = 'unit/a/test_a.ahk';
/** As many folders up: spelled so, the fixtures are no path of the repository. */
const up = (count) => '../'.repeat(count);

/** The lines of the runner written with the first test only, for a suite of these files. */
function written(files) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-forms-'));
	const tests = path.join(root, 'tests');
	const suite = {
		'run_all.ahk': `#Include ${KEPT}\n#Include unit/b/test_b.ahk\n${END}\n`,
		[KEPT]: 'test("a", () => 1)\n',
		'unit/b/test_b.ahk': 'test("b", () => 2)\n',
		...files
	};
	try {
		for (const [file, text] of Object.entries(suite)) {
			fs.mkdirSync(path.dirname(path.join(tests, file)), { recursive: true });
			fs.writeFileSync(path.join(tests, file), text);
		}
		return openRunner(tests).write([KEPT]).split('\n');
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** The same suite, its second test starting with these lines. */
const including = (lines, files = {}) =>
	written({ 'unit/b/test_b.ahk': `${lines}\ntest("b", () => 2)\n`, ...files });

test('a left-out test a module keeps still brings the sources it includes', () => {
	const runner = written({
		'run_all.ahk': `#Include ${KEPT}\n#Include support/_generated/module_tests.ahk\n${END}\n`,
		'support/_generated/module_tests.ahk': `#Include %A_LineFile%\\${up(4).replaceAll('/', '\\')}module\\tests\\windows\\unit\\test_kept.ahk\n`,
		[`${up(1)}module/tests/windows/unit/test_kept.ahk`]: `#Include %A_LineFile%/${up(5)}tests/core/beside.ahk\ntest("m", () => 3)\n`,
		'core/beside.ahk': 'Beside() => 1\n'
	});
	assert.ok(runner.includes('#Include core/beside.ahk'), runner.join('\n'));
	assert.ok(!runner.some((line) => line.includes('test_kept')), runner.join('\n'));
});

for (const line of [
	'#Include <Missing>',
	'#Include %A_AppData%\\beside.ahk',
	'#Include C:\\beside.ahk',
	`  #Include ${up(2)}gone.ahk`,
	`#IncludeAgain ${up(2)}gone.ahk`
])
	test(`« ${line.trim()} » stops the runner with its file and line`, () => {
		assert.throws(
			() => including(`; first line\n${line}`),
			(error) =>
				error.message.startsWith('unit/b/test_b.ahk:2: ') && error.message.includes(line.trim())
		);
	});

test('an optional include that names nothing is left out', () => {
	const runner = including(
		`#Include *i %LocalAppData%\\mine.ahk\n#Include *i ${up(2)}gone.ahk\n#Include *i <Missing>`
	);
	assert.ok(!runner.some((line) => /mine|gone|Missing/.test(line)), runner.join('\n'));
});

test('an include in a comment or in the text of a child script is none', () => {
	const lines = [
		'/*',
		'#Include gone.ahk',
		'*/',
		'; #Include gone.ahk',
		'Child := "',
		'(',
		'#Include %Framework%',
		'#Include gone.ahk',
		')"'
	];
	assert.ok(!including(lines.join('\n')).some((line) => line.includes('gone')));
});

for (const [lines, file] of [
	[`#Include *i ${up(2)}core/beside.ahk`, 'core/beside.ahk'],
	[`#Include "${up(2)}core/beside.ahk" ; quoted`, 'core/beside.ahk'],
	[`#include ${up(2).replaceAll('/', '\\')}core\\beside.ahk`, 'core/beside.ahk'],
	['#Include %A_ScriptDir%\\core\n#Include beside.ahk', 'core/beside.ahk'],
	['#Include %A_ScriptDir%\n#Include core/beside.ahk', 'core/beside.ahk'],
	[`#Include %A_LineFile%/${up(3)}core/list.txt`, 'core/list.txt']
])
	test(`a left-out test brings the file of « ${lines.replace('\n', ' » then « ')} »`, () => {
		const runner = including(lines, { 'core/beside.ahk': '', 'core/list.txt': '' });
		assert.ok(runner.includes(`#Include ${file}`), runner.join('\n'));
	});
