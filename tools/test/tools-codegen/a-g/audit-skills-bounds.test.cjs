// tools/test/tools-codegen/a-g/audit-skills-bounds.test.cjs

/**
 * ==============================================================================
 * MODULE: Agent Skills Audit Bound Tests
 * DESCRIPTION:
 * A quoted path with a trailing slash, the largest git listing the audit reads,
 * and loading the module, which must audit nothing.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO } = require('../helpers/script-tree.cjs');
const { repo, bodyProblems } = require('../helpers/audit-skills-fixture.cjs');

const SCRIPT = `${REPO}/${repoPath('{tools}')}/agents/audit-skills.cjs`;
const LISTING_LIMIT_BYTES = 64 * 1024 * 1024;

test('a trailing slash on a quoted path is ignored', (t) => {
	const file = `${repoPath('{docs}')}/guide.md`;
	assert.deepEqual(bodyProblems(t, `\`${file}/\``, { [file]: 'x' }), []);
});

const NO_SHELL_STUB = process.platform === 'win32' && 'the git stand-in is a sh script';

test('a git listing one byte over 64 MiB stops the audit', { skip: NO_SHELL_STUB }, (t) => {
	const fixture = repo(t);
	const bin = path.join(fixture.root, 'bin');
	fs.mkdirSync(bin);
	fs.writeFileSync(
		path.join(bin, 'git'),
		`#!/bin/sh\nhead -c ${LISTING_LIMIT_BYTES + 1} /dev/zero | tr '\\0' 'a'\n# Stay alive: a child that already left keeps status 0 despite the overflow.\nexec sleep 2\n`,
		{ mode: 0o755 }
	);
	const before = process.env.PATH;
	process.env.PATH = `${bin}${path.delimiter}${before}`;
	t.after(() => (process.env.PATH = before));
	assert.throws(() => fixture.audit(), /git ls-files failed in /);
});

test('loading the module audits nothing', () => {
	const loaded = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(SCRIPT)})`], {
		encoding: 'utf8'
	});
	assert.equal(loaded.status, 0, loaded.stderr);
	assert.equal(loaded.stdout, '');
});
