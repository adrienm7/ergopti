// tools/test/test-lib-generated-file.cjs

/**
 * ==============================================================================
 * MODULE: Generated File Command Test
 * DESCRIPTION:
 * Runs the one-file generator command on a planted file: it writes, it accepts a
 * current file, and it refuses a stale or a missing one without touching it.
 *
 * ROOT CAUSE ENCODED:
 * Every one-file generator ends here and no check covered it: a --check that
 * wrote the file, or never failed, would hide every stale generated file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { isSameJson, writeOrCheck } = require('../lib/host/generated-file.cjs');
const TOOLS = repoPaths.rel('tools');

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-generated-'));
const file = path.join(folder, 'new', 'deep', 'out.txt');
const output = path.relative(repoPaths.REPO_ROOT, file);
const real = { argv: process.argv, exit: process.exit, error: console.error };

/** Runs the command, returning its exit status and what it said on the error stream. */
function run(text, ...args) {
	const said = [];
	let status = 0;
	process.argv = ['node', 'generate.cjs', ...args];
	console.error = (line) => said.push(line);
	process.exit = (code) => {
		status = code;
		throw new Error('exit');
	};
	try {
		writeOrCheck({ output, script: `${TOOLS}/generate.cjs`, render: () => text });
	} catch (error) {
		if (error.message !== 'exit') throw error;
	} finally {
		process.argv = real.argv;
		process.exit = real.exit;
		console.error = real.error;
	}
	return { status, said };
}

assert.equal(isSameJson('{"a": [1, 2]}', '{\n\t"a": [\n1,\n2]\n}\n'), true);
for (const other of ['{"a": [2, 1]}', '{"a": [1, 2], "b": 1}'])
	assert.equal(isSameJson('{"a": [1, 2]}', other), false, other);
assert.equal(isSameJson('{"a": 1, "b": 2}', '{"b": 2, "a": 1}'), false, 'the order counts');

const stale = { status: 1, said: [`${output} is stale; run node ${TOOLS}/generate.cjs`] };
try {
	assert.deepEqual(run('é1\n', '--check'), stale, 'a missing file is stale');
	assert.equal(fs.existsSync(path.dirname(file)), false, 'a check writes nothing');
	assert.deepEqual(run('é1\n'), { status: 0, said: [] });
	assert.equal(fs.readFileSync(file, 'utf8'), 'é1\n');
	assert.deepEqual(run('é1\n', '--check'), { status: 0, said: [] });
	assert.deepEqual(run('é2\n', '--check'), stale);
	assert.equal(fs.readFileSync(file, 'utf8'), 'é1\n', 'a refused file is left as it is');
	run('é2\n');
	assert.equal(fs.readFileSync(file, 'utf8'), 'é2\n', 'an existing folder is written again');
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}
console.log('[OK] generated file command: it writes, or refuses a stale file untouched.');
