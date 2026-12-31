// tools/test/tools-codegen/a-g/audit-skills-2.test.cjs

/**
 * ==============================================================================
 * MODULE: Agent Skills Audit Behaviour
 * DESCRIPTION:
 * Runs {tools}/agents/audit-skills.cjs on a throwaway repository and states, one
 * reference shape at a time, which skill text it reports as stale and which it
 * accepts.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { matching } = require('../../../lib/path_pattern.cjs');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { isolatedGitEnv } = require('../../lib/isolated-git-env.cjs');
const { makeTree } = require('../helpers/script-tree-catalogue.cjs');
const {
	SKILLS,
	MEMORY,
	APP_MEMORY,
	SKILL,
	skillText,
	repo,
	cli
} = require('../helpers/audit-skills-fixture.cjs');

test('a folder of references sorts after the file of the same name', (t) => {
	const files = Object.fromEntries(
		['a/x.md', 'a.md'].map((name) => [`${SKILLS}/good/references/${name}`, '`npm run gone`\n'])
	);
	assert.deepEqual(
		repo(t, files)
			.audit()
			.map((problem) => problem.split(':')[0].split('references/')[1]),
		['a.md', 'a/x.md']
	);
});

test('a folder git cannot list stops the audit', (t) => {
	const fixture = repo(t);
	fs.rmSync(path.join(fixture.root, '.git'), { recursive: true, force: true });
	fs.writeFileSync(path.join(fixture.root, '.git'), 'gitdir: /nonexistent\n');
	assert.throws(() => fixture.audit(), /git ls-files failed in .*ergopti-g3-skills-/);
});

test('the command succeeds on a sound repository, given relative to the folder', (t) => {
	const fixture = repo(t);
	const run = cli(['--root', path.basename(fixture.root)], path.dirname(fixture.root));
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, 'agent skills: every reference resolves\n');
});

test('the command lists each problem, counts them and fails', (t) => {
	const fixture = repo(t, { 'AGENTS.md': '`npm run a` `npm run b`\n' });
	const run = cli(['--root', fixture.root]);
	assert.equal(run.status, 1);
	assert.equal(
		run.stderr,
		'AGENTS.md: unknown npm script "a"\nAGENTS.md: unknown npm script "b"\n' +
			'2 stale or invalid skill reference(s)\n'
	);
	assert.equal(run.stdout, '');
});

test('without arguments the command audits the repository that holds it', (t) => {
	const holder = makeTree(t, {
		copy: [
			`${repoPath('{tools}')}/agents/audit-skills.cjs`,
			`${repoPath('{tools.test}')}/lib/isolated-git-env.cjs`
		],
		files: {
			'package.json': '{"scripts":{},"imports":{}}',
			'AGENTS.md': 'Rules.\n',
			[`${MEMORY}/README.md`]: '# M\n',
			[`${APP_MEMORY}/topic.md`]: '# T\n',
			[SKILL]: skillText('`npm run own`\n')
		}
	});
	const init = spawnSync('git', ['init', '-q'], { cwd: holder.dir, env: isolatedGitEnv() });
	assert.equal(init.status, 0);
	const run = holder.run(`${repoPath('{tools}')}/agents/audit-skills.cjs`, [], isolatedGitEnv());
	assert.equal(run.status, 1);
	assert.ok(run.stderr.startsWith(`${SKILL}: unknown npm script "own"\n`), run.stderr);
});

test('the command refuses other arguments', (t) => {
	const fixture = repo(t);
	for (const args of [['--root'], ['--here', fixture.root], ['x']]) {
		const run = cli(args);
		assert.equal(run.status, 1, args.join(' '));
		assert.match(
			run.stderr,
			matching`usage: node {tools}/agents/audit-skills\.cjs \[--root <repo>\]`
		);
	}
});
