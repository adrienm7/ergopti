// tools/test/tools-codegen/m-s/sync-skills.test.cjs

/**
 * ==============================================================================
 * MODULE: Skill Mirror Synchronisation Behaviour
 * DESCRIPTION:
 * Checks, writes and bootstraps the skill mirror on temporary repositories.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const skills = require('../../../agents/sync-skills.cjs');

const SCRIPT = path.resolve(__dirname, '../../../agents/sync-skills.cjs');

function repository(t, files = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'g8-skills-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [rel, content] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
		fs.writeFileSync(path.join(root, rel), content);
	}
	const run = (command) => skills.run([command, '--root', root]);
	const at = (rel) => path.join(root, rel);
	return { root, run, at };
}

const CANON = {
	[`${repoPath('{agents}')}/skills/a/SKILL.md`]: 'A',
	[`${repoPath('{agents}')}/skills/a/references/deep/x.md`]: 'X'
};

// =================================
// =================================
// ======= 1/ Arguments ============
// =================================
// =================================

test('the command and root are parsed', () => {
	for (const command of ['check', 'write', 'bootstrap-from-claude'])
		assert.equal(skills.parseArgs([command]).command, command);
	assert.equal(skills.parseArgs(['check']).root, require('#paths').REPO_ROOT);
	assert.equal(skills.parseArgs(['check', '--root', 'x']).root, path.resolve('x'));
});

test('an unknown command or argument is refused', () => {
	for (const argv of [[], ['sync']]) assert.throws(() => skills.parseArgs(argv), /usage:/);
	for (const argv of [
		['check', '--root'],
		['check', '--force'],
		['check', 'x', 'y']
	])
		assert.throws(() => skills.parseArgs(argv), /unknown or incomplete argument/);
});

// =================================
// =================================
// ======= 2/ Trees ================
// =================================
// =================================

test('files are listed recursively and sorted; a missing folder is empty', (t) => {
	const repo = repository(t, { 'd/z': '', 'd/b/c': '', 'd/a': '' });
	assert.deepEqual(skills.listFiles(repo.at('d')), ['a', path.join('b', 'c'), 'z']);
	assert.deepEqual(skills.listFiles(repo.at('none')), []);
});

test('the list is sorted by whole path, not folder by folder', (t) => {
	const repo = repository(t, { 'd/a/x': '', 'd/a-b': '' });
	assert.deepEqual(skills.listFiles(repo.at('d')), ['a-b', path.join('a', 'x')]);
});

test('symlinks are refused in a skill tree', (t) => {
	const repo = repository(t, { 'd/a': 'x' });
	fs.symlinkSync(repo.at('d/a'), repo.at('d/link'));
	assert.throws(() => skills.listFiles(repo.at('d')), /may not contain symlinks: .*link/);
});

test('a special file is refused in a skill tree', (t) => {
	const repo = repository(t, { 'd/a': 'x' });
	spawnSync('mkfifo', [repo.at('d/pipe')]);
	assert.throws(() => skills.listFiles(repo.at('d')), /unsupported skill-tree entry: .*pipe/);
});

test('the comparison names missing, stale and changed files', (t) => {
	const repo = repository(t, {
		's/same': '1',
		's/changed': '1',
		's/missing': '1',
		't/same': '1',
		't/changed': '2',
		't/stale': '1'
	});
	assert.deepEqual(skills.compareTrees(repo.at('s'), repo.at('t')), {
		sourceFiles: ['changed', 'missing', 'same'],
		missing: ['missing'],
		stale: ['stale'],
		changed: ['changed']
	});
});

test('an empty source never empties the target', (t) => {
	const repo = repository(t, { 't/keep': '1' });
	assert.throws(() => skills.syncTrees(repo.at('s'), repo.at('t')), /source skill tree is empty/);
	assert.ok(fs.existsSync(repo.at('t/keep')));
});

// =================================
// =================================
// ======= 3/ Commands =============
// =================================
// =================================

test('write mirrors bytes, removes stale files and their emptied folders', (t) => {
	const repo = repository(t, {
		...CANON,
		'.claude/skills/a/SKILL.md': 'old',
		'.claude/skills/gone/deep/er/SKILL.md': 'stale'
	});
	const result = repo.run('write');
	assert.deepEqual(result, {
		command: 'write',
		canonical: repo.at(`${repoPath('{agents}')}/skills`),
		mirror: repo.at('.claude/skills'),
		copied: 2
	});
	assert.equal(fs.readFileSync(repo.at('.claude/skills/a/SKILL.md'), 'utf8'), 'A');
	assert.equal(fs.readFileSync(repo.at('.claude/skills/a/references/deep/x.md'), 'utf8'), 'X');
	assert.equal(fs.existsSync(repo.at('.claude/skills/gone')), false);
	assert.deepEqual(repo.run('check'), {
		command: 'check',
		canonical: repo.at(`${repoPath('{agents}')}/skills`),
		mirror: repo.at('.claude/skills'),
		files: 2
	});
});

test('write keeps the mirror root when the mirror is rebuilt from nothing', (t) => {
	const repo = repository(t, { ...CANON, '.claude/skills/old': 'x' });
	repo.run('write');
	assert.deepEqual(fs.readdirSync(repo.at('.claude/skills')), ['a']);
});

for (const [name, files, message] of [
	['a missing file', {}, '2 missing, 0 stale, 0 changed'],
	[
		'a stale file',
		{
			'.claude/skills/a/SKILL.md': 'A',
			'.claude/skills/a/references/deep/x.md': 'X',
			'.claude/skills/b': ''
		},
		'0 missing, 1 stale, 0 changed'
	],
	[
		'a changed file',
		{ '.claude/skills/a/SKILL.md': 'B', '.claude/skills/a/references/deep/x.md': 'X' },
		'0 missing, 0 stale, 1 changed'
	]
])
	test(`check reports ${name} as drift`, (t) => {
		const repo = repository(t, { ...CANON, ...files });
		assert.throws(() => repo.run('check'), { message: `skill mirror drift: ${message}` });
	});

test('check refuses an empty canonical tree even when the mirror matches', (t) => {
	const repo = repository(t);
	assert.throws(() => repo.run('check'), /canonical skill tree is empty/);
});

test('bootstrap copies the Claude tree once and never over a canonical one', (t) => {
	const repo = repository(t, { '.claude/skills/b/SKILL.md': 'B' });
	const result = repo.run('bootstrap-from-claude');
	assert.equal(result.copied, 1);
	assert.equal(result.command, 'bootstrap-from-claude');
	assert.equal(fs.readFileSync(repo.at(`${repoPath('{agents}')}/skills/b/SKILL.md`), 'utf8'), 'B');
	assert.throws(() => repo.run('bootstrap-from-claude'), /bootstrap refused/);
});

test('the command line prints its result, or its error with status 1', (t) => {
	const repo = repository(t, CANON);
	const cli = (command) =>
		spawnSync(process.execPath, [SCRIPT, command, '--root', repo.root], { encoding: 'utf8' });
	const drift = cli('check');
	assert.equal(drift.status, 1);
	assert.equal(drift.stderr, 'sync-skills: skill mirror drift: 2 missing, 0 stale, 0 changed\n');
	const written = cli('write');
	assert.equal(written.status, 0, written.stderr);
	assert.equal(JSON.parse(written.stdout).copied, 2);
});
