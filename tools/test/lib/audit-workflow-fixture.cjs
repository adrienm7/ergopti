// tools/test/lib/audit-workflow-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Audit Workflow Fixture
 * DESCRIPTION:
 * A throwaway repository holding one audit report, beside the folder its fix
 * worktree belongs in. The workflow is run by each test, in process.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { rel } = require('../../lib/repo-paths.cjs');

require('./isolated-git-env.cjs').isolateProcessGitEnv();

const AUDITS = rel('docs.audits');
const IDENTITY = ['-c', 'user.name=t', '-c', 'user.email=t@example.invalid'];
const DATE = '2026_08_22';

/** A finding the report accepts. */
const finding = (id, more = {}) => ({
	id,
	title: 'a failure',
	severity: 'high',
	confidence: 'high',
	guarantees: ['G2'],
	reproduction: 'run it',
	root_cause: 'a guard is missing',
	silent_failure: 'nothing said so',
	regression_test: 'observe the guard',
	...more
});

/**
 * Runs a body on a fresh repository with an empty first commit, then removes it.
 * @param {(fixture: object) => void} body Given the repository and its helpers.
 */
function withAudit(body) {
	const parent = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'audit-workflow-')));
	const root = path.join(parent, 'proj');
	const git = (cwd, ...args) => {
		const run = spawnSync('git', [...IDENTITY, ...args], { cwd, encoding: 'utf8' });
		assert.equal(run.status, 0, `git ${args[0]}: ${run.stderr}`);
		return run.stdout.trim();
	};
	const write = (base, file, text) => {
		fs.mkdirSync(path.dirname(path.join(base, file)), { recursive: true });
		fs.writeFileSync(path.join(base, file), text);
	};
	let revision = 0;
	try {
		fs.mkdirSync(root);
		git(root, 'init', '-q', '--initial-branch=dev');
		git(root, 'commit', '-q', '--allow-empty', '-m', 'start');
		const sha = git(root, 'rev-parse', 'HEAD');
		const fixture = {
			parent,
			root,
			sha,
			git: (...args) => git(root, ...args),
			write: (file, text) => write(root, file, text),
			/** Writes the report of a scope; `edit` changes the manifest first. */
			report(edit = () => {}, { scope = 'ahk', date = DATE, ids } = {}) {
				const folder = `${AUDITS}/${scope}/${date}`;
				const manifest = {
					schema_version: 1,
					scope,
					audited_sha: sha,
					created_at: date.replace(/_/g, '-'),
					report_path: `${folder}/report.md`,
					findings: (ids ?? [scope === 'ahk' ? 'AHK-001' : 'HS-001']).map((id) => finding(id))
				};
				edit(manifest);
				write(root, `${folder}/report.md`, '# audit\n');
				write(root, `${folder}/findings.json`, JSON.stringify(manifest));
				return `${folder}/findings.json`;
			},
			/** Adds a worktree beside the repository on a new branch at the audited commit. */
			worktree(name, branch) {
				const at = path.join(parent, name);
				git(root, 'worktree', 'add', '-q', '-b', branch, at, sha);
				return {
					path: at,
					git: (...args) => git(at, ...args),
					write: (file, text) => write(at, file, text),
					/** Commits the files given, each with a content of its own, with a message. */
					commit(message, files = []) {
						revision++;
						for (const file of files) write(at, file, `${revision}\n`);
						git(at, 'add', '-A');
						git(at, 'commit', '-q', '--allow-empty', '-m', message);
						return git(at, 'rev-parse', 'HEAD');
					}
				};
			}
		};
		body(fixture);
	} finally {
		fs.rmSync(parent, { recursive: true, force: true });
	}
}

module.exports = { withAudit, finding, AUDITS };
