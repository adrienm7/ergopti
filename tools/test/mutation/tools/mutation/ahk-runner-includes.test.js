// tools/test/mutation/tools/mutation/ahk-runner-includes.test.js

/**
 * ==============================================================================
 * MODULE: Sources a Left-Out Test Alone Includes
 * DESCRIPTION:
 * A runner written for some test files still includes the sources the others
 * brought in, however the include writes the path: without one of them the
 * whole run stops and judges no mutant.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { openRunner } from '../../../../mutation/ahk-runner.cjs';

const END = '; Watchdog: kill the process if RunTests()';

/** The runner written with the first test only, for a suite whose second includes a source. */
function written(include) {
	const tests = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-includes-'));
	const files = {
		'run_all.ahk': `#Include unit/a/test_a.ahk\n#Include unit/b/test_b.ahk\n${END}\n`,
		'unit/a/test_a.ahk': 'test("a", () => 1)\n',
		'unit/b/test_b.ahk': `#Include ${include}\ntest("b", () => 2)\n`,
		'core/beside.ahk': 'Beside() => 1\n',
		'above.ahk': 'Above() => 1\n'
	};
	try {
		for (const [file, text] of Object.entries(files)) {
			fs.mkdirSync(path.dirname(path.join(tests, file)), { recursive: true });
			fs.writeFileSync(path.join(tests, file), text);
		}
		return openRunner(tests).write(['unit/a/test_a.ahk']).split('\n');
	} finally {
		fs.rmSync(tests, { recursive: true, force: true });
	}
}

for (const [include, file] of [
	['%A_ScriptDir%/above.ahk', 'above.ahk'],
	['%A_ScriptDir%\\above.ahk', 'above.ahk'],
	['%a_scriptdir%/core/beside.ahk', 'core/beside.ahk'],
	['%A_LineFile%/../../../core/beside.ahk', 'core/beside.ahk'],
	['../../core/beside.ahk', 'core/beside.ahk']
])
	test(`a left-out test still brings the source it includes as ${include}`, () => {
		assert.ok(written(include).includes(`#Include ${file}`), written(include).join('\n'));
	});
