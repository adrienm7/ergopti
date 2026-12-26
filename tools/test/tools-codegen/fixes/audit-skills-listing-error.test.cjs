// tools/test/tools-codegen/fixes/audit-skills-listing-error.test.cjs

/**
 * ==============================================================================
 * MODULE: Skill Audit Listing Error Regression
 * DESCRIPTION:
 * A git listing that overflowed its buffer after git had exited reports status
 * 0 and an error: the audit read the status alone and judged a cut listing.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO } = require('../helpers/script-tree.cjs');

const SCRIPT = path.join(REPO, repoPath('{tools}'), 'agents', 'audit-skills.cjs');

test('a listing that reports an error with status 0 stops the audit', () => {
	// The script keeps its own reference to spawnSync, so it is replaced first.
	const program = `
		require('node:child_process').spawnSync = () =>
			({ status: 0, stdout: '', stderr: '', error: new Error('spawnSync git ENOBUFS') });
		require(${JSON.stringify(SCRIPT)}).auditSkills(${JSON.stringify(REPO)});
	`;
	const run = spawnSync(process.execPath, ['-e', program], { encoding: 'utf8' });
	assert.equal(run.status, 1, run.stdout);
	assert.match(run.stderr, /git ls-files failed in .+: spawnSync git ENOBUFS/);
});
