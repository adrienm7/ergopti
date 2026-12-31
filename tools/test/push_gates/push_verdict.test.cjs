// tools/test/push_gates/push_verdict.test.cjs

/**
 * ==============================================================================
 * MODULE: Reusable Pre-Push Verdict Units
 * DESCRIPTION:
 * Holds each decision of push-verdict.cjs in throwaway repositories: what a push
 * may skip, what it runs again, what the store keeps and refuses, and what the
 * hook reads on the command's output.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { test } = require('node:test');
const Verdict = require('../push-verdict.cjs');
const { privateRepository } = require('./helpers/private_repository.cjs');

const FULL = 40;

/** A dev commit, and one patch of a.txt above it. */
function pushed(t) {
	const repo = privateRepository(t);
	const base = repo.commit({ 'a.txt': 'one\ntwo\nthree\nfour\nfive\nsix\n', 'b.txt': 'b\n' });
	const head = repo.commit({ 'a.txt': 'ONE\ntwo\nthree\nfour\nfive\nsix\n' });
	return { repo, base, head };
}

/** Moves the base with these files, and the patch above it. */
function rebased(repo, base, head, files) {
	repo.git('reset', '--quiet', '--hard', base);
	const moved = repo.commit(files, 'upstream');
	repo.git('cherry-pick', head);
	return { moved, head: repo.git('rev-parse', 'HEAD') };
}

test('a verdict holds the patch, its files, its gates once and in order, and the clock', (t) => {
	const { repo, base, head } = pushed(t);
	const verdict = Verdict.record(repo.root, 'HEAD~1', 'HEAD', ['js', 'format', 'js'], () => 'now');
	const { key, patchIds, files } = Verdict.patchIdentity(repo.root, base, head);
	assert.deepEqual(verdict, {
		key,
		patch_ids: patchIds,
		files,
		base,
		gates: ['format', 'js'],
		recorded_at: 'now'
	});
	assert.match(key, /^[0-9a-f]{64}$/);
	assert.equal(patchIds.length, 1);
	assert.match(patchIds[0], /^[0-9a-f]{40}$/);
	assert.deepEqual(files, ['a.txt']);
	assert.deepEqual(Verdict.readStore(repo.root), { schema_version: 1, verdicts: [verdict] });
	const own = Verdict.record(repo.root, base, head, []);
	assert.ok(Math.abs(Date.parse(own.recorded_at) - Date.now()) < 60000);
	assert.match(own.recorded_at, /^\d{4}-\d\d-\d\dT.*Z$/);
});

test('a base named by an annotated tag is recorded as its commit', (t) => {
	const { repo, base, head } = pushed(t);
	repo.git('tag', '--annotate', '-m', 'one', 'v1', base);
	assert.equal(Verdict.record(repo.root, 'v1', head, ['js']).base, base);
});

test('the store is beside the repository data, for a worktree too, and leaves nothing half written', (t) => {
	const { repo, base, head } = pushed(t);
	const file = path.join(repo.root, '.git', 'ergopti-push-verdicts.json');
	assert.equal(path.resolve(Verdict.storePath(repo.root)), file);
	assert.deepEqual(Verdict.readStore(repo.root), { schema_version: 1, verdicts: [] });
	Verdict.record(repo.root, base, head, ['js']);
	assert.deepEqual(
		fs.readdirSync(path.dirname(file)).filter((name) => name.startsWith('ergopti')),
		['ergopti-push-verdicts.json']
	);
	assert.match(fs.readFileSync(file, 'utf8'), /^\{\n\t"schema_version": 1,[^]*\n\}\n$/);
	const beside = path.join(repo.root, 'beside');
	repo.git('worktree', 'add', '--quiet', '--detach', beside);
	assert.equal(path.resolve(Verdict.storePath(beside)), file);
});

test('the identity of several commits does not depend on their order, and names each file once', (t) => {
	const { repo, base } = pushed(t);
	repo.commit({ 'z.txt': 'z\n' });
	const one = repo.commit({ 'z.txt': 'zz\n' });
	const first = Verdict.patchIdentity(repo.root, base, one);
	assert.deepEqual(first.files, ['a.txt', 'z.txt']);
	assert.equal(first.patchIds.length, 3);
	assert.deepEqual(first.patchIds, [...first.patchIds].sort());
	repo.git('reset', '--quiet', '--hard', base);
	repo.commit({ 'z.txt': 'z\n' });
	repo.commit({ 'z.txt': 'zz\n' });
	const two = repo.commit({ 'a.txt': 'ONE\ntwo\nthree\nfour\nfive\nsix\n' });
	assert.deepEqual(Verdict.patchIdentity(repo.root, base, two), first);
});

test('a renamed file counts under both its names', (t) => {
	const { repo, base } = pushed(t);
	repo.git('mv', 'b.txt', 'c.txt');
	const head = repo.commit({});
	assert.deepEqual(Verdict.patchIdentity(repo.root, base, head).files, ['a.txt', 'b.txt', 'c.txt']);
});

test('neither the colors nor the diff program of the user change an identity', (t) => {
	const { repo, base, head } = pushed(t);
	const plain = Verdict.patchIdentity(repo.root, base, head);
	repo.git('config', 'color.ui', 'always');
	repo.git('config', 'diff.external', 'false');
	assert.deepEqual(Verdict.patchIdentity(repo.root, base, head), plain);
});

test('a range without a patch is refused, by its name', (t) => {
	const { repo, head } = pushed(t);
	assert.throws(() => Verdict.patchIdentity(repo.root, head, head), {
		message: `The pushed range ${head}..${head} has no patch.`
	});
});

test('the patch leaves no file behind', (t) => {
	const { repo, base, head } = pushed(t);
	const own = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-tmp-'));
	t.after(() => fs.rmSync(own, { recursive: true, force: true }));
	const name = process.platform === 'win32' ? 'TEMP' : 'TMPDIR';
	const saved = process.env[name];
	process.env[name] = own;
	try {
		Verdict.patchIdentity(repo.root, base, head);
		assert.deepEqual(fs.readdirSync(own), []);
		assert.throws(() => Verdict.patchIdentity(repo.root, base, head, 8));
		assert.deepEqual(fs.readdirSync(own), []);
	} finally {
		if (saved === undefined) delete process.env[name];
		else process.env[name] = saved;
	}
});

test('a patch never verified runs everything', (t) => {
	const { repo, base, head } = pushed(t);
	assert.deepEqual(Verdict.plan(repo.root, base, head, assert.fail), {
		decision: 'full',
		gates: [],
		reason: 'no passing verdict of these patches'
	});
});

test('the same push runs nothing, and one more gate alone when the plan grew', (t) => {
	const { repo, base, head } = pushed(t);
	Verdict.record(repo.root, base, head, ['js', 'format']);
	const range = `${base}..${head}`;
	const asked = [];
	const select = (...args) => {
		asked.push(args);
		return ['js', 'format'];
	};
	assert.deepEqual(Verdict.plan(repo.root, 'HEAD~1', 'HEAD', select), {
		decision: 'reuse',
		gates: [],
		reason: '0 upstream file(s) since the verified base, 0 of them in the patch'
	});
	assert.deepEqual(asked, [[range, null, range]]);
	assert.deepEqual(
		Verdict.plan(repo.root, base, head, () => ['js', 'linux', 'hs']),
		{
			decision: 'gates',
			gates: ['hs', 'linux'],
			reason:
				'0 upstream file(s) since the verified base, 0 of them in the patch; gates new to the plan: linux, hs'
		}
	);
});

test('a base that moved runs again the planned gates of the files both sides changed', (t) => {
	const { repo, base, head } = pushed(t);
	Verdict.record(repo.root, base, head, ['js', 'format']);
	const apart = rebased(repo, base, head, { 'b.txt': 'moved\n' });
	const away = Verdict.plan(repo.root, apart.moved, apart.head, (range, files) => {
		assert.equal(files, null, 'no file of the patch moved');
		return ['js', 'format'];
	});
	assert.deepEqual(away, {
		decision: 'reuse',
		gates: [],
		reason: '1 upstream file(s) since the verified base, 0 of them in the patch'
	});
	const same = rebased(repo, base, head, {
		'a.txt': 'one\ntwo\nthree\nfour\nfive\nSIX\n',
		'b.txt': 'moved\n'
	});
	const asked = [];
	const both = Verdict.plan(repo.root, same.moved, same.head, (...args) => {
		asked.push(args);
		return args[1] === null ? ['js', 'format'] : ['format', 'not planned'];
	});
	assert.deepEqual(both, {
		decision: 'gates',
		gates: ['format'],
		reason: '2 upstream file(s) since the verified base, 1 of them in the patch'
	});
	assert.deepEqual(asked[1], [`${same.moved}..${same.head}`, ['a.txt'], `${base}..${same.moved}`]);
});

test('a base beside the verified one, or a verified base that is gone, runs everything', (t) => {
	const { repo, base, head } = pushed(t);
	const first = rebased(repo, base, head, { 'b.txt': 'moved\n' });
	Verdict.record(repo.root, first.moved, first.head, ['js']);
	const refused = {
		decision: 'full',
		gates: [],
		reason: 'the new base does not descend from the verified one'
	};
	assert.deepEqual(Verdict.plan(repo.root, base, head, assert.fail), refused);
	const store = Verdict.readStore(repo.root);
	store.verdicts[0].base = 'f'.repeat(FULL);
	fs.writeFileSync(Verdict.storePath(repo.root), JSON.stringify(store));
	assert.deepEqual(Verdict.plan(repo.root, base, head, assert.fail), refused);
});

test('a new record keeps the gates of the same patch only above the base it was verified on', (t) => {
	const { repo, base, head } = pushed(t);
	Verdict.record(repo.root, base, head, ['js']);
	const above = rebased(repo, base, head, { 'b.txt': 'moved\n' });
	assert.deepEqual(Verdict.record(repo.root, above.moved, above.head, ['format']).gates, [
		'format',
		'js'
	]);
	assert.equal(Verdict.readStore(repo.root).verdicts.length, 1, 'the same patch is kept once');
	assert.deepEqual(Verdict.record(repo.root, base, head, ['hs']).gates, ['hs']);
});

test('the store keeps the newest verdicts first and drops the oldest', (t) => {
	const { repo, base, head } = pushed(t);
	const old = (key) => ({ key, base, gates: [] });
	const kept = Array.from({ length: Verdict.MAX_VERDICTS }, (_, index) => old(`old ${index}`));
	assert.equal(Verdict.MAX_VERDICTS, 50);
	fs.writeFileSync(
		Verdict.storePath(repo.root),
		JSON.stringify({ schema_version: 1, verdicts: kept })
	);
	const { key } = Verdict.record(repo.root, base, head, ['js']);
	assert.deepEqual(
		Verdict.readStore(repo.root).verdicts.map((verdict) => verdict.key),
		[key, ...kept.slice(0, -1).map((verdict) => verdict.key)]
	);
});

test('a damaged store and a wrong gate name are errors, never an empty answer', (t) => {
	const { repo, base, head } = pushed(t);
	const file = Verdict.storePath(repo.root);
	for (const text of ['null', '{"schema_version":2,"verdicts":[]}', '{"schema_version":1}']) {
		fs.writeFileSync(file, text);
		assert.throws(() => Verdict.readStore(repo.root), {
			message: `Malformed push verdict store: ${file}`
		});
	}
	fs.rmSync(file);
	for (const gates of ['js', ['js', ''], ['--all'], ['JS'], ['a b'], ['js\nhs']])
		assert.throws(() => Verdict.record(repo.root, base, head, gates), {
			message: `Invalid gate list: ${JSON.stringify(gates)}`
		});
	assert.deepEqual(Verdict.readStore(repo.root).verdicts, [], 'nothing is recorded');
});

test('what is no commit, or no repository, is an error', (t) => {
	const { repo, base, head } = pushed(t);
	assert.throws(() => Verdict.plan(repo.root, 'nowhere', head, assert.fail));
	assert.throws(() => Verdict.plan(repo.root, base, '--all', assert.fail));
	Verdict.record(repo.root, base, head, ['js']);
	const store = Verdict.readStore(repo.root);
	store.verdicts[0].base = repo.git('rev-parse', `${base}^{tree}`);
	fs.writeFileSync(Verdict.storePath(repo.root), JSON.stringify(store));
	assert.equal(Verdict.plan(repo.root, base, head, assert.fail).decision, 'full');
});

test('overlap names the files of the push the remote changed, and refuses a rewrite', (t) => {
	const { repo, base, head } = pushed(t);
	const apart = rebased(repo, base, head, { 'b.txt': 'moved\n' });
	assert.deepEqual(Verdict.overlap(repo.root, base, apart.moved, base, head), []);
	const same = rebased(repo, base, head, {
		'a.txt': 'one\ntwo\nthree\nfour\nfive\nSIX\n',
		'b.txt': 'moved\n'
	});
	assert.deepEqual(Verdict.overlap(repo.root, base, same.moved, base, head), ['a.txt']);
	assert.throws(() => Verdict.overlap(repo.root, same.moved, base, base, head), {
		message: 'The remote was rewritten, not advanced.'
	});
});

test('the patch file is closed before its folder goes, which Windows requires', (t) => {
	const { repo, base, head } = pushed(t);
	const close = t.mock.method(fs, 'closeSync');
	const open = t.mock.method(fs, 'openSync');
	const remove = t.mock.method(fs, 'rmSync', () => {
		assert.deepEqual(
			close.mock.calls.map((call) => call.arguments[0]),
			open.mock.calls.map((call) => call.result)
		);
	});
	Verdict.patchIdentity(repo.root, base, head);
	assert.equal(open.mock.callCount(), 1);
	const [folder] = remove.mock.calls[0].arguments;
	assert.match(path.basename(folder), /^ergopti-push-patch-/);
	t.mock.restoreAll();
	fs.rmSync(folder, { recursive: true });
});

const COMMAND = path.join(__dirname, '..', 'push-verdict.cjs');
const PLANNER = path.join(__dirname, 'helpers', 'planner_double.cjs');

/** Runs the command as the hook does, with a planner that answers what it is asked. */
function command(root, ...args) {
	const done = spawnSync(process.execPath, ['--require', PLANNER, COMMAND, ...args], {
		cwd: root,
		// A hook runs with the repository it was called from: the command answers for its folder.
		env: { ...process.env, GIT_DIR: path.join(root, 'absent') },
		encoding: 'utf8'
	});
	return { status: done.status, out: done.stdout, said: done.stderr };
}

test('the command says a decision in one word, and its reason aside', (t) => {
	const { repo, base, head } = pushed(t);
	assert.deepEqual(command(repo.root, 'plan', base, head), {
		status: 0,
		out: 'full\n',
		said: 'pre-push verdict: full (no passing verdict of these patches).\n'
	});
	const gates = path.join(repo.root, '.git', 'gates.json');
	fs.writeFileSync(gates, JSON.stringify({ gates: ['of-range', 'of-own'] }));
	assert.deepEqual(command(repo.root, 'record', base, head, gates), {
		status: 0,
		out: '',
		said: ''
	});
	assert.equal(command(repo.root, 'plan', base, head).out, 'reuse\n');
	const same = rebased(repo, base, head, { 'a.txt': 'one\ntwo\nthree\nfour\nfive\nSIX\n' });
	assert.equal(
		command(repo.root, 'plan', same.moved, same.head).out,
		'gates=of-range,planned\n',
		'the planner double answers of-range for a.txt read over the upstream range'
	);
});

test('the command prints an overlap a line at a time', (t) => {
	const { repo, base, head } = pushed(t);
	const own = repo.commit({ 'c.txt': 'c\n' });
	const same = rebased(repo, base, head, {
		'a.txt': 'one\ntwo\nthree\nfour\nfive\nSIX\n',
		'c.txt': 'theirs\n'
	});
	assert.deepEqual(command(repo.root, 'overlap', base, same.moved, base, own), {
		status: 0,
		out: 'a.txt\nc.txt\n',
		said: ''
	});
});

test('the command prints the base of a push, and says when a nearer one was found', (t) => {
	const { repo, base, head } = pushed(t);
	const own = repo.commit({ 'c.txt': 'c\n' });
	const asked = () => command(repo.root, 'base', 'origin', own, base);
	assert.deepEqual(asked(), { status: 0, out: `${base}\n`, said: '' });
	repo.git('update-ref', 'refs/remotes/origin/dev', base);
	repo.git('update-ref', 'refs/remotes/origin/work', head);
	assert.deepEqual(asked(), {
		status: 0,
		out: `${head}\n`,
		said: `pre-push: compared with ${head.slice(0, 10)}, already pushed: 1 file(s) differ, not 2.\n`
	});
});

test('an incomplete or unknown command fails and says its usage', (t) => {
	const { repo, base, head } = pushed(t);
	const wrong = [
		[],
		['base', 'origin', head],
		['base', 'origin', head, base, 'more'],
		['plan', base],
		['plan', base, head, 'more'],
		['record', base, head],
		['record', base, head, 'gates.json', 'more'],
		['overlap', base, head, base],
		['overlap', base, head, base, head, 'more'],
		['other', base, head],
		['other', base, head, 'gates.json'],
		['other', base, head, base, head]
	];
	for (const args of wrong) {
		const { status, out, said } = command(repo.root, ...args);
		assert.deepEqual([status, out], [1, ''], args.join(' '));
		assert.match(
			said,
			/^push-verdict: Usage: push-verdict base <remote> <head> <fallback> \| plan/
		);
	}
	const missing = command(repo.root, 'plan', 'nowhere', head);
	assert.equal(missing.status, 1);
	assert.match(missing.said, /^push-verdict: /);
});
