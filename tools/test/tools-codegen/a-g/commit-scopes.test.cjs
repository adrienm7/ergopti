// tools/test/tools-codegen/a-g/commit-scopes.test.cjs

/**
 * ==============================================================================
 * MODULE: Commit Scope Projections Generator Tests
 * DESCRIPTION:
 * Calls codegen-commit-scopes.cjs's renderer on a fixture scope list and runs a
 * copy of it: what each editor receives, what of the VS Code settings is kept
 * and which files a run rewrites.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { makeTree, REPO } = require('../helpers/script-tree-site.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/repository/codegen-commit-scopes.cjs`;
const { OUTPUTS, TYPES, render } = require(path.join(REPO, SCRIPT));

const LIST = { scopes: ['alpha', 'beta-two'], maxScopes: 4 };
const FILES = ['.commitlintrc.json', '.vscode/settings.json', '.zed/snippets/git-commit.json'];

// ===================================
// ===================================
// ======= 1/ Rendered Content =======
// ===================================
// ===================================

test('each editor receives the closed scope list and the commit types', () => {
	const out = render(LIST, { 'editor.tabSize': 2, 'conventionalCommits.scopes': ['old'] });
	const types = ['feat', 'fix', 'perf', 'refactor', 'style', 'docs', 'test', 'chore'];
	assert.deepEqual([...TYPES], types);
	assert.deepEqual(out.commitlint, {
		rules: {
			'type-enum': [2, 'always', types],
			'scope-enum': [2, 'always', ['alpha', 'beta-two']],
			'scope-case': [2, 'always', 'kebab-case']
		}
	});
	assert.deepEqual(out.vscode, {
		'editor.tabSize': 2,
		'conventionalCommits.scopes': ['alpha', 'beta-two']
	});
	assert.deepEqual(out.zed, {
		'Conventional Commit subject': {
			prefix: 'cc',
			body: '${1|feat,fix,perf,refactor,style,docs,test,chore|}(${2|alpha,beta-two|}): ${3:subject}',
			description:
				'A commit subject with a scope of the closed list (up to 4, comma-separated, alphabetical).'
		}
	});
});

test('the outputs are the three editor files', () => {
	assert.deepEqual(Object.values(OUTPUTS), FILES);
});

// ==========================
// ==========================
// ======= 2/ Command =======
// ==========================
// ==========================

function tree(t, files = {}) {
	return makeTree(t, [SCRIPT, `${repoPath('{tools.lib}')}/repo-paths.cjs`], {
		[`${repoPath('{tools.lib}')}/modules/commit-scopes.cjs`]: `exports.deriveScopes = () => (${JSON.stringify(LIST)});\n`,
		...files
	});
}

test('a first run creates the three files and their folders', (t) => {
	const repo = tree(t);
	const result = repo.ok(SCRIPT);
	assert.equal(result.stdout, FILES.map((f) => `wrote ${f}\n`).join(''));
	const expected = render(LIST, {});
	assert.equal(repo.read(FILES[0]), `${JSON.stringify(expected.commitlint, null, '\t')}\n`);
	assert.deepEqual(JSON.parse(repo.read(FILES[1])), expected.vscode);
	assert.deepEqual(JSON.parse(repo.read(FILES[2])), expected.zed);
});

test('a run keeps the other settings and rewrites only files whose content changed', (t) => {
	const expected = render(LIST, {});
	// Another layout of the same content must stay as the formatter left it.
	const commitlint = JSON.stringify(expected.commitlint);
	const repo = tree(t, {
		[FILES[0]]: commitlint,
		[FILES[1]]: { 'files.eol': '\n', 'conventionalCommits.scopes': ['old'] }
	});
	const result = repo.ok(SCRIPT);
	assert.equal(result.stdout, `wrote ${FILES[1]}\nwrote ${FILES[2]}\n`);
	assert.equal(repo.read(FILES[0]), commitlint);
	assert.deepEqual(JSON.parse(repo.read(FILES[1])), {
		'files.eol': '\n',
		'conventionalCommits.scopes': LIST.scopes
	});
	assert.equal(repo.ok(SCRIPT).stdout, '');
});

test('readJson answers null for an absent file and the current render reads the settings', (t) => {
	const repo = tree(t, { [FILES[1]]: { kept: true } });
	const generator = require(repo.at(SCRIPT));
	assert.equal(generator.readJson('nope.json'), null);
	assert.deepEqual(generator.readJson(FILES[1]), { kept: true });
	assert.equal(generator.renderCurrent().vscode.kept, true);
	fs.rmSync(repo.at(FILES[1]));
	assert.deepEqual(Object.keys(generator.renderCurrent().vscode), ['conventionalCommits.scopes']);
	assert.equal(repo.exists(FILES[0]), false);
});

// A file being built there, untracked, made « bin » a scope for the time of the build,
// and every check that renders the scopes meanwhile found the three files stale.
test('what is being built in the driver never becomes a scope', () => {
	const unfinished = repoPath('{ergoptia.linux}/bin/.build-in-progress/library.so');
	const { status } = spawnSync('git', ['check-ignore', '-q', unfinished], { cwd: REPO });
	assert.equal(status, 0, `${unfinished} is ignored`);
});
