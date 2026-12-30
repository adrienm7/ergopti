// tools/test/push_gates/change_verdict.test.cjs

/**
 * ==============================================================================
 * MODULE: Change Verdict Units
 * DESCRIPTION:
 * Holds the words of a verdict, the journals it reads and the worktree the base
 * runs in, whose link to the shared dependencies must never be followed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const childProcess = require('node:child_process');
const { test } = require('node:test');

// Before the module is loaded: it keeps the function it starts Git with.
const startProcess = childProcess.spawnSync;
let intercept = null;
childProcess.spawnSync = (command, args, options) =>
	intercept?.(command, args, options) ?? startProcess(command, args, options);
const Verdict = require('../lib/change-verdict.cjs');
const { UNNAMED } = require('../lib/lua-shards.cjs');
const { privateRepository } = require('./helpers/private_repository.cjs');

/** Classifies these reds, with what the re-run and the base were asked. */
function classify(failed, options = {}) {
	const asked = { retry: [], baseline: [], changed: 0 };
	const verdict = Verdict.classifyFailures({
		failed,
		requiresOf: (id) => [`need of ${id}`],
		missing: (names) => (names[0] === 'need of absent' ? [{ name: 'tool', why: 'gone' }] : []),
		retry: (ids) => {
			asked.retry.push(ids);
			return ids.filter((id) => id !== 'once');
		},
		baseline: (ids) => {
			asked.baseline.push(ids);
			return { failed: ['old', 'unsure'], unknown: ['unsure'] };
		},
		...options
	});
	return { verdict, asked };
}

test('each red falls in one class, from what was run', () => {
	const { verdict, asked } = classify(['absent', 'once', 'old', 'unsure', 'new']);
	assert.deepEqual(verdict, {
		environment: [{ id: 'absent', missing: [{ name: 'tool', why: 'gone' }] }],
		passedAlone: ['once'],
		preExisting: ['old'],
		blocking: ['unsure', 'new'],
		changedFiles: []
	});
	assert.deepEqual(asked, {
		retry: [['once', 'old', 'unsure', 'new']],
		baseline: [['old', 'unsure', 'new']],
		changed: 0
	});
});

test('nothing is run again when nothing is left to explain', () => {
	const { verdict, asked } = classify(['absent']);
	assert.deepEqual(asked.retry, []);
	assert.deepEqual(asked.baseline, []);
	assert.deepEqual(verdict.blocking, []);
	assert.equal(classify(['new'], { retry: null }).verdict.blocking.length, 1);
});

test('the tracked files matter only to a red that passed again', () => {
	let looked = 0;
	const changedFiles = () => {
		looked += 1;
		return ['a.json'];
	};
	assert.deepEqual(classify(['new'], { changedFiles }).verdict.changedFiles, []);
	assert.equal(looked, 0);
	const { verdict } = classify(['once', 'new'], { changedFiles });
	assert.deepEqual(verdict.passedAlone, []);
	assert.deepEqual(verdict.blocking, ['once', 'new']);
	assert.deepEqual(verdict.changedFiles, ['a.json']);
});

test('a deleted tracked file is a change, and a folder without Git an error', (t) => {
	const repo = privateRepository(t);
	repo.commit({ 'a.txt': 'a', 'b.txt': 'b' });
	fs.rmSync(path.join(repo.root, 'b.txt'));
	const changed = Verdict.watchTrackedFiles(repo.root);
	assert.deepEqual(changed(), []);
	repo.write({ 'b.txt': 'b' });
	fs.rmSync(path.join(repo.root, 'a.txt'));
	assert.deepEqual(changed().sort(), ['a.txt', 'b.txt']);
	const bare = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-bare-'));
	t.after(() => fs.rmSync(bare, { recursive: true, force: true }));
	assert.throws(() => Verdict.watchTrackedFiles(bare), {
		message: new RegExp(
			`^the tracked files of ${bare.replaceAll('\\', '\\\\')} cannot be read: .+`,
			's'
		)
	});
});

/** The verdict of one Lua run, with the questions its base was asked. */
async function lua(shards, alone, answer) {
	let asked = null;
	const verdict = await Verdict.classifyLuaFiles({
		shards,
		redAlone: async () => new Map(Object.entries(alone)),
		baseline: async (questions) => {
			asked = questions;
			return questions.map(answer);
		}
	});
	return { verdict, asked };
}

test('a Lua file is asked alone for what fails alone, and after its shard for the rest', async () => {
	const shards = [
		{
			files: ['a.lua', 'b.lua', 'c.lua'],
			red: ['b.lua', 'c.lua'],
			names: { 'b.lua': ['one', 'two', 'three', UNNAMED] }
		},
		{ files: ['d.lua'], red: ['d.lua'], names: { 'd.lua': ['four'] } }
	];
	const { verdict, asked } = await lua(
		shards,
		{ 'b.lua': ['one'], 'd.lua': ['four'] },
		({ names, file }) =>
			file === 'd.lua'
				? { red: ['four'], unknown: false }
				: { red: names, unknown: names.includes('two') || names.includes(UNNAMED) }
	);
	assert.deepEqual(asked, [
		{ file: 'b.lua', files: ['b.lua'], names: ['one'], alone: true },
		{ file: 'b.lua', files: ['a.lua', 'b.lua'], names: ['two', 'three'], alone: false },
		{ file: 'c.lua', files: ['a.lua', 'b.lua', 'c.lua'], names: [UNNAMED], alone: false },
		{ file: 'd.lua', files: ['d.lua'], names: ['four'], alone: true }
	]);
	assert.deepEqual(verdict, {
		environment: [],
		passedAlone: [],
		preExisting: ['d.lua'],
		blocking: [
			'b.lua (green alone, red after the files of its shard) — two; three',
			`c.lua (green alone, red after the files of its shard) — ${UNNAMED}`
		]
	});
	const plain = await lua(shards.slice(1), { 'd.lua': ['four'] }, () => ({
		red: [],
		unknown: false
	}));
	assert.deepEqual(plain.verdict.blocking, ['d.lua — four']);
	await assert.rejects(lua([{ files: ['a'], red: [] }], {}, assert.fail), {
		message: 'classifyLuaFiles needs at least one red file'
	});
});

test('a verdict says one line for each class it holds, and nothing of the others', () => {
	const empty = { environment: [], passedAlone: [], preExisting: [], blocking: [] };
	assert.deepEqual(Verdict.describeVerdict(empty), []);
	const missing = [
		{ name: 'go', why: 'absent' },
		{ name: 'zstd', why: 'broken' }
	];
	assert.deepEqual(
		Verdict.describeVerdict({
			environment: [
				{ id: 'a', missing },
				{ id: 'b', missing: missing.slice(1) }
			],
			changedFiles: ['x.json', 'y.json'],
			passedAlone: ['c', 'd'],
			preExisting: ['e', 'f'],
			blocking: ['g', 'h']
		}),
		[
			'not run here (runs in CI): a — go: absent; zstd: broken',
			'not run here (runs in CI): b — zstd: broken',
			'a re-run proves nothing: tracked files changed during the run: x.json, y.json',
			'passed when re-run alone: c, d',
			'pre-existing (also red on the base): e, f',
			'introduced by this change (green or absent on the base): g, h'
		]
	);
});

/** A folder of journals: one runner for each list of rows. */
function journals(t, ...runners) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-journals-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	runners.forEach((rows, index) => {
		fs.mkdirSync(path.join(folder, `runner ${index}`));
		fs.writeFileSync(
			path.join(folder, `runner ${index}`, 'timings.ndjson'),
			rows.map((row) => `${JSON.stringify(row)}\n`).join('\n')
		);
	});
	fs.writeFileSync(path.join(folder, 'other.ndjson'), 'not a journal');
	fs.mkdirSync(path.join(folder, 'deep', 'timings.ndjson'), { recursive: true });
	return folder;
}
const start = (id) => ({ type: 'start', check_id: id });
const result = (id, status) => ({ type: 'result', check_id: id, status });

test('a red outlives every other row of its check, and an unfinished check is red', (t) => {
	const folder = journals(
		t,
		[result('red', 'FAIL'), start('red'), result('red', 'PASS'), start('ok'), result('ok', 'PASS')],
		[result('late', 'PASS'), start('late'), start('cut'), result('late', 'FAIL')]
	);
	assert.deepEqual(Verdict.checksFromJournals(folder), {
		red: ['red', 'late', 'cut'],
		passed: ['ok'],
		complete: false
	});
	assert.deepEqual(Verdict.redChecksFromJournals(folder), ['red', 'late', 'cut']);
});

test('the journals are whole when every runner wrote its last row', (t) => {
	const end = { type: 'complete' };
	const complete = (...runners) => Verdict.checksFromJournals(journals(t, ...runners)).complete;
	assert.equal(complete([start('a'), end]), true);
	assert.equal(complete([end], [end]), true);
	assert.equal(complete([end], [start('a')]), false);
	assert.equal(complete([start('a')], [end]), false);
	assert.equal(complete(), false, 'no runner wrote anything');
	assert.deepEqual(Verdict.checksFromJournals(path.join(os.tmpdir(), 'push-gates-absent')), {
		red: [],
		passed: [],
		complete: false
	});
});

/** A repository with dependencies of its own, and its base worktree. */
function basedOn(t) {
	const repo = privateRepository(t);
	const base = repo.commit({ 'a.txt': 'base', '.gitignore': 'node_modules\n.claude\n' });
	repo.commit({ 'a.txt': 'change' });
	repo.write({ 'node_modules/shared/index.js': 'x' });
	return { repo, base };
}

test('the base is checked out beside the checkouts, with the shared dependencies', (t) => {
	const { repo, base } = basedOn(t);
	const { root, dispose } = Verdict.createBaseWorktree(repo.root, base);
	assert.equal(path.dirname(root), path.join(repo.root, '.claude', 'worktrees'));
	assert.match(path.basename(root), /^verify-change-base-/);
	assert.equal(fs.readFileSync(path.join(root, 'a.txt'), 'utf8'), 'base');
	assert.equal(fs.existsSync(path.join(root, 'node_modules', 'shared', 'index.js')), true);
	assert.equal(fs.lstatSync(path.join(root, 'node_modules')).isSymbolicLink(), true);
	dispose();
	assert.equal(fs.existsSync(root), false);
	assert.equal(fs.existsSync(path.join(repo.root, 'node_modules', 'shared', 'index.js')), true);
	assert.equal(repo.git('worktree', 'list').split('\n').length, 1);
});

test('a checkout without dependencies gives a base without them', (t) => {
	const { repo, base } = basedOn(t);
	fs.rmSync(path.join(repo.root, 'node_modules'), { recursive: true });
	const { root, dispose } = Verdict.createBaseWorktree(repo.root, base);
	assert.equal(fs.existsSync(path.join(root, 'node_modules')), false);
	dispose();
	assert.equal(fs.existsSync(root), false);
});

test('a base that is no commit is an error that leaves no folder', (t) => {
	const { repo } = basedOn(t);
	assert.throws(() => Verdict.createBaseWorktree(repo.root, 'absent'), {
		message: /^git worktree add --detach --quiet .+ absent failed: .*invalid reference: absent/s
	});
	assert.deepEqual(fs.readdirSync(path.join(repo.root, '.claude', 'worktrees')), []);
});

test('a worktree Git took back itself leaves its own error', (t) => {
	t.after(() => (intercept = null));
	const { repo, base } = basedOn(t);
	intercept = (command, args) => {
		if (args[0] !== 'worktree') return null;
		fs.rmSync(args[4], { recursive: true });
		return { status: 128, stderr: 'no space left' };
	};
	assert.throws(() => Verdict.createBaseWorktree(repo.root, base), { message: /no space left$/ });
});

test('a Git that does not start is an error with its reason', (t) => {
	t.after(() => (intercept = null));
	intercept = () => ({ error: new Error('no git here'), status: 0, stdout: '', stderr: 'unused' });
	assert.throws(() => Verdict.createBaseWorktree('.', 'dev'), {
		message: 'git rev-parse --path-format=absolute --git-common-dir failed: no git here'
	});
});

test('Git is started quietly, away from the repository a hook names', (t) => {
	t.after(() => (intercept = null));
	const options = [];
	intercept = (command, args, given) => {
		options.push(given);
		return { error: new Error('stop') };
	};
	process.env.GIT_DIR = 'elsewhere';
	try {
		assert.throws(() => Verdict.createBaseWorktree('here', 'dev'));
	} finally {
		delete process.env.GIT_DIR;
	}
	const [{ cwd, windowsHide, env, maxBuffer }] = options;
	assert.deepEqual([cwd, windowsHide, env.GIT_DIR], ['here', true, undefined]);
	assert.equal(maxBuffer, 64 * 1024 * 1024);
});

/** Says the platform is another one for one test. */
function onPlatform(t, name) {
	const own = Object.getOwnPropertyDescriptor(process, 'platform');
	Object.defineProperty(process, 'platform', { ...own, value: name });
	t.after(() => Object.defineProperty(process, 'platform', own));
}

test('on Windows the link is a junction, and rmdir alone removes it', (t) => {
	t.after(() => (intercept = null));
	const { repo, base } = basedOn(t);
	onPlatform(t, 'win32');
	const kinds = [];
	const link = fs.symlinkSync;
	t.mock.method(fs, 'symlinkSync', (target, at, kind) => {
		kinds.push(kind);
		link(target, at, 'dir');
	});
	const { root, dispose } = Verdict.createBaseWorktree(repo.root, base);
	assert.deepEqual(kinds, ['junction']);
	const at = path.join(root, 'node_modules');
	const commands = [];
	let isRemoved = false;
	intercept = (command, args, options) => {
		if (command !== 'cmd') return null;
		commands.push([args, options]);
		if (isRemoved) fs.unlinkSync(at);
		return { status: 0 };
	};
	assert.throws(dispose, { message: `the base dependencies link ${at} could not be removed` });
	assert.equal(fs.existsSync(root), true, 'a worktree that holds the link is never removed');
	isRemoved = true;
	dispose();
	assert.deepEqual(commands[1], [['/c', 'rmdir', at], { windowsHide: true }]);
	assert.equal(fs.existsSync(root), false);
	assert.equal(fs.existsSync(path.join(repo.root, 'node_modules', 'shared', 'index.js')), true);
});

test('elsewhere the link is one to a folder', (t) => {
	const { repo, base } = basedOn(t);
	onPlatform(t, 'linux');
	const link = t.mock.method(fs, 'symlinkSync');
	Verdict.createBaseWorktree(repo.root, base).dispose();
	assert.equal(link.mock.calls[0].arguments[2], 'dir');
});
