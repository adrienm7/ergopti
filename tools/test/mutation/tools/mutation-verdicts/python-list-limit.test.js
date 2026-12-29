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

/** Lists mutants with an interpreter that answers the probe resolving it, then runs these lines. */
function listWith(lines) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-python-list-'));
	const fake = path.join(folder, 'python');
	const before = process.env.PYTHON;
	try {
		const probe = `if [ "$1" = -c ]; then echo '{"executable":"${fake}"}'; exit 0; fi`;
		fs.writeFileSync(fake, ['#!/bin/sh', probe, 'cat >/dev/null', ...lines, ''].join('\n'), {
			mode: 0o755
		});
		process.env.PYTHON = fake;
		return listPythonMutants('x = 1\n');
	} finally {
		if (before === undefined) delete process.env.PYTHON;
		else process.env.PYTHON = before;
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

test('a list longer than the limit is refused', { skip }, () => {
	const tooMuch = `head -c ${LIMIT_BYTES + EXCESS_BYTES} /dev/zero`;
	// Still running when the limit is met, so that it is stopped there.
	assert.throws(
		() => listWith([tooMuch, 'exec sleep 2']),
		/the Python mutants were not listed: .*ENOBUFS/
	);
});

test('a list cut as its writer ends is refused by its cause, not read', { skip }, () => {
	// The interpreter leaves with status 0 although the end of its list is lost.
	const loud = `trap '' PIPE TERM; head -c ${LIMIT_BYTES + EXCESS_BYTES} /dev/zero; exit 0`;
	assert.throws(() => listWith([loud]), /the Python mutants were not listed: .*ENOBUFS/);
});

test('a refusal of the interpreter keeps its own words', { skip }, () => {
	assert.throws(() => listWith(['echo "no such node" >&2', 'exit 3']), {
		message: 'the Python mutants were not listed: no such node\n'
	});
});
