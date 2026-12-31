// tests/session.test.cjs

/** Holds what a repository gives the commands, and which of its files stop them. */
'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const path = require('node:path');
const { test } = require('node:test');
const { ConfigurationError, FILE } = require('../src/config.cjs');
const { shop } = require('./helpers/shop.cjs');

const CLI = path.join(__dirname, '..', 'src', 'cli.cjs');
const SESSION = require.resolve('../src/session.cjs');
const { openSession } = require(SESSION);

test('a check takes the time it says, else the one kept, else a second', (t) => {
	const { root } = shop(t, { 'checks/durations.json': '{ "prices": 9, "words": 0.4 }' });
	const seconds = openSession(root).configuration.checks.map((check) => check.seconds);
	assert.deepEqual(seconds, [9, 0.4, 1]);
	const bare = shop(t);
	assert.deepEqual(openSession(bare.root).durations, {}, 'no file yet');
	assert.deepEqual(openSession(bare.root).record, { known: [], checks: {} });
});

test('a repository may keep no durations', (t) => {
	const { root } = shop(t, {
		[FILE]:
			"module.exports = { base: 'origin/dev', record: 'r.json', checks: [{ id: 'a', run: ['node', 'a.cjs'] }] };"
	});
	const { configuration, durations } = openSession(root);
	assert.deepEqual([configuration.checks[0].seconds, durations], [1, {}]);
});

test('a record or durations nobody can read stop the command', (t) => {
	for (const [file, what] of [
		['checks/record.json', 'record'],
		['checks/durations.json', 'durations']
	]) {
		const { root } = shop(t, { [file]: '{' });
		assert.throws(
			() => openSession(root),
			(error) =>
				error instanceof ConfigurationError &&
				error.message.startsWith(`The ${what} ${path.join(root, file)} cannot be read: `)
		);
	}
});

test('the change is every file that differs from where the branch left its base', (t) => {
	const { commit, git, root } = shop(t, {});
	git('update-ref', 'refs/remotes/origin/dev', 'HEAD');
	const start = git('rev-parse', 'HEAD').trim();
	commit({ 'shop/words.txt': 'good 2', 'a.txt': 'x' });
	assert.deepEqual(openSession(root).change(), { start, files: ['a.txt', 'shop/words.txt'] });
	assert.deepEqual(openSession(root, 'HEAD').change().files, []);
});

test('typed in a shell, a command says one line of its own when it cannot answer', (t) => {
	const { root } = shop(t);
	const { status, stdout, stderr } = childProcess.spawnSync(process.execPath, [CLI, 'plan'], {
		cwd: root,
		encoding: 'utf8'
	});
	assert.deepEqual([status, stdout], [2, '']);
	assert.equal(stderr, 'This checkout has no history in common with origin/dev.\n');
});

test('Git opens no window on Windows', (t) => {
	const { root } = shop(t);
	const started = [];
	const own = childProcess.execFileSync;
	const mocked = t.mock.method(childProcess, 'execFileSync', (command, args, options) => {
		started.push(options);
		return own(command, args, options);
	});
	delete require.cache[SESSION];
	const again = require(SESSION).openSession(root);
	mocked.mock.restore();
	started.length = 0;
	again.git(['status']);
	assert.deepEqual(
		started.map(({ cwd, windowsHide }) => [cwd, windowsHide]),
		[[root, true]]
	);
});
