// tools/test/test-audit-workflow-worktrees.cjs

/**
 * ==============================================================================
 * MODULE: Audit Workflow Worktree Test
 * DESCRIPTION:
 * States what the workflow answers about the fix worktree of a scope, which
 * commit it accepts as the fix of a finding and what the status lists.
 *
 * FEATURES & RATIONALE:
 * 1. Real Git worktrees beside a throwaway repository.
 * 2. Each rule of a fix commit is met by one commit and missed by another.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Workflow = require('../audit/workflow.cjs');
const { rel } = require('../lib/repo-paths.cjs');
const { withAudit, finding } = require('./lib/audit-workflow-fixture.cjs');

const WINDOWS = rel('ergoptia.windows');
const MACOS = rel('ergoptia.macos');
const SHARED = rel('ergoptia.shared');
const TOOLS_TEST = rel('tools.test');
const WORKFLOWS = `${rel('github')}/workflows`;

const run = (fixture, ...argv) => Workflow.run([...argv, '--root', fixture.root]);

/** Each line of `git worktree list --porcelain -z`. */
function listing() {
	const raw = [
		'stray',
		'HEAD 0',
		'worktree /a',
		'HEAD 1',
		'branch refs/heads/fix/x',
		'bare',
		'',
		'worktree /b',
		'detached',
		'locked',
		'prunable gone away ',
		'',
		'worktree /c',
		'locked in use',
		'prunable',
		'branch x/refs/heads/y',
		'bare',
		''
	].join('\0');
	assert.deepEqual(Workflow.parseWorktrees(raw), [
		{ path: '/a', head: '1', branch: 'fix/x' },
		{ path: '/b', detached: true, locked: true, prunable: 'gone away' },
		{ path: '/c', locked: 'in use', prunable: true, branch: 'x/refs/heads/y' }
	]);
}

/** Which branch names belong to a scope. */
function branches() {
	for (const branch of ['ahk', 'fix/ahk-audit', 'x_autohotkey', 'AHK/1'])
		assert.ok(Workflow.branchMatchesScope(branch, 'ahk'), branch);
	for (const branch of ['hs', 'fix-hammerspoon', 'macos_x'])
		assert.ok(Workflow.branchMatchesScope(branch, 'hammerspoon'), branch);
	for (const [branch, scope] of [
		['ahkx', 'ahk'],
		['xahk', 'ahk'],
		['hs', 'ahk'],
		['ahk', 'hammerspoon'],
		['hsx', 'hammerspoon'],
		[undefined, 'ahk'],
		['', 'ahk']
	])
		assert.equal(Workflow.branchMatchesScope(branch, scope), false, `${branch} ${scope}`);
}

/** No worktree yet, then the folder taken, then another of the scope at work. */
function absent(fixture) {
	const expected = path.join(fixture.parent, 'proj-fix-ahk');
	assert.equal(Workflow.canonicalWorktree(fixture.root, 'AutoHotkey'), expected);
	const missing = {
		scope: 'ahk',
		root: fixture.root,
		expected_path: expected,
		state: 'missing',
		action: 'create_explicitly',
		can_create: true
	};
	assert.deepEqual(run(fixture, 'preflight', '--scope', 'ahk'), missing);
	// Neither an unrelated worktree nor the repository's own branch competes.
	fixture.git('switch', '-q', '-c', 'own/ahk-work');
	const other = fixture.worktree('elsewhere', 'topic/tidy');
	fixture.worktree('proj-fix-hs', 'x/other');
	assert.deepEqual(run(fixture, 'preflight', '--scope', 'ahk'), missing);
	const byPath = ['a_fix_autohotkey', 'b-fix-ahk'].map(
		(name, i) => fixture.worktree(name, `topic/p${i}`).path
	);
	const byBranch = fixture.worktree('c', 'fix/autohotkey');
	other.git('switch', '-q', '--detach');
	const blocked = run(fixture, 'preflight', '--scope', 'ahk');
	assert.equal(blocked.state, 'blocked');
	assert.equal(blocked.reason, 'another_scope_worktree_is_active');
	assert.deepEqual(
		blocked.competing.sort((a, b) => a.path.localeCompare(b.path)),
		[
			{ path: byPath[0], branch: 'topic/p0', head: fixture.sha },
			{ path: byPath[1], branch: 'topic/p1', head: fixture.sha },
			{ path: byBranch.path, branch: 'fix/autohotkey', head: fixture.sha }
		]
	);
	// A detached one competes by its folder alone, and is listed without a branch.
	fixture.git('-C', byPath[0], 'switch', '-q', '--detach');
	const listed = run(fixture, 'preflight', '--scope', 'ahk').competing;
	assert.equal(listed.find((c) => c.path === byPath[0]).branch, null);
	fs.mkdirSync(expected);
	assert.deepEqual(run(fixture, 'preflight', '--scope', 'ahk'), {
		scope: 'ahk',
		root: fixture.root,
		expected_path: expected,
		state: 'blocked',
		reason: 'canonical_path_exists_but_is_not_registered'
	});
}

/** A bare repository named after the scope has neither a branch nor a commit to show. */
function bareNeighbour(fixture) {
	const bare = path.join(fixture.parent, 'store_fix_ahk');
	fixture.git('clone', '-q', '--bare', fixture.root, bare);
	const checkout = path.join(fixture.parent, 'checkout');
	fixture.git('-C', bare, 'worktree', 'add', '-q', '-b', 'topic/x', checkout);
	const asked = Workflow.run(['preflight', '--scope', 'ahk', '--root', checkout]);
	assert.equal(asked.reason, 'another_scope_worktree_is_active');
	assert.deepEqual(asked.competing, [{ path: bare, branch: null, head: null }]);
}

/** Folder names that claim the Hammerspoon scope, and names that only look like it. */
function competing(fixture) {
	const state = () => run(fixture, 'preflight', '--scope', 'hs').state;
	for (const [i, name] of [
		'fix-ahk',
		'x-fix-hsx',
		'x-prefix-hs',
		'x-fix',
		'y-fix-hs-old'
	].entries())
		fixture.worktree(name, `topic/n${i}`);
	assert.equal(state(), 'missing');
	for (const [i, name] of ['x-fix-hs', 'x_fix_hammerspoon', 'x-fix_macos'].entries()) {
		const made = fixture.worktree(name, `topic/c${i}`);
		assert.equal(state(), 'blocked', name);
		fixture.git('worktree', 'remove', made.path);
	}
}

/** The canonical worktree: ready to resume, or why it is not. */
function canonical(fixture) {
	const tree = fixture.worktree('proj-fix-ahk', 'fix/ahk-audit');
	const base = { scope: 'ahk', root: fixture.root, expected_path: tree.path };
	const ready = {
		...base,
		state: 'ready',
		action: 'resume',
		branch: 'fix/ahk-audit',
		head: fixture.sha,
		dirty: false,
		dirty_count: 0,
		dirty_paths: [],
		preserve_existing_changes: true
	};
	assert.deepEqual(run(fixture, 'preflight', '--scope', 'ahk'), ready);
	tree.write('kept.txt', 'x');
	tree.git('add', 'kept.txt');
	tree.git('commit', '-q', '-m', 'add');
	tree.git('mv', 'kept.txt', 'moved.txt');
	for (let i = 0; i < 21; i++) tree.write(`n/${String(i).padStart(2, '0')}`, '');
	const dirty = run(fixture, 'preflight', '--scope', 'ahk');
	assert.equal(dirty.dirty, true);
	assert.equal(dirty.dirty_count, 22);
	// A rename is listed under its new name, and twenty paths are enough to act.
	assert.deepEqual(dirty.dirty_paths.slice(0, 3), ['moved.txt', 'n/00', 'n/01']);
	assert.equal(dirty.dirty_paths.length, 20);
	const blocked = (reason, branch) => ({ ...base, state: 'blocked', reason, branch });
	fixture.git('worktree', 'lock', tree.path);
	assert.deepEqual(
		run(fixture, 'preflight', '--scope', 'ahk'),
		blocked('worktree_locked', 'fix/ahk-audit')
	);
	fixture.git('worktree', 'unlock', tree.path);
	tree.git('switch', '-q', '-c', 'topic/x');
	assert.deepEqual(
		run(fixture, 'preflight', '--scope', 'ahk'),
		blocked('canonical_path_has_wrong_branch', 'topic/x')
	);
	tree.git('switch', '-q', '--detach');
	assert.deepEqual(
		run(fixture, 'preflight', '--scope', 'ahk'),
		blocked('canonical_path_has_wrong_branch', null)
	);
	tree.git('switch', '-q', 'fix/ahk-audit');
	const link = fs.readFileSync(path.join(tree.path, '.git'));
	fs.rmSync(path.join(tree.path, '.git'));
	assert.deepEqual(
		run(fixture, 'preflight', '--scope', 'ahk'),
		blocked('worktree_prunable', 'fix/ahk-audit')
	);
	fs.writeFileSync(path.join(tree.path, '.git'), link);
	fs.rmSync(tree.path, { recursive: true, force: true });
	assert.throws(() => run(fixture, 'preflight', '--scope', 'ahk'), {
		message: `registered canonical worktree is missing on disk: ${tree.path}`
	});
}

/** On Windows the file system ignores case, so two spellings name one folder. */
function casing(fixture) {
	const tree = fixture.worktree('PROJ-fix-ahk', 'fix/ahk');
	assert.equal(run(fixture, 'preflight', '--scope', 'ahk').state, 'blocked');
	const { platform } = process;
	Object.defineProperty(process, 'platform', { value: 'win32' });
	try {
		// Git's record is taken for the canonical one, whose own spelling is absent.
		assert.throws(() => run(fixture, 'preflight', '--scope', 'ahk'), /missing on disk/);
	} finally {
		Object.defineProperty(process, 'platform', { value: platform });
	}
	assert.ok(fs.existsSync(tree.path));
}

const TRAILER = (id) => `fix: a thing\n\nAudit-Finding: ${id}`;

/** A fix commit: its parents, its trailer and the files it must and must not hold. */
function fixes(fixture) {
	const report = fixture.report(undefined, { ids: ['AHK-001', 'AHK-002'] });
	const verify = (...argv) => run(fixture, 'verify-commit', '--report', report, ...argv);
	assert.throws(() => verify(), { message: 'verify-commit requires --id' });
	assert.throws(() => verify('--id', 'ahk-009'), {
		message: 'finding is not in the manifest: AHK-009'
	});
	assert.throws(() => verify('--id', 'AHK-001'), {
		message: 'canonical worktree is not ready: missing'
	});
	const tree = fixture.worktree('proj-fix-ahk', 'fix/ahk');
	tree.git('switch', '-q', '-c', 'topic/x');
	assert.throws(() => verify('--id', 'AHK-001'), {
		message: 'canonical worktree is not ready: canonical_path_has_wrong_branch'
	});
	tree.git('switch', '-q', 'fix/ahk');
	const production = `${WINDOWS}/core/a.ahk`;
	const test = `${WINDOWS}/tests/unit/test_a.ahk`;
	const commit = (files, message = TRAILER('AHK-001')) => tree.commit(message, files);
	const good = commit([production, test]);
	assert.deepEqual(verify('--id', 'AHK-001'), {
		scope: 'ahk',
		id: 'AHK-001',
		commit: good,
		files: [production, test],
		production: [production],
		tests: [test]
	});
	commit(['n.txt'], 'chore: unrelated');
	assert.equal(verify('--id', 'AHK-001', '--commit', good.slice(0, 12)).commit, good);
	const accepts = (files, id = 'AHK-001') => {
		commit(files, TRAILER(id));
		return verify('--id', id);
	};
	const refuses = (files, message, id = 'AHK-001', text = TRAILER(id)) => {
		commit(files, text);
		assert.throws(() => verify('--id', id), { message }, String(files));
	};
	const trailer = 'commit must contain exactly one Audit-Finding: AHK-001 trailer';
	refuses([production, test], trailer, 'AHK-001', 'fix: no trailer');
	refuses([], trailer, 'AHK-001', TRAILER('AHK-002'));
	refuses([], trailer, 'AHK-001', `${TRAILER('AHK-001')}\nAudit-Finding: AHK-001`);
	const artifacts = 'audit fix commits must not mutate immutable audit artifacts';
	refuses([production, test, `${rel('docs.audits')}/ahk/x.md`], artifacts);
	const unproduced = 'audit fix commit has no production change for the selected scope';
	const untested = 'audit fix commit has no regression test for the selected scope';
	refuses([test], unproduced);
	refuses([`${MACOS}/core/a.lua`, test], unproduced);
	refuses([`${SHARED}/tests/x.lua`, test], unproduced);
	refuses([`x/${production}`, test], unproduced);
	refuses([`${WINDOWS}/Tests/b.ahk`, test], unproduced);
	// Tooling does not fix a finding that names no test or CI cause.
	refuses(['package.json', test], unproduced);
	assert.deepEqual(accepts([`${SHARED}/core/x.lua`, test]).production, [`${SHARED}/core/x.lua`]);
	const lua = `${WINDOWS}/tests/test_b.lua`;
	const tool = `${TOOLS_TEST}/test-a.cjs`;
	const module = `${TOOLS_TEST}/test-b.js`;
	const swift = `${WINDOWS}/launcher/Tests/T.swift`;
	assert.deepEqual(
		accepts([production, lua, tool, module, swift]).tests,
		[lua, swift, tool, module].sort()
	);
	refuses(
		[
			production,
			`${WINDOWS}/tests/notes.md`,
			`x/${tool}`,
			`${tool}.bak`,
			`${TOOLS_TEST}/a.cjs`,
			`${WINDOWS}/launcher/Tests/notes.md`,
			`x/${swift}`,
			`${SHARED}/tests/y.lua`
		],
		untested
	);
}

/** A finding about the test runner is fixed by the runner's own files. */
function runners(fixture) {
	const report = fixture.report(
		(m) => (m.findings[0].root_cause = `${TOOLS_TEST}/run.cjs exits early`)
	);
	const tree = fixture.worktree('proj-fix-ahk', 'fix/ahk');
	const production = `${WINDOWS}/core/a.ahk`;
	const tool = `${TOOLS_TEST}/test-a.cjs`;
	const verify = () => run(fixture, 'verify-commit', '--report', report, '--id', 'AHK-001');
	const accepts = (files) => {
		tree.commit(TRAILER('AHK-001'), files);
		return verify();
	};
	const infrastructure = [
		`${WORKFLOWS}/ci.yml`,
		'package.json',
		`${WINDOWS}/tests/run_all.ahk`,
		`${WINDOWS}/tests/test_framework.ahk`,
		`${TOOLS_TEST}/lib/helper.js`,
		`${TOOLS_TEST}/runner.cjs`
	];
	assert.deepEqual(accepts([...infrastructure, tool]).production, [...infrastructure].sort());
	const others = [
		`x/${TOOLS_TEST}/runner.cjs`,
		`${TOOLS_TEST}/runner.cjs.bak`,
		`x/${WORKFLOWS}/a.yml`
	];
	assert.throws(() => accepts([tool, ...others]), /no production change/);
	// With a driver change the runner files are not counted as production.
	assert.deepEqual(accepts([production, 'package.json', tool]).production, [production]);
}

/** A fix is one commit on the line of the audited one. */
function history(fixture) {
	const report = fixture.report();
	const tree = fixture.worktree('proj-fix-ahk', 'fix/ahk');
	const files = [`${WINDOWS}/core/a.ahk`, `${WINDOWS}/tests/unit/test_a.ahk`];
	const verify = (...argv) =>
		run(fixture, 'verify-commit', '--report', report, '--id', 'AHK-001', ...argv);
	tree.commit(TRAILER('AHK-001'), files);
	tree.git('switch', '-q', '-c', 'side', 'HEAD~1');
	tree.commit('chore: side', ['side.txt']);
	tree.git('switch', '-q', 'fix/ahk');
	tree.git('merge', '-q', '--no-ff', 'side', '-m', TRAILER('AHK-001'));
	assert.throws(() => verify(), {
		message: 'audit fix commit must be a non-merge commit with one parent'
	});
	tree.git('switch', '-q', '--orphan', 'alone');
	const orphan = tree.commit(TRAILER('AHK-001'), files);
	tree.git('switch', '-q', 'fix/ahk');
	assert.throws(() => verify('--commit', orphan), {
		message: 'commit does not descend from the audited SHA'
	});
}

/** What the causes that name test infrastructure look like. */
function causes(fixture) {
	const tree = fixture.worktree('proj-fix-ahk', 'fix/ahk');
	const tool = `${TOOLS_TEST}/test-a.cjs`;
	tree.commit(TRAILER('AHK-001'), ['package.json', tool]);
	for (const [cause, named] of [
		['tests/run_all.ahk is wrong', true],
		['the (tests/unit) loop', true],
		[`see ${WORKFLOWS}/ci.yml`, true],
		[`see ${TOOLS_TEST}/x`, true],
		['contests/ are wrong', false],
		['the test is wrong', false]
	]) {
		const report = fixture.report(
			(m) => (m.findings = [finding('AHK-001', { root_cause: cause })])
		);
		const verify = () => run(fixture, 'verify-commit', '--report', report, '--id', 'AHK-001');
		if (named) assert.deepEqual(verify().production, ['package.json'], cause);
		else assert.throws(verify, /no production change/, cause);
	}
}

/** The completion of each finding, read from the worktree's commits. */
function status(fixture) {
	const report = fixture.report(undefined, { ids: ['AHK-001', 'AHK-002', 'AHK-003'] });
	const ask = () => run(fixture, 'status', '--report', report);
	assert.throws(ask, { message: 'canonical worktree is not ready: missing' });
	const tree = fixture.worktree('proj-fix-ahk', 'fix/ahk');
	const files = (n) => [`${WINDOWS}/core/${n}.ahk`, `${WINDOWS}/tests/unit/test_${n}.ahk`];
	const second = tree.commit(`fix: two\n\nbody\naudit-finding:  ahk-002  `, files('b'));
	tree.commit('fix: not a trailer: Audit-Finding: AHK-003 inline', []);
	tree.commit(TRAILER('HS-004'));
	tree.write('local.txt', 'kept');
	assert.deepEqual(ask(), {
		scope: 'ahk',
		report,
		audited_sha: fixture.sha,
		worktree: tree.path,
		branch: 'fix/ahk',
		head: tree.git('rev-parse', 'HEAD'),
		dirty: true,
		dirty_count: 1,
		completed: { 'AHK-002': second },
		open: ['AHK-001', 'AHK-003'],
		next_open: 'AHK-001'
	});
	fs.rmSync(path.join(tree.path, 'local.txt'));
	const bad = tree.commit(TRAILER('AHK-001'), [`${WINDOWS}/core/c.ahk`]);
	assert.throws(ask, {
		message:
			`finding AHK-001 completion commit ${bad} is invalid: ` +
			'audit fix commit has no regression test for the selected scope'
	});
	tree.git('reset', '-q', '--hard', 'HEAD~1');
	const again = tree.commit(TRAILER('AHK-002'), files('d'));
	assert.throws(ask, {
		message: `finding AHK-002 has multiple completion commits: ${again} and ${second}`
	});
	tree.git('reset', '-q', '--hard', 'HEAD~1');
	// A trailer may be the whole message.
	const whole = tree.commit('Audit-Finding: AHK-003', files('e'));
	assert.equal(ask().completed['AHK-003'], whole);
	tree.git('reset', '-q', '--hard', 'HEAD~1');
	tree.commit(`${TRAILER('AHK-007')}\nAudit-Finding: AHK-008`);
	assert.throws(ask, { message: 'unknown Audit-Finding trailer(s): AHK-007, AHK-008' });
	tree.git('reset', '-q', '--hard', 'HEAD~1');
	tree.git('switch', '-q', '--orphan', 'fix/ahk-alone');
	tree.commit('start again');
	assert.throws(ask, {
		message: `audited SHA ${fixture.sha} is not an ancestor of the worktree HEAD`
	});
}

listing();
branches();
for (const scenario of [
	absent,
	bareNeighbour,
	competing,
	canonical,
	casing,
	fixes,
	runners,
	history,
	causes,
	status
])
	withAudit(scenario);
console.log('audit workflow worktrees: ok');
