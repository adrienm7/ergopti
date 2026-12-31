// tests/tree_changes.test.cjs

/** The files that came or went and the links that lead elsewhere, between two commits. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const childProcess = require('node:child_process');
const { test } = require('node:test');

// Before the module is loaded: it keeps the function it starts Git with.
const { execFileSync } = childProcess;
const started = [];
childProcess.execFileSync = (...args) => {
	started.push(args);
	return execFileSync(...args);
};
const { unrecordedChanges } = require('../src/tree_changes.cjs');
const { privateRepository } = require('./helpers/private_repository.cjs');

test('a file added, removed or moved is told, an edited one is not', (t) => {
	const repo = privateRepository(t);
	repo.commit({ 'edited.txt': 'one', 'gone.txt': 'a', 'moved é.txt': 'long enough to be known' });
	fs.rmSync(path.join(repo.root, 'gone.txt'));
	fs.renameSync(path.join(repo.root, 'moved é.txt'), path.join(repo.root, 'there.txt'));
	repo.commit({ 'edited.txt': 'two', 'new.txt': '' });
	assert.deepEqual(unrecordedChanges(repo.root, 'HEAD~1..HEAD'), [
		'gone.txt',
		'moved é.txt',
		'new.txt',
		'there.txt'
	]);
	assert.deepEqual(unrecordedChanges(repo.root, 'HEAD..HEAD'), []);
});

test(
	'a link made, led elsewhere or made a file is told',
	{ skip: process.platform === 'win32' },
	(t) => {
		const repo = privateRepository(t);
		repo.commit({ one: '1', two: '2' });
		const link = path.join(repo.root, 'link');
		const lead = (target) => {
			fs.rmSync(link, { force: true });
			if (target) fs.symlinkSync(target, link);
			repo.commit(target ? {} : { link: 'plain' });
			return unrecordedChanges(repo.root, 'HEAD~1..HEAD');
		};
		assert.deepEqual(lead('one'), ['link']);
		assert.deepEqual(lead('two'), ['link']);
		assert.deepEqual(lead(null), ['link']);
	}
);

test('a commit that is gone is an error, never no change', (t) => {
	const repo = privateRepository(t);
	repo.commit({ one: '1' });
	assert.throws(() => unrecordedChanges(repo.root, `${'0'.repeat(40)}..HEAD`));
});

test('Git shows no window', (t) => {
	const repo = privateRepository(t);
	repo.commit({ one: '1' });
	started.length = 0;
	unrecordedChanges(repo.root, 'HEAD..HEAD');
	assert.deepEqual(
		started.map(([command, , { windowsHide }]) => [command, windowsHide]),
		[['git', true]]
	);
});
