// tools/test/mutation/tools/build/gen-process-prediction-corpus-flush.test.js

/**
 * ==============================================================================
 * MODULE: Process Prediction Corpus Flush Test
 * DESCRIPTION:
 * gen-process-prediction-corpus.lua reports the corpus it wrote. A run the
 * system stops at that report, here by the file size limit on its error log,
 * must leave the whole corpus on disk.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { REPO, luaRuntime, runLua } = require('./lib/lua-script.cjs');
const { CORPUS, SCRIPT, copy } = require('./lib/process-prediction-copy.cjs');
const { bashExecutable } = require('../../../../lib/host/git-bash.cjs');

// Bash counts `ulimit -f` in blocks of 1024 bytes; the limit holds the corpus.
const BLOCKS = 64;
const LIMIT = BLOCKS * 1024;
const SKIP = process.platform === 'win32' && 'Windows has no file size limit to stop a run with';

test('the corpus is whole on disk when the run reports it', { skip: SKIP }, (t) => {
	const root = copy(t);
	const script = path.join(root, SCRIPT);
	const { status, stderr } = runLua([script], root);
	assert.equal(status, 0, stderr);
	const before = stderr.slice(0, stderr.indexOf('\nWrote '));
	const log = path.join(root, 'stderr.log');
	// The summary lines end exactly at the limit, so the report crosses it.
	fs.writeFileSync(log, Buffer.alloc(LIMIT - Buffer.byteLength(before), ' '));
	fs.rmSync(path.join(root, CORPUS));
	const run = spawnSync(
		bashExecutable(),
		['-c', `ulimit -c 0 -f ${BLOCKS}; exec "$0" "$1" 2>>"$2"`, luaRuntime(), script, log],
		{ cwd: root, env: { ...process.env, POSIXLY_CORRECT: undefined } }
	);
	assert.equal(run.signal, 'SIGXFSZ', 'the report was stopped');
	assert.equal(fs.statSync(log).size, LIMIT);
	const committed = fs.readFileSync(path.join(REPO, CORPUS));
	assert.ok(committed.length < LIMIT);
	assert.equal(fs.readFileSync(path.join(root, CORPUS), 'utf8'), committed.toString());
});

test('a corpus the disk cannot hold fails the run', { skip: SKIP }, (t) => {
	const root = copy(t);
	// With the signal ignored the system refuses the write, as a full disk does.
	const run = spawnSync(
		bashExecutable(),
		['-c', 'trap "" XFSZ; ulimit -c 0 -f 1; exec "$0" "$1"', luaRuntime(), path.join(root, SCRIPT)],
		{ cwd: root, encoding: 'utf8', env: { ...process.env, POSIXLY_CORRECT: undefined } }
	);
	assert.notEqual(run.status, 0, run.stderr);
	assert.doesNotMatch(run.stderr, /Wrote /);
});
