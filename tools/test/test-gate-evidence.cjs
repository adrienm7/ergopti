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
const repoPaths = require('../lib/repo-paths.cjs');
const Evidence = require('./lib/gate-evidence.cjs');
const { MAX_CHANGED, createCarrier, reachOf, readsHistory } = require('./lib/carried-evidence.cjs');
const { runStaticFirst, staticPart, thenRelease } = require('./lib/static-gates.cjs');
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
		{ passed: (gate) => new Set(known[gate] || []), carried: () => new Map() },
		['always-a', 'always-b']
	);
	assert.deepEqual(left.get('js').checks, ['red']);
	assert.deepEqual(left.get('cross-cutting').checks, ['always-b']);
	assert.equal(left.has('hs'), false, 'a suite whose files all passed does not run');
	assert.equal(left.has('format'), false);
	assert.ok(left.has('go-route-plan'), 'a gate without evidence runs whole');
	const words = (count) => `${count} unit(s) already passed on this exact commit`;
	assert.deepEqual(
		[...reused],
		[
			['js', words(1)],
			['cross-cutting', words(1)],
			['hs', words(2)],
			['format', words(1)]
		]
	);
	assert.deepEqual([...Evidence.splitByEvidence(gates, null, []).left], [...gates]);
}

/** What passed before the fix is kept when the fix does not reach it, and named. */
function carriedUnits() {
	const first = 'a'.repeat(40);
	const units = {
		js: [{ files: ['a.txt'], units: ['reads-a', 'reads-b', 'always'] }],
		hs: [{ files: ['a.txt'], units: ['one.lua', 'two.lua'] }],
		format: [{ files: ['a.txt'], units: [Evidence.WHOLE] }],
		'go-route-plan': [{ files: ['a.txt'], units: [Evidence.WHOLE] }]
	};
	const selection = new Map([
		['hs', { files: ['two.lua'], unscoped: [] }],
		['format', { changedOnly: true }]
	]);
	const rules = { isAlwaysRun: (id) => id === 'always', ownerOf: () => undefined };
	const carry = (options = {}) =>
		createCarrier({
			earlier: [{ commit: first, units }],
			files: ['a.txt', 'b.txt'],
			changedSince: () => ['b.txt'],
			reached: (_, files) => reachOf(files, selection, new Set(['reads-b']), rules),
			...options
		});
	const kept = (gate, wanted, options) => [...carry(options)(gate, wanted).keys()];
	assert.deepEqual(kept('js', ['reads-a', 'reads-b', 'always', 'never-ran']), ['reads-a']);
	assert.deepEqual(kept('hs', ['one.lua', 'two.lua']), ['one.lua']);
	assert.deepEqual(kept('format', [Evidence.WHOLE]), [], 'a gate the fix selects runs whole');
	assert.deepEqual(kept('go-route-plan', [Evidence.WHOLE]), [Evidence.WHOLE]);

	// When unsure, everything runs again.
	const unsure = [
		['a commit this checkout lost', { changedSince: () => null }],
		['a changed dependency', { changedSince: () => ['b.txt', 'package-lock.json'] }],
		[
			'a changed test runner',
			{ changedSince: () => ['b.txt', repoPaths.rel('tools.test', 'run-js-suite.cjs')] }
		],
		['a file that run did not count', { files: ['a.txt', 'b.txt', 'c.txt'] }]
	];
	for (const [why, options] of unsure) {
		assert.deepEqual(kept('js', ['reads-a'], options), [], why);
		assert.deepEqual(kept('hs', ['one.lua'], options), [], why);
	}
	// A commit far behind is not worth its plan: all runs again, without planning.
	const far = Array.from({ length: MAX_CHANGED + 1 }, (_, i) => `${i}.txt`);
	const unplanned = () => assert.fail('no selection is planned for a far commit');
	assert.deepEqual(kept('js', ['reads-a'], { changedSince: () => far, reached: unplanned }), []);
	const uncovered = new Map([['hs', { files: ['two.lua'], unscoped: ['runtime.lua'] }]]);
	const blind = { reached: (_, files) => reachOf(files, uncovered, new Set(), rules) };
	assert.deepEqual(kept('hs', ['one.lua'], blind), [], 'no test covers a changed file');

	// The newest commit that still holds is the one named.
	const second = 'b'.repeat(40);
	const twice = carry({
		earlier: [
			{ commit: second, units: { js: [{ files: ['a.txt'], units: ['reads-a'] }] } },
			{ commit: first, units }
		]
	});
	assert.deepEqual([...twice('js', ['reads-a'])], [['reads-a', second]]);

	const sources = (source) => () => [{ source }];
	for (const text of [
		"git(root, ['merge-base', 'HEAD', base])",
		"execFileSync('git', ['log', '-1'])",
		'process.env.VERIFY_CHANGE_SCOPE'
	])
		assert.ok(readsHistory({}, sources(text)), text);
	for (const text of ["['log', 'info'].map(f)", ' * With a range: git log -1 says when.'])
		assert.ok(!readsHistory({}, sources(text)), text);
}

/** The store hands the earlier commits of this host over, the newest first. */
function earlierCommits() {
	const here = git('rev-parse', 'HEAD');
	const seen = [];
	const carrierOf = (earlier) => {
		seen.push(...earlier);
		return (gate, wanted) => new Map(wanted.map((unit) => [unit, earlier[0].commit]));
	};
	commit('c.txt', 'c');
	const evidence = open({ files: ['a.txt', 'b.txt', 'c.txt'], carrierOf });
	const gates = new Map([['js', { checks: ['one', 'four'] }]]);
	const { left, reused } = Evidence.splitByEvidence(gates, evidence, []);
	assert.equal(left.size, 0);
	assert.equal(
		reused.get('js'),
		`2 unit(s) passed on ${here.slice(0, 10)} and nothing changed since reaches them`
	);
	assert.deepEqual(
		seen.map((record) => record.commit),
		[here],
		'the commit under test is no earlier one'
	);
	assert.deepEqual(seen[0].units.js[0].units, ['one', 'three', 'two']);
	seen.length = 0;
	const elsewhere = {
		files: ['a.txt'],
		host: 'other',
		carrierOf: (all) => (seen.push(...all), () => new Map())
	};
	open(elsewhere).carried('js', ['one']);
	assert.deepEqual(seen, [], "what another host proved is not this one's");
	git('reset', '-q', '--hard', here);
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

/** What only reads the tree runs first, and its red ends the run there. */
function staticFirst() {
	const { selectGates } = require('./verify-change.cjs');
	const driver = repoPaths.rel('ergoptia.macos');
	const gates = selectGates([
		`${driver}/tests/meta/test_no_such.lua`,
		`${driver}/init.lua`,
		repoPaths.rel('tools.test', 'verify-change.cjs')
	]);
	const always = gates.get('js').checks.slice(0, 2);
	const first = staticPart(gates, always);
	assert.deepEqual(first.get('js').checks, always);
	const [meta, all] = [first, gates].map((selected) => selected.get('hs')?.files ?? []);
	assert.ok(meta.length > 0 && meta.length < all.length, `${meta.length} of ${all.length}`);
	assert.ok(meta.every((file) => file.includes('/tests/meta/')));

	const runs = [];
	const runner = (code) => (selected) => (runs.push([...selected.keys()]), code);
	assert.equal(runStaticFirst(gates, { isKept: true, always, run: runner(1) }), 1);
	assert.deepEqual(runs, [[...first.keys()]], 'a static red lets nothing else run');
	runs.length = 0;
	assert.equal(runStaticFirst(gates, { isKept: true, always, run: runner(0) }), 0);
	assert.deepEqual(runs, [[...first.keys()], [...gates.keys()]]);
	runs.length = 0;
	runStaticFirst(gates, { isKept: false, always, run: runner(0) });
	assert.equal(runs.length, 1, 'without evidence the same gates would run twice');
}

/**
 * What a run holds is there until its last gate ends. The list of the changed files was
 * removed as soon as the first of the two runs answered later, and the literal ratchets of
 * the second refused a sound push for want of it.
 */
async function heldToTheEnd() {
	const gates = new Map([
		['format', {}],
		['js', { checks: [] }]
	]);
	const holding = (answer) => {
		const seen = [];
		let isHeld = true;
		const run = (selected) => (seen.push(`${selected.size} ${isHeld}`), answer());
		const outcome = thenRelease(
			() => runStaticFirst(gates, { isKept: true, always: [], run }),
			() => (isHeld = false)
		);
		return { seen, outcome, isHeld: () => isHeld };
	};
	for (const answer of [() => 0, () => new Promise((resolve) => setImmediate(resolve, 0))]) {
		const held = holding(answer);
		assert.equal(await held.outcome, 0);
		assert.deepEqual(held.seen, ['2 true', '2 true'], 'both runs find what is held');
		assert.equal(held.isHeld(), false, 'then it is released');
	}
	const failed = holding(() => Promise.reject(new Error('stopped')));
	await assert.rejects(failed.outcome, /stopped/);
	assert.equal(failed.isHeld(), false, 'a run that fails releases it too');
	let released = 0;
	const thrown = () => {
		throw new Error('at once');
	};
	assert.throws(() => thenRelease(thrown, () => (released += 1)), /at once/);
	assert.equal(released, 1);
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

/** Of a Windows run under Wine, only the files that ran to a pass are proven. */
function windowsUnits() {
	const listedFiles = [
		'unit/A.ahk',
		'unit/silent.ahk',
		'unit/red.ahk',
		'meta/cut.ahk',
		'meta/old.ahk'
	].map((name) => `${repoPaths.rel('ergoptia.windows', 'tests')}/${name}`);
	const reported = ['unit/a.ahk', 'unit/red.ahk', 'meta/cut.ahk', 'meta/old.ahk'].map((file) => ({
		file,
		test: 't',
		status: 'pass'
	}));
	const provenBy = (status, wineReport, listed = listedFiles) =>
		Evidence.provenUnits(
			'ahk-suite',
			{ files: listed },
			{
				status,
				wine: {
					unlisted: [],
					stale: [],
					loadFailures: [],
					notRun: [],
					tests: reported,
					...wineReport
				}
			}
		);
	assert.deepEqual(provenBy(0, {}), listedFiles, 'a complete green run proves every file');
	assert.deepEqual(provenBy(0, {}, null), [Evidence.WHOLE], 'or the whole suite');
	assert.deepEqual(provenBy(0, { notRun: ['meta/cut.ahk'] }, null), []);
	assert.deepEqual(
		provenBy(1, {
			notRun: ['meta/cut.ahk'],
			unlisted: [{ file: 'unit/red.ahk' }],
			stale: [{ file: 'meta/old.ahk' }]
		}),
		[listedFiles[0]],
		'neither a cut, a red, a stale nor a silent file of a cut run is reused as a pass'
	);
	assert.deepEqual(
		provenBy(1, { tests: [], loadFailures: [{ file: 'tests/run_all.ahk', output: 'x' }] }),
		[],
		'a driver that does not load proves nothing'
	);
}

async function main() {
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
	windowsUnits();
	carriedUnits();
	earlierCommits();
	baseResults();
	hookIsThisHost();
	staticFirst();
	await heldToTheEnd();
	console.log('[OK] gate evidence: only an exact, clean, recent pass is reused.');
}

thenRelease(main, () => fs.rmSync(work, { recursive: true, force: true })).catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
