// tools/test/mutation/tools/mutation-verdicts/python-list-limit.test.js

/**
 * ==============================================================================
 * MODULE: A Python Mutant List Too Long to Read
 * DESCRIPTION:
 * A list beyond 256 MiB is an error naming the failure, never a list cut short.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import pythonMutants from '../../../../mutation/python-mutants.cjs';

const { listPythonMutants } = pythonMutants;

const LIMIT_BYTES = 256 * 1024 * 1024;
// Past the limit, and far less than a mebibyte past it.
const EXCESS_BYTES = 128 * 1024;
const skip = process.platform === 'win32' && 'the interpreter is stood for by a POSIX script';

test('a list longer than the limit is refused', { skip }, () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-python-list-'));
	const fake = path.join(folder, 'python');
	const before = process.env.PYTHON;
	try {
		// Answers the probe that resolves the interpreter, then writes too much.
		fs.writeFileSync(
			fake,
			[
				'#!/bin/sh',
				`if [ "$1" = -c ]; then echo '{"executable":"${fake}"}'; exit 0; fi`,
				'cat >/dev/null',
				`head -c ${LIMIT_BYTES + EXCESS_BYTES} /dev/zero`,
				// Still running when the limit is met, so that it is stopped there.
				'exec sleep 2',
				''
			].join('\n'),
			{ mode: 0o755 }
		);
		process.env.PYTHON = fake;
		assert.throws(() => listPythonMutants('x = 1\n'), /the Python mutants were not listed/);
	} finally {
		if (before === undefined) delete process.env.PYTHON;
		else process.env.PYTHON = before;
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
