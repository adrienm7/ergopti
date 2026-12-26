// tools/test/test-finished-branches.cjs

/**
 * ==============================================================================
 * MODULE: Finished Branches Gate
 * DESCRIPTION:
 * Proves on a scratch repository that finished-branches.cjs calls a branch
 * finished only when dev holds its work, and that a lasting, open, recent or
 * undated branch always stays.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { LASTING, QUIET_MS, proofReader, verdict } = require('../ci/runner/finished-branches.cjs');

const NOW = Date.parse('2026-01-10T12:00:00Z');
const at = (ms) => new Date(ms).toISOString();
const finished = { name: 'topic', proof: 'proof', open: false, pushedAt: at(NOW - QUIET_MS) };

assert.deepEqual(verdict(finished, NOW), { remove: true, reason: 'proof' });
for (const [change, why] of [
	[{ proof: null }, 'work dev does not have'],
	[{ open: true }, 'an open pull request'],
	[{ pushedAt: at(NOW - QUIET_MS + 1) }, 'a push less than a day old'],
	[{ pushedAt: null }, 'no recorded push'],
	...LASTING.map((name) => [{ name }, `the lasting branch ${name}`])
])
	assert.equal(verdict({ ...finished, ...change }, NOW).remove, false, `${why} keeps the branch`);

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'finished-branches-'));
const environment = {
	...process.env,
	GIT_CONFIG_GLOBAL: os.devNull,
	GIT_CONFIG_NOSYSTEM: '1',
	GIT_AUTHOR_NAME: 'Gate',
	GIT_AUTHOR_EMAIL: 'gate@example.invalid',
	GIT_COMMITTER_NAME: 'Gate',
	GIT_COMMITTER_EMAIL: 'gate@example.invalid'
};
for (const name of ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE']) delete environment[name];

function git(...args) {
	const run = spawnSync('git', args, { cwd: dir, encoding: 'utf8', env: environment });
	assert.equal(run.status, 0, `git ${args.join(' ')}: ${run.stderr}`);
	return run.stdout.trim();
}

/** Writes files, or removes the ones set to null, and commits them. */
function commit(message, files) {
	for (const [name, text] of Object.entries(files)) {
		const file = path.join(dir, name);
		if (text === null) fs.rmSync(file);
		else {
			fs.mkdirSync(path.dirname(file), { recursive: true });
			fs.writeFileSync(file, text);
		}
	}
	git('add', '--all');
	git('commit', '-q', '-m', message);
}

/** A branch from the first commit, with its own commits. */
function branch(name, ...commits) {
	git('checkout', '-q', '-b', name, 'start');
	for (const files of commits) commit(name, files);
}

try {
	git('init', '-q', '-b', 'dev');
	commit('start', { 'kept.txt': 'one\n', 'old.txt': 'old\n' });
	git('tag', 'start');
	branch('merged');
	branch('picked', { 'picked.txt': 'picked\n' });
	branch(
		'squashed',
		{ 'squashed.txt': 'draft\n' },
		{ 'squashed.txt': 'final\n', '_generated/list.txt': 'branch\n' }
	);
	branch('longer', { 'squashed.txt': 'final\n' }, { 'more.txt': 'only here\n' });
	branch('drops', { 'old.txt': null, 'squashed.txt': 'final\n' });
	branch('reverts', { 'kept.txt': 'two\n' }, { 'kept.txt': 'one\n', 'lost.txt': 'lost\n' });
	git('checkout', '-q', 'dev');
	commit('other', { 'other.txt': 'other\n' });
	git('cherry-pick', 'picked');
	commit('take squashed', { 'squashed.txt': 'final\n', '_generated/list.txt': 'dev\n' });
	commit('go on', { 'squashed.txt': 'changed since\n' });

	const prove = proofReader(dir, 'dev');
	assert.match(prove('merged').proof, /every commit/);
	assert.match(prove('picked').proof, /every patch/);
	assert.match(
		prove('squashed').proof,
		/every file/,
		'a squashed branch is finished though dev went on'
	);
	assert.deepEqual(prove('longer'), { proof: null, missing: ['more.txt'] });
	assert.deepEqual(
		prove('drops'),
		{ proof: null, missing: ['old.txt'] },
		'a removal dev lacks is work'
	);
	assert.deepEqual(prove('reverts'), { proof: null, missing: ['lost.txt'] });
} finally {
	fs.rmSync(dir, { recursive: true, force: true });
}
console.log('finished-branches: OK');
