// tools/test/test-gate-evidence.cjs

/**
 * ==============================================================================
 * MODULE: Gate Evidence Self-Test
 * DESCRIPTION:
 * Proves that a pass is reused only for the exact commit, history, host and
 * changed files it was recorded for, that nothing but a pass is recorded, and
 * that a base result never excuses a red once the base or the host changes.
 *
 * ROOT CAUSE ENCODED:
 * `npm run verify` followed by a push ran every gate twice on the same commit,
 * 60 to 80 minutes for a large batch: only the pre-push hook kept a verdict.
 * And each red was run again on the base, although the last push had already
 * asked the same question of the same base commit.
 * ==============================================================================
 */

'use strict';

require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const Evidence = require('./lib/gate-evidence.cjs');
const { writeJournal } = require('./lib/journal-fixture.cjs');

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-evidence-'));
const root = path.join(work, 'repo');
const identity = ['-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid'];
const git = (...args) =>
	execFileSync('git', ['-C', root, ...identity, ...args], { encoding: 'utf8' }).trim();
const commit = (name, text) => {
	fs.writeFileSync(path.join(root, name), text);
	git('add', name);
	git('commit', '-q', '-m', name);
	return git('rev-parse', 'HEAD');
};
let clock = 1_000_000;
const open = (options = {}) =>
	Evidence.openEvidence({
		root,
		range: 'origin/dev..HEAD',
		files: ['a.txt', 'b.txt'],
		now: () => clock,
		host: 'host',
		...options
	});
const passed = (options, gate = 'js') => [...open(options).passed(gate)].sort();

/** A pass holds for its own commit, history, host, files and day. */
function exactKeys() {
	open().record('js', ['one', 'two']);
	assert.deepEqual(passed(), ['one', 'two']);
	open().record('js', ['three']);
	assert.deepEqual(passed(), ['one', 'three', 'two'], 'a later run adds what it proved');
	assert.deepEqual(passed({}, 'hs'), [], 'another gate proved nothing');
	assert.deepEqual(passed({ files: ['a.txt'] }), ['one', 'three', 'two'], 'fewer changed files');
	assert.deepEqual(passed({ files: ['a.txt', 'c.txt'] }), [], 'a file that run did not count');
	assert.deepEqual(passed({ host: 'other' }), [], 'another host');
	const recorded = clock;
	clock = recorded + Evidence.MAX_AGE_MS;
	assert.deepEqual(passed(), [], 'an old pass');
	clock = recorded - 1;
	assert.deepEqual(passed(), [], 'a pass from the future');
	clock = recorded;
	assert.deepEqual(passed(), ['one', 'three', 'two']);
}

/** Only the committed, checked out, clean tree has evidence. */
function cleanTreeOnly() {
	assert.equal(open({ range: null }), null, 'a working tree run has no commit to name');
	assert.equal(open({ range: 'HEAD~1..HEAD~1' }), null, 'the tested tree is not the range head');
	const started = open();
	fs.writeFileSync(path.join(root, 'a.txt'), 'edited');
	assert.equal(open(), null, 'an edited tree');
	started.record('js', ['during-an-edit']);
	git('checkout', '-q', '--', 'a.txt');
	fs.writeFileSync(path.join(root, 'untracked.txt'), 'x');
	assert.equal(open(), null, 'an untracked file');
	fs.rmSync(path.join(root, 'untracked.txt'));
	assert.ok(!passed().includes('during-an-edit'), 'a tree edited during the run proves nothing');

	const before = git('rev-parse', 'HEAD');
	commit('b.txt', 'b2');
	assert.deepEqual(passed(), [], 'another commit');
	git('reset', '-q', '--hard', before);
	const integration = git('rev-parse', 'origin/dev');
	git('update-ref', 'refs/remotes/origin/dev', 'HEAD');
	assert.deepEqual(passed({ range: `${integration}..HEAD` }), [], 'origin/dev moved');
	git('update-ref', 'refs/remotes/origin/dev', integration);
	assert.deepEqual(passed(), ['one', 'three', 'two']);
}

/** A damaged store is no evidence. */
function damagedStore() {
	const folder = path.join(root, '.git', 'ergopti-gate-evidence');
	const [name] = fs.readdirSync(folder);
	const file = path.join(folder, name);
	const text = fs.readFileSync(file, 'utf8');
	for (const damaged of [text.slice(0, -10), '', 'null', '{}', text.replace('"host"', '"hosh"')]) {
		fs.writeFileSync(file, damaged);
		assert.deepEqual(passed(), [], `a store of ${damaged.length} bytes proves nothing`);
	}
	fs.writeFileSync(file, text);
	assert.deepEqual(passed(), ['one', 'three', 'two']);
}

/** Only what ran and passed is proven, and only the rest runs again. */
function units() {
	const journal = path.join(work, 'journal');
	writeJournal(journal);
	const proven = Evidence.provenUnits;
	assert.deepEqual(proven('js', { checks: [] }, { status: 1, journal }), ['ok']);
	assert.deepEqual(proven('cross-cutting', {}, { status: null, signal: 'SIGTERM', journal }), []);
	const shards = [
		{ files: ['a', 'b'], red: ['b'] },
		{ files: ['c'], red: ['c'] }
	];
	assert.deepEqual(proven('hs', { files: ['a', 'b', 'c'] }, { status: 1, shards }), ['a']);
	assert.deepEqual(proven('format', {}, { status: 0 }), [Evidence.WHOLE]);
	assert.deepEqual(proven('ahk-suite', { files: ['x', 'y'] }, { status: 0 }), ['x', 'y']);
	for (const res of [{ status: 1 }, { skipped: 'no tool' }, { status: 0, error: new Error('x') }])
		assert.deepEqual(proven('format', {}, res), [], JSON.stringify(res));

	const gates = new Map([
		['js', { checks: ['ok', 'red'] }],
		['cross-cutting', { why: 'always' }],
		['hs', { files: ['a', 'b'] }],
		['format', { why: 'x' }],
		['go-route-plan', {}]
	]);
	const known = { js: ['ok', 'always-a'], hs: ['a', 'b'], format: [Evidence.WHOLE] };
	const { left, reused } = Evidence.splitByEvidence(
		gates,
		{ passed: (gate) => new Set(known[gate] || []) },
		['always-a', 'always-b']
	);
	assert.deepEqual(left.get('js').checks, ['red']);
	assert.deepEqual(left.get('cross-cutting').checks, ['always-b']);
	assert.equal(left.has('hs'), false, 'a suite whose files all passed does not run');
	assert.equal(left.has('format'), false);
	assert.ok(left.has('go-route-plan'), 'a gate without evidence runs whole');
	assert.deepEqual(
		[...reused],
		[
			['js', 1],
			['cross-cutting', 1],
			['hs', 2],
			['format', 1]
		]
	);
	assert.deepEqual([...Evidence.splitByEvidence(gates, null, []).left], [...gates]);
}

/** A base result is kept for its commit and host alone. */
function baseResults() {
	const at = (options = {}) =>
		Evidence.openBaseResults({ root, base: 'origin/dev', now: () => clock, host: 'h', ...options });
	at().record('js', { one: 'red', two: 'green' });
	assert.equal(at().get('js', 'one'), 'red');
	assert.equal(at().get('js', 'two'), 'green');
	assert.equal(at().get('js', 'three'), null, 'an unasked unit is unknown, not green');
	assert.equal(at().get('hs', 'one'), null);
	assert.equal(at({ base: 'HEAD' }).get('js', 'one'), null, 'another base commit');
	assert.equal(at({ host: 'with-python' }).get('js', 'one'), null, 'another host');
	const missing = at({ base: 'no-such-commit' });
	assert.equal(missing.get('js', 'one'), null, 'a base this checkout lacks knows nothing');

	const tools = path.join(work, 'tools');
	fs.mkdirSync(tools);
	fs.utimesSync(tools, 1, 1);
	const without = Evidence.hostFingerprint({ PATH: tools });
	assert.equal(Evidence.hostFingerprint({ PATH: tools }), without);
	fs.writeFileSync(path.join(tools, 'pwsh'), '');
	assert.notEqual(Evidence.hostFingerprint({ PATH: tools }), without, 'an installed tool shows');
}

/** The pre-push hook of a machine is that machine, whatever Git and npm add to PATH. */
function hookIsThisHost() {
	const seen = path.join(work, 'seen.txt');
	const probe = path.join(work, 'probe.cjs');
	const library = JSON.stringify(require.resolve('./lib/gate-evidence.cjs'));
	fs.writeFileSync(
		probe,
		`require('node:fs').writeFileSync(${JSON.stringify(seen)},` +
			`require(${library}).hostFingerprint() + '\\n' + process.env.PATH);`
	);
	const read = () => fs.readFileSync(seen, 'utf8').split('\n');
	execFileSync(process.execPath, [probe]);
	const [here, folders] = read();

	const hooks = path.join(work, 'hooks');
	fs.mkdirSync(hooks);
	fs.mkdirSync(path.join(root, 'node_modules', '.bin'), { recursive: true });
	fs.writeFileSync(
		path.join(root, 'package.json'),
		JSON.stringify({ scripts: { probe: `node ${JSON.stringify(probe)}` } })
	);
	fs.writeFileSync(path.join(hooks, 'pre-commit'), '#!/bin/sh\nnpm run --silent probe\n', {
		mode: 0o755
	});
	git('-c', `core.hooksPath=${hooks}`, 'commit', '-q', '--allow-empty', '-m', 'hook');
	const [inHook, hookFolders] = read();
	assert.notEqual(hookFolders, folders, 'the fixture must see the PATH a hook gets');
	assert.equal(inHook, here, 'a hook must find what this host proved');
}

try {
	fs.mkdirSync(root);
	git('init', '-q', '-b', 'dev');
	commit('base.txt', 'base');
	git('update-ref', 'refs/remotes/origin/dev', 'HEAD');
	commit('a.txt', 'a');
	commit('b.txt', 'b');
	exactKeys();
	cleanTreeOnly();
	damagedStore();
	units();
	baseResults();
	hookIsThisHost();
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
console.log('[OK] gate evidence: only an exact, clean, recent pass is reused.');
