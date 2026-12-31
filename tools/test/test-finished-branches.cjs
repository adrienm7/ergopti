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
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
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
// What every branch of the repository but the sessions' own must outlive.
assert.deepEqual(LASTING, [
	'main',
	'dev',
	'gh-pages',
	'sparkle-appcasts',
	'language-files',
	'coordination'
]);
assert.equal(QUIET_MS, 86400000, 'a day');

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'finished-branches-'));
const environment = {
	...isolatedGitEnv(),
	GIT_CONFIG_GLOBAL: os.devNull,
	GIT_CONFIG_NOSYSTEM: '1',
	GIT_AUTHOR_NAME: 'Gate',
	GIT_AUTHOR_EMAIL: 'gate@example.invalid',
	GIT_COMMITTER_NAME: 'Gate',
	GIT_COMMITTER_EMAIL: 'gate@example.invalid'
};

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
	commit('start', { 'kept.txt': 'one\n', 'old.txt': 'old\n', 'gone.txt': 'gone\n' });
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
	branch('drops-too', { 'gone.txt': null, 'squashed.txt': 'final\n' });
	branch('reverts', { 'kept.txt': 'two\n' }, { 'kept.txt': 'one\n', 'lost.txt': 'lost\n' });
	git('checkout', '-q', 'dev');
	commit('other', { 'other.txt': 'other\n' });
	git('cherry-pick', 'picked');
	commit('take squashed', { 'squashed.txt': 'final\n', '_generated/list.txt': 'dev\n' });
	commit('go on', { 'squashed.txt': 'changed since\n', 'gone.txt': null });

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
	assert.match(prove('drops-too').proof, /every file/, 'a removal dev made too is done');
	assert.throws(() => proofReader(dir, 'nowhere'), /^Error: git ls-tree: fatal: .*nowhere$/);
	assert.throws(() => proofReader(path.join(dir, 'no-folder'), 'dev'), /ENOENT/);
	assert.deepEqual(prove('reverts'), { proof: null, missing: ['lost.txt'] });
} finally {
	fs.rmSync(dir, { recursive: true, force: true });
}

// ==================================================
// ======= 2/ The command ===========================
// ==================================================

const SCRIPT = require.resolve('../ci/runner/finished-branches.cjs');
const API = 'repos/o/r';
const OLD = new Date(Date.now() - 2 * QUIET_MS).toISOString();
const pullsPage = (page) => `${API}/pulls?state=open&per_page=100&page=${page}`;
const activityOf = (name) =>
	`${API}/activity?ref=${encodeURIComponent(`refs/heads/${name}`)}&per_page=1`;
const pull = (head, base) => ({ head: { ref: head }, base: { ref: base } });

/** The preload that answers `gh` from a table and points Git at the planted clone. */
const FAKES = `const child = require('node:child_process');
const fs = require('node:fs');
const run = child.spawnSync;
const { clone, log, gitLog, answers, move } = JSON.parse(process.env.FAKES);
child.spawnSync = (command, args, options) => {
	if (command !== 'gh') {
		fs.appendFileSync(gitLog, args.join(' ') + '\\n');
		return run(command, args, { ...options, cwd: clone });
	}
	fs.appendFileSync(log, args.join(' ') + '\\n');
	const answer = answers[args[1]];
	if (move && args[1].includes(encodeURIComponent('refs/heads/' + move.name)))
		run('git', ['push', '-q', 'origin', move.commit + ':refs/heads/' + move.name], { cwd: clone });
	const said = (text) => (options.encoding ? text : Buffer.from(text));
	if (answer === undefined) return { status: 1, stdout: said(''), stderr: said(' no answer \\n') };
	if (answer.bytes > options.maxBuffer) return { error: new Error('ENOBUFS'), status: null };
	if (answer === 'absent') return { error: new Error('gh is not installed'), status: null };
	return { status: 0, stdout: said(JSON.stringify(answer)), stderr: said('') };
};
`;

/** A remote with one branch of each fate, and the clone the command reads. */
function plantedRemote(work) {
	const remote = path.join(work, 'remote.git');
	const clone = path.join(work, 'clone');
	fs.mkdirSync(clone);
	const inClone = (...args) => {
		const run = spawnSync('git', args, { cwd: clone, encoding: 'utf8', env: environment });
		assert.equal(run.status, 0, `git ${args.join(' ')}: ${run.stderr}`);
		return run.stdout.trim();
	};
	inClone('init', '-q', '--bare', '-b', 'dev', remote);
	inClone('init', '-q', '-b', 'dev');
	inClone('remote', 'add', 'origin', remote);
	inClone('commit', '-q', '--allow-empty', '-m', 'start');
	for (const name of ['base', 'fresh', 'merged', 'moved', 'open', 'silent'])
		inClone('branch', name);
	inClone('commit', '-q', '--allow-empty', '-m', 'go on');
	for (const name of ['main', 'other', 'work']) {
		inClone('checkout', '-q', '-b', name);
		fs.writeFileSync(path.join(clone, `${name}.txt`), name);
		fs.writeFileSync(path.join(clone, 'too.txt'), name);
		inClone('add', '--all');
		inClone('commit', '-q', '-m', name);
		inClone('checkout', '-q', 'dev');
	}
	inClone('push', '-q', 'origin', '--all');
	inClone('fetch', '-q', 'origin');
	inClone('remote', 'set-head', 'origin', 'dev');
	return { clone, inClone, tip: (name) => inClone('rev-parse', name) };
}

function theCommandRemovesWhatIsFinished() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'finished-branches-command-'));
	const log = path.join(work, 'gh.log');
	const gitLog = path.join(work, 'git.log');
	const preload = path.join(work, 'fakes.cjs');
	fs.writeFileSync(preload, FAKES);
	const { clone, inClone, tip } = plantedRemote(work);
	// A full first page: the second is asked for, and holds a target branch.
	const answers = {
		[pullsPage(1)]: Array.from({ length: 100 }, (_, n) => pull(n ? `else-${n}` : 'open', 'dev')),
		[pullsPage(2)]: [pull('elsewhere', 'base')],
		[activityOf('fresh')]: [{ timestamp: new Date().toISOString() }],
		[activityOf('silent')]: []
	};
	for (const name of ['base', 'merged', 'moved', 'open'])
		answers[activityOf(name)] = [{ timestamp: OLD }];
	const run = (args, more = {}, env = {}) => {
		for (const file of [log, gitLog]) fs.writeFileSync(file, '');
		const fakes = { clone, log, gitLog, answers, ...more };
		return spawnSync(process.execPath, ['--require', preload, SCRIPT, ...args], {
			encoding: 'utf8',
			env: { ...environment, GITHUB_REPOSITORY: 'o/r', FAKES: JSON.stringify(fakes), ...env }
		});
	};
	const heads = () =>
		inClone('ls-remote', '--heads', 'origin')
			.split('\n')
			.map((line) => line.split('refs/heads/')[1]);
	const row = (fate, name, reason, files = '') => [fate, name, tip(name), reason, files].join('\t');
	const done = 'every commit is on dev';
	const rows = [
		row('keep', 'base', 'open pull request'),
		row('keep', 'dev', 'lasting branch'),
		row('keep', 'fresh', 'pushed less than a day ago'),
		row('keep', 'main', 'lasting branch'),
		row('remove', 'merged', done),
		row('remove', 'moved', done),
		row('keep', 'open', 'open pull request'),
		row('keep', 'other', 'holds work dev does not have', '2 files, first other.txt'),
		row('keep', 'silent', 'last push unknown'),
		row('keep', 'work', 'holds work dev does not have', '2 files, first too.txt')
	];
	try {
		const every = heads();
		const listed = run(['list']);
		assert.deepEqual([listed.status, listed.stderr], [0, '']);
		assert.deepEqual(listed.stdout.trimEnd().split('\n'), rows);
		// Only a branch whose work is on dev is asked about.
		assert.deepEqual(fs.readFileSync(log, 'utf8').trim().split('\n'), [
			...[1, 2].map((page) => `api ${pullsPage(page)}`),
			...['base', 'fresh', 'merged', 'moved', 'open', 'silent'].map((n) => `api ${activityOf(n)}`)
		]);
		// What dev has held since two branches left the same commit is listed once.
		const listings = fs.readFileSync(gitLog, 'utf8').match(/^rev-list --objects /gm);
		assert.equal(listings.length, 1);
		assert.deepEqual(heads(), every, 'a list removes nothing');
		// A push that arrives once the branch is judged wins, and says so.
		const raced = run(['remove'], { move: { name: 'moved', commit: tip('work') } });
		assert.equal(raced.status, 1);
		assert.match(raced.stderr, /Error: git push: [^]*moved/);
		assert.deepEqual(
			heads(),
			every.filter((name) => name !== 'merged')
		);
		assertItsRefusals(run);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

/** Nothing is judged on an unknown repository, command or answer. */
function assertItsRefusals(run) {
	const refuses = (args, message, more, env) => {
		const refused = run(args, more, env);
		assert.equal(refused.status, 1, args.join(' '));
		assert.match(refused.stderr, message);
		assert.equal(refused.stdout, '');
	};
	for (const repository of ['', 'alone', 'a/b/c'])
		refuses(['list'], /Error: GITHUB_REPOSITORY is not set/, {}, { GITHUB_REPOSITORY: repository });
	for (const args of [[], ['prune']]) refuses(args, /Error: usage: list \| remove/);
	const first = pullsPage(1).replace(/[?]/g, '\\?');
	refuses(['list'], new RegExp(`Error: gh api ${first}: no answer\\n`), { answers: {} });
	const huge = { [pullsPage(1)]: { bytes: 2 ** 29 + 1 } };
	refuses(['list'], /Error: ENOBUFS/, { answers: huge });
	refuses(['list'], /Error: gh is not installed/, { answers: { [pullsPage(1)]: 'absent' } });
}

theCommandRemovesWhatIsFinished();
console.log('finished-branches: OK');
