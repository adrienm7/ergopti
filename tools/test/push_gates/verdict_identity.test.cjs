// tools/test/push_gates/verdict_identity.test.cjs

/**
 * ==============================================================================
 * MODULE: Identity Of A Pushed Patch Tests
 * DESCRIPTION:
 * A passing pre-push verdict is reused for the same patches only. These hold what
 * once made another patch pass for the verified one: a change of blanks, which
 * moves a Python line into another block, and a merge that holds more than its
 * two sides. A verified base that is gone must stop no push either.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { test } = require('node:test');
const Verdict = require('../push-verdict.cjs');
const { privateRepository } = require('./helpers/private_repository.cjs');

const GATES = ['format', 'js'];
/** What a push of this range runs when `GATES` passed on the recorded one. */
const decision = (repo, base, head) => Verdict.plan(repo.root, base, head, () => GATES).decision;

test('a commit amended in its blanks only is verified again', (t) => {
	const repo = privateRepository(t);
	const base = repo.commit({ 'run.py': 'if ready:\n    start()\nstop()\n' });
	const verified = repo.commit({ 'run.py': 'if ready:\n    start()\n    stop()\n' });
	Verdict.record(repo.root, base, verified, GATES);
	assert.equal(decision(repo, base, verified), 'reuse');
	repo.git('reset', '--quiet', '--hard', base);
	const amended = repo.commit({ 'run.py': 'if ready:\n    start()\n  stop()\n' });
	assert.equal(decision(repo, base, amended), 'full');
});

/** A verified branch, then the same branch merged with a dev that moved. */
function mergedBranch(t, resolve) {
	const repo = privateRepository(t);
	const base = repo.commit({ 'a.txt': 'a\n', 'b.txt': 'b\n' });
	repo.git('switch', '--quiet', '-c', 'work');
	const verified = repo.commit({ 'a.txt': 'patched\n' });
	Verdict.record(repo.root, base, verified, GATES);
	repo.git('switch', '--quiet', 'dev');
	const dev = repo.commit({ 'b.txt': 'moved\n' });
	repo.git('switch', '--quiet', 'work');
	repo.git('merge', '--quiet', '--no-commit', '--no-ff', dev);
	resolve(repo);
	return { repo, dev, head: repo.commit({}) };
}

test('a merge that applied cleanly keeps the verdict of its patches', (t) => {
	const { repo, dev, head } = mergedBranch(t, () => {});
	assert.equal(decision(repo, dev, head), 'reuse');
});

test('what a merge adds of its own is verified', (t) => {
	const { repo, dev, head } = mergedBranch(t, (own) => own.write({ 'c.txt': 'never verified\n' }));
	assert.equal(decision(repo, dev, head), 'full');
	assert.deepEqual(Verdict.patchIdentity(repo.root, dev, head).files, ['a.txt', 'c.txt']);
});

test('a passing push is recorded although the base of its last verdict is gone', (t) => {
	const repo = privateRepository(t);
	const base = repo.commit({ 'a.txt': 'a\n' });
	const head = repo.commit({ 'a.txt': 'b\n' });
	Verdict.record(repo.root, base, head, ['js']);
	const store = Verdict.readStore(repo.root);
	store.verdicts[0].base = 'f'.repeat(40);
	fs.writeFileSync(Verdict.storePath(repo.root), JSON.stringify(store));
	assert.deepEqual(Verdict.record(repo.root, base, head, ['hs']).gates, ['hs']);
});
