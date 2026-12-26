// tools/test/tools-codegen/fixes/site-history-same-instant.test.cjs

/**
 * ==============================================================================
 * MODULE: Site History Releases Tagged At The Same Instant
 * DESCRIPTION:
 * A short changelog version names its first release. Two patches tagged on one
 * commit carry one date, and the lower number is then the first.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { isolatedGitEnv } = require('../../lib/isolated-git-env.cjs');
const history = require('../../../codegen/site/codegen-site-history.cjs');

test('a short version takes the lowest patch of the patches tagged together', (t) => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'site-history-instant-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const git = (...args) =>
		execFileSync('git', args, {
			cwd: root,
			encoding: 'utf8',
			env: {
				...isolatedGitEnv(process.env),
				GIT_AUTHOR_NAME: 'a',
				GIT_AUTHOR_EMAIL: 'a@example.invalid',
				GIT_COMMITTER_NAME: 'a',
				GIT_COMMITTER_EMAIL: 'a@example.invalid',
				GIT_CONFIG_GLOBAL: os.devNull,
				GIT_CONFIG_NOSYSTEM: '1',
				GIT_AUTHOR_DATE: '2026-03-01T12:00:00Z',
				GIT_COMMITTER_DATE: '2026-03-01T12:00:00Z'
			}
		});
	const post = path.join(root, repoPath('{site.learn}'), 'en/posts/release.md');
	fs.mkdirSync(path.dirname(post), { recursive: true });
	fs.writeFileSync(post, '---\nchangelog: ["2.1"]\n---\nBody\n');
	git('init', '-q', '-b', 'main');
	git('add', '-A');
	git('commit', '-q', '-m', 'c');
	for (const tag of ['v2.1.2', 'v2.1.0', 'v2.1.1']) git('tag', tag);

	const { posts } = history.buildHistory({ root, paths: [] });

	assert.equal(posts['en/release'].evidence[0].tag, 'v2.1.0');
});
